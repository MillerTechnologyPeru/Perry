#!/usr/bin/env python3
"""Check the Intel macOS curl CLI against a disposable loopback HTTPS server.

Usage: python3 Scripts/test-curl.py .build/debug/perry /path/to/mac/curl
Requires Python 3 and the host openssl command.
"""
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import threading

payload = bytes(range(256)) * 16


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body=b"", **headers):
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/redirect":
            self.reply(302, Location="/data")
        elif self.path == "/data":
            self.reply(200, gzip.compress(payload), **{"Content-Encoding": "gzip"})
        else:
            self.reply(404)

    def do_PUT(self):
        self.reply(201, self.rfile.read(int(self.headers["Content-Length"])))


def test(perry, curl, root, url, cert):
    def run(*args, expected=0, quiet=True):
        flags = ["-sS"] if quiet else []
        result = subprocess.run([perry, curl, "-q", "--noproxy", "*", *flags, *args],
                                cwd=root, capture_output=True, timeout=15)
        if result.returncode != expected:
            raise RuntimeError(f"Expected exit {expected}, got {result.returncode}: {result.stderr!r}")
        return result

    print(run("--version").stdout.decode().splitlines()[0].split(" OpenSSL")[0])
    rejected = run(url + "/data", expected=60)
    if b"curl: (60)" not in rejected.stderr or rejected.stdout:
        raise RuntimeError("Expected a certificate diagnostic without a body")
    print("PASS untrusted certificate rejected with exit 60")

    data = root / "data.bin"
    response = run("--cacert", cert, "--location", "--compressed", "--output", data,
                   "--write-out", "%{response_code} %{num_redirects}", url + "/redirect")
    if response.stdout != b"200 1" or data.read_bytes() != payload:
        raise RuntimeError("Redirect, write-out or gzip decoding failed")
    print("PASS HTTPS redirect, status output and 4096 decompressed bytes")

    receipt = run("--cacert", cert, "--upload-file", data, "--write-out",
                  "%{stderr}%{response_code} %{size_upload}", url + "/upload")
    if receipt.stdout != payload or not receipt.stderr.endswith(b"201 4096"):
        raise RuntimeError("Upload, binary echo or stderr write-out failed")
    print("PASS binary PUT and echo, status and length on stderr")

    missing = run("--cacert", cert, "--fail", url + "/missing", expected=22)
    if b"curl: (22)" not in missing.stderr or b"404" not in missing.stderr:
        raise RuntimeError("Missing HTTP error diagnostic")
    print("PASS HTTP 404 reported with exit 22")

    log = root / "meter.log"
    received = root / "saved.bin"
    run("--verbose", "--stderr", log, "--output", received, data.as_uri(), quiet=False)
    if received.read_bytes() != payload or b"% Total" not in log.read_bytes():
        raise RuntimeError("Missing redirected progress meter or incorrect file contents")
    print("PASS progress meter redirected to a file")


def main(perry, curl):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        cert, key = root / "local.pem", root / "key.pem"
        subprocess.run(["openssl", "req", "-new", "-x509", "-newkey", "rsa:2048",
                        "-nodes", "-days", "1", "-subj", "/CN=127.0.0.1",
                        "-addext", "subjectAltName=IP:127.0.0.1", "-keyout", key, "-out", cert],
                       check=True, capture_output=True, timeout=30)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
            server.socket = context.wrap_socket(server.socket, server_side=True)
            worker = threading.Thread(target=server.serve_forever)
            worker.start()
            try:
                test(perry, curl, root, f"https://127.0.0.1:{server.server_port}", cert)
            finally:
                server.shutdown()
                worker.join()


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
