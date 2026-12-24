"""Test server for the bug reports (tools/autotest.ps1 -ReportSpike): answers 200 "OK test-<time>" on 127.0.0.1:8099,
keeps each body (report_<time>, its picture as report_<time>.png) and prints what a URR1 report holds.

    python tools/reports/test_server.py <folder for the bodies>/report
"""
import http.server, json, os, struct, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ur_reports import client_logs, picture_png, sections
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        data = b""
        while len(data) < n:
            chunk = self.rfile.read(n - len(data))
            if not chunk:
                break
            data += chunk
        open(sys.argv[1] + "_" + str(int(time.time())), "wb").write(data)
        print(time.strftime("%H:%M:%S"), "received", len(data), "of", n, "bytes, head", data[:4], flush=True)
        if data[:4] == b"URR1":
            parts = sections(data)
            print("  summary:", json.dumps(json.loads(parts[0].decode("utf-8")), ensure_ascii=False), flush=True)
            print("  log lines:", parts[1].count(b"\n"), "| last:", parts[1].decode("utf-8", "replace").splitlines()[-1:], flush=True)
            print("  history:", len(parts[2]), "bytes, head", parts[2][:4], flush=True)
            png = picture_png(parts[3])
            if png:
                open(sys.argv[1] + "_" + str(int(time.time())) + ".png", "wb").write(png)
            print("  picture:", len(parts[3]), "bytes, head", parts[3][:4], "| PNG", len(png) if png else 0, "bytes", flush=True)
            for slot, name, player_log in client_logs(parts[4]):
                print("  log of", name, "(slot", str(slot) + "):", player_log.count(b"\n"), "lines | last:",
                      player_log.decode("utf-8", "replace").splitlines()[-1:], flush=True)
            print("  players' logs:", len(parts[4]), "bytes, head", parts[4][:4], flush=True)
        self.send_response(200)
        body = b"OK test-" + str(int(time.time())).encode()
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
http.server.HTTPServer(("127.0.0.1", 8099), H).serve_forever()
