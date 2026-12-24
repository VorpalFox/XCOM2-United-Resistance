#!/usr/bin/env python3
"""United Resistance: the maintainer's side of the bug reports (issue #63).

The game sends reports to the Cloudflare Worker (worker.js); this script, on the maintainer's machine (a Raspberry Pi),
fetches them over HTTPS with the secret token, keeps them, and turns the ones the maintainer approves into GitHub
issues. Only the description, a summary and the picture of the game's scene go into the public issue: the logs and the
game's history stay here.

    python3 ur_reports.py setup            the Worker's address and the token (asked, never shown), the repository
    python3 ur_reports.py token            prints a new random token (to put in Cloudflare and in setup)
    python3 ur_reports.py fetch            gets the new reports, removes them from the Worker (cron: every 10 minutes)
    python3 ur_reports.py list             the reports waiting for a decision
    python3 ur_reports.py show <id>        one report: summary, description, log
    python3 ur_reports.py approve <id>     creates its issue (gh, logged in as the maintainer)
    python3 ur_reports.py reject <id>      keeps it aside, no issue

Standard library only; `gh` (GitHub CLI, with `--attach`) for approve. The Discord bot (bot/) runs approve and reject from
its buttons. Config: ~/.config/ur-reports/config.json (mode 600).
Reports: ~/ur-reports/{pending,approved,rejected}/<id>/ (report.bin, summary.json, description.txt, log.txt, history.urh,
picture.png, and log_player<N>.txt per other connected player: log_player1.txt is the host's, on a player's report).

Report format "URR1" (UR_BugReport.uc): "URR1", then four sections, each a 4-byte little-endian length and its bytes:
the summary (JSON, UTF-8), the mod's log (UTF-8), the game's history ("URH1", may be empty), a picture of the game
("URI1", width and height as 4-byte little-endian ints, then RGB bytes, rows from the top; may be empty). Reports of
mods before 2.2 have no fourth section. Since 3.7, a fifth: the other connected players' logs (since 3.8 on a player's report too, the host's as slot 0) ("URC1", their count,
then per player its slot as a 4-byte int and its name and log, each a 4-byte length and UTF-8 bytes; may be empty or
missing).
"""

import getpass
import json
import os
import secrets
import shutil
import struct
import subprocess
import sys
import urllib.error
import urllib.request
import zlib
from pathlib import Path

CONFIG = Path.home() / ".config" / "ur-reports" / "config.json"
STORE = Path.home() / "ur-reports"


def load_config():
    if not CONFIG.exists():
        sys.exit("No configuration: run `python3 ur_reports.py setup` first.")
    return json.loads(CONFIG.read_text())


def setup():
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    old = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
    url = input(f"Worker address [{old.get('url', 'https://ur-reports.<account>.workers.dev')}]: ").strip() or old.get("url", "")
    if not url.startswith("https://"):
        url = "https://" + url.split("://")[-1]
    token = getpass.getpass("Token (PI_TOKEN in Cloudflare, not shown; empty = keep): ").strip() or old.get("token", "")
    repo = input(f"GitHub repository [{old.get('repo', 'VorpalFox/XCOM2-United-Resistance')}]: ").strip() \
        or old.get("repo", "VorpalFox/XCOM2-United-Resistance")
    CONFIG.write_text(json.dumps({"url": url.rstrip("/"), "token": token, "repo": repo}, indent=2))
    os.chmod(CONFIG, 0o600)
    print(f"Saved in {CONFIG} (readable by you only).")


def request(config, method, path):
    req = urllib.request.Request(config["url"] + path, method=method,
                                 headers={"Authorization": "Bearer " + config["token"], "User-Agent": "ur-reports"})
    with urllib.request.urlopen(req, timeout=60) as response:
        return response.read()


def sections(data):
    if data[:4] != b"URR1":
        raise ValueError("not a URR1 report")
    pos, parts = 4, []
    for index in range(5):
        if index >= 3 and pos >= len(data):  # (before 2.2: no picture; before 3.7: no players' logs)
            parts.append(b"")
            continue
        (length,) = struct.unpack_from("<I", data, pos)
        pos += 4
        parts.append(data[pos:pos + length])
        pos += length
    return parts


def client_logs(section):
    """The report's players' logs section ("URC1") as [(slot, name, log bytes)]."""
    if section[:4] != b"URC1":
        return []
    (count,) = struct.unpack_from("<I", section, 4)
    pos, logs = 8, []
    for _ in range(count):
        (slot,) = struct.unpack_from("<I", section, pos)
        pos += 4
        texts = []
        for _ in range(2):
            (length,) = struct.unpack_from("<I", section, pos)
            pos += 4
            texts.append(section[pos:pos + length])
            pos += length
        logs.append((slot, texts[0].decode("utf-8", "replace"), texts[1]))
    return logs


def picture_png(picture):
    """The report's picture section ("URI1", width, height, RGB rows) as PNG bytes, or None."""
    if picture[:4] != b"URI1":
        return None
    width, height = struct.unpack_from("<II", picture, 4)
    pixels = picture[12:]
    if width <= 0 or height <= 0 or len(pixels) != width * height * 3:
        raise ValueError(f"picture of {len(pixels)} bytes for {width}x{height}")
    stride = width * 3
    raw = b"".join(b"\x00" + pixels[row * stride:(row + 1) * stride] for row in range(height))

    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def fetch():
    config = load_config()
    reports = json.loads(request(config, "GET", "/reports"))
    for report in reports:
        rid = report["id"]
        folder = STORE / "pending" / rid
        try:
            data = request(config, "GET", "/reports/" + rid)
        except urllib.error.HTTPError as error:
            if error.code == 404:  # (the Worker's list lags up to a minute behind a deletion)
                continue
            raise
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "report.bin").write_bytes(data)
        try:
            summary, log, history, picture, players = sections(data)
            info = json.loads(summary.decode("utf-8", "replace"))
            (folder / "summary.json").write_text(json.dumps(info, indent=2, ensure_ascii=False))
            (folder / "description.txt").write_text(info.get("description", ""))
            (folder / "log.txt").write_bytes(log)
            if history:
                (folder / "history.urh").write_bytes(history)
            png = picture_png(picture)
            if png:
                (folder / "picture.png").write_bytes(png)
            for slot, _name, player_log in client_logs(players):
                (folder / f"log_player{slot + 1}.txt").write_bytes(player_log)
        except (ValueError, struct.error, json.JSONDecodeError) as error:
            (folder / "error.txt").write_text(f"Could not read the report: {error}\n")
        request(config, "DELETE", "/reports/" + rid)
        print(f"fetched {rid} ({len(data)} bytes)")
    if not reports:
        print("no new report")


def summary_of(folder):
    path = folder / "summary.json"
    return json.loads(path.read_text()) if path.exists() else {}


def list_reports():
    pending = sorted((STORE / "pending").glob("*")) if (STORE / "pending").exists() else []
    if not pending:
        print("no report waiting")
    for folder in pending:
        info = summary_of(folder)
        description = (info.get("description") or "(no description)").splitlines()[0][:70]
        print(f"{folder.name}  {info.get('role', '?'):6}  {info.get('version', '?'):10}  "
              f"{'history' if (folder / 'history.urh').exists() else '       '}  "
              f"{'picture' if (folder / 'picture.png').exists() else '       '}  {description}")


def find(rid):
    folder = STORE / "pending" / rid
    if not folder.exists():
        sys.exit(f"No waiting report {rid} (see `list`).")
    return folder


def show(rid):
    folder = find(rid)
    print(json.dumps(summary_of(folder), indent=2, ensure_ascii=False))
    log = folder / "log.txt"
    if log.exists():
        print("\n--- log (last 40 lines) ---")
        print("\n".join(log.read_text(errors="replace").splitlines()[-40:]))
    for player_log in sorted(folder.glob("log_player*.txt")):
        print(f"\n--- {player_log.stem[4:]}'s log (last 40 lines) ---")
        print("\n".join(player_log.read_text(errors="replace").splitlines()[-40:]))


def approve(rid):
    folder = find(rid)
    config = load_config()
    info = summary_of(folder)
    description = info.get("description") or "(no description)"
    title = "[Report] " + description.splitlines()[0][:80]
    details = {k: v for k, v in info.items() if k != "description"}
    body = (f"{description}\n\n**Session**\n\n```\n{json.dumps(details, indent=2, ensure_ascii=False)}\n```\n\n"
            f"Report `{rid}`{' (with the game history)' if (folder / 'history.urh').exists() else ''}: "
            f"the logs and the history are kept by the maintainer.")
    command = ["gh", "issue", "create", "--repo", config["repo"], "--title", title, "--body", body, "--label", "bug"]
    picture = folder / "picture.png"
    if picture.exists():  # (the game's scene, no interface: gh uploads it, 10 MB at most)
        command += ["--attach", f"{picture}#Game scene when the report was opened"]
    subprocess.run(command, check=True)
    move(folder, "approved")


def move(folder, where):
    target = STORE / where / folder.name
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(folder), str(target))
    print(f"{folder.name} -> {where}")


def main():
    args = sys.argv[1:]
    commands = {"setup": setup, "fetch": fetch, "list": list_reports,
                "token": lambda: print(secrets.token_urlsafe(32))}
    if len(args) == 1 and args[0] in commands:
        commands[args[0]]()
    elif len(args) == 2 and args[0] in ("show", "approve", "reject"):
        {"show": show, "approve": approve, "reject": lambda r: move(find(r), "rejected")}[args[0]](args[1])
    else:
        print(__doc__)


if __name__ == "__main__":
    main()
