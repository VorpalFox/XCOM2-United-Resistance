"""Test server for the bug reports (tools/autotest.ps1 -ReportSpike): answers 200 "OK test-<time>" on 127.0.0.1:8099,
keeps each body (report_<time>) and prints what a URR1 report holds.

    python tools/reports/test_server.py <folder for the bodies>/report
"""
import http.server, json, struct, sys, time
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
            pos, parts = 4, []
            for _ in range(3):
                (length,) = struct.unpack_from("<I", data, pos); pos += 4
                parts.append(data[pos:pos + length]); pos += length
            print("  summary:", json.dumps(json.loads(parts[0].decode("utf-8")), ensure_ascii=False), flush=True)
            print("  log lines:", parts[1].count(b"\n"), "| last:", parts[1].decode("utf-8", "replace").splitlines()[-1:], flush=True)
            print("  history:", len(parts[2]), "bytes, head", parts[2][:4], "| end of body at", pos, "of", len(data), flush=True)
        self.send_response(200)
        body = b"OK test-" + str(int(time.time())).encode()
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
http.server.HTTPServer(("127.0.0.1", 8099), H).serve_forever()
