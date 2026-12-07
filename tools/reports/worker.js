// United Resistance: bug reports inbox (Cloudflare Worker, issue #63).
//
// The game sends a report as an HTTP POST, over plain HTTP (the engine has no TLS). The Worker keeps it in a KV
// namespace until the maintainer's machine fetches it over HTTPS, with a secret token, and deletes it.
//
// Bindings (Worker settings): REPORTS, a KV namespace; PI_TOKEN, a secret (a long random string, also known by the
// maintainer's fetcher). Routes:
//   POST /report              the game: the report's bytes (format "URR1", see UR_BugReport.uc). Answers "200 OK <id>".
//   GET  /reports             fetcher: the waiting reports' ids, sizes and times (JSON).
//   GET  /reports/<id>        fetcher: one report's bytes.
//   DELETE /reports/<id>      fetcher: forget a report once stored.

const MAX_BYTES = 20 * 1024 * 1024;   // a campaign's history is about 7 MB
const MAX_PER_HOUR = 6;               // per sender address
const MAX_PER_DAY = 300;              // for everyone
const KEEP_SECONDS = 30 * 24 * 3600;  // a report never fetched goes after 30 days

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    try {
      if (request.method === "POST" && url.pathname === "/report")
        return await receive(request, env);
      if (url.pathname === "/reports" || url.pathname.startsWith("/reports/"))
        return await fetcher(request, env, url);
      return text(404, "not found");
    } catch (e) {
      return text(500, "error");
    }
  },
};

async function receive(request, env) {
  const length = Number(request.headers.get("Content-Length") || 0);
  if (!length || length > MAX_BYTES)
    return text(413, "too large");
  const ip = request.headers.get("CF-Connecting-IP") || "unknown";
  const hour = Math.floor(Date.now() / 3600000);
  const day = Math.floor(hour / 24);
  const ipKey = `rate:${await hash(ip)}:${hour}`;
  const dayKey = `day:${day}`;
  const ipCount = Number((await env.REPORTS.get(ipKey)) || 0);
  const dayCount = Number((await env.REPORTS.get(dayKey)) || 0);
  if (ipCount >= MAX_PER_HOUR || dayCount >= MAX_PER_DAY)
    return text(429, "too many reports, try later");

  const body = await request.arrayBuffer();
  if (body.byteLength !== length || !isReport(body))
    return text(400, "not a report");
  const id = `${new Date().toISOString().replace(/[:.]/g, "-")}-${crypto.randomUUID().slice(0, 8)}`;
  await env.REPORTS.put(`report:${id}`, body, {
    expirationTtl: KEEP_SECONDS,
    metadata: { size: body.byteLength, time: Date.now() },
  });
  await env.REPORTS.put(ipKey, String(ipCount + 1), { expirationTtl: 7200 });
  await env.REPORTS.put(dayKey, String(dayCount + 1), { expirationTtl: 2 * 86400 });
  return text(200, `OK ${id}`);
}

async function fetcher(request, env, url) {
  // only over HTTPS, only with the token
  if (url.protocol !== "https:" || request.headers.get("Authorization") !== `Bearer ${env.PI_TOKEN}` || !env.PI_TOKEN)
    return text(403, "forbidden");
  if (url.pathname === "/reports" && request.method === "GET") {
    const list = await env.REPORTS.list({ prefix: "report:" });
    return new Response(JSON.stringify(list.keys.map(k => ({ id: k.name.slice(7), ...k.metadata }))),
      { headers: { "Content-Type": "application/json" } });
  }
  const key = `report:${url.pathname.slice("/reports/".length)}`;
  if (request.method === "GET") {
    const value = await env.REPORTS.get(key, "arrayBuffer");
    return value ? new Response(value, { headers: { "Content-Type": "application/octet-stream" } }) : text(404, "no such report");
  }
  if (request.method === "DELETE") {
    await env.REPORTS.delete(key);
    return text(200, "deleted");
  }
  return text(405, "method not allowed");
}

// "URR1" at the start: a report of the mod
function isReport(buffer) {
  const b = new Uint8Array(buffer, 0, Math.min(4, buffer.byteLength));
  return b.length === 4 && b[0] === 85 && b[1] === 82 && b[2] === 82 && b[3] === 49;
}

async function hash(value) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].slice(0, 8).map(x => x.toString(16).padStart(2, "0")).join("");
}

function text(status, body) {
  return new Response(body, { status, headers: { "Content-Type": "text/plain" } });
}
