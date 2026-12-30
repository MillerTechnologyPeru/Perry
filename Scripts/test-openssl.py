#!/usr/bin/env python3
"""Test Intel macOS OpenSSL with Python's TLS server on loopback.

Usage: python3 Scripts/test-openssl.py .build/debug/perry /path/to/bin/openssl
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import tempfile


def serve(listener, context):
    conn, _ = listener.accept()
    conn.settimeout(5)
    with conn, context.wrap_socket(conn, server_side=True) as tls:
        with tls.makefile("rb") as stream:
            if stream.readline(128) != b"hello from Perry\n":
                raise RuntimeError("Unexpected client request")
        tls.sendall(b"hello from Python\n")
        tls.unwrap().close()


def test(perry, openssl, root):
    def run(*args, data=b"", expected=0):
        result = subprocess.run([perry, openssl, *args], cwd=root, input=data,
                                capture_output=True, timeout=15)
        if result.returncode != expected:
            raise RuntimeError(f"{args[0]} exited {result.returncode}: {result.stderr!r}")
        return result

    print(run("version").stdout.decode().strip())
    run("req", "-config", "/dev/null", "-new", "-x509", "-newkey", "ec",
        "-pkeyopt", "ec_paramgen_curve:P-256", "-noenc", "-keyout", "test.key",
        "-out", "leaf.pem", "-days", "1", "-subj", "/CN=localhost",
        "-addext", "subjectAltName=DNS:localhost")
    run("x509", "-in", "leaf.pem", "-outform", "DER", "-out", "leaf.der")
    if (root / "leaf.der").read_bytes() != ssl.PEM_cert_to_DER_cert((root / "leaf.pem").read_text()):
        raise RuntimeError("Certificate conversion differs from Python")
    print("PASS temporary localhost certificate and PEM to DER conversion")

    verify = ["verify", "-CAfile", "leaf.pem", "-verify_hostname"]
    run(*verify, "localhost", "leaf.pem")
    invalid = run(*verify, "wrong.invalid", "leaf.pem", expected=2)
    if b"hostname mismatch" not in invalid.stderr:
        raise RuntimeError("Missing hostname diagnostic")
    print("PASS localhost accepted and wrong.invalid rejected with exit 2")

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(root / "leaf.pem", root / "test.key")
    with socket.create_server(("127.0.0.1", 0)) as listener, ThreadPoolExecutor(1) as pool:
        listener.settimeout(10)
        server = pool.submit(serve, listener, context)
        address = f"127.0.0.1:{listener.getsockname()[1]}"
        options = ["s_client", "-connect", address, "-tls1_3", "-quiet",
                   "-verify_return_error", "-CAfile", "leaf.pem", "-verify_hostname"]
        client = run(*options, "localhost", data=b"hello from Perry\n")
        server.result()
        if client.stdout != b"hello from Python\n":
            raise RuntimeError(f"Unexpected server reply: {client.stdout!r}")
        print("PASS verified TLS 1.3 exchange with a loopback Python server")

        server = pool.submit(serve, listener, context)
        rejected = run(*options, "wrong.invalid", expected=1)
        if rejected.stdout or b"hostname mismatch" not in rejected.stderr:
            raise RuntimeError("Expected s_client to reject the hostname before data exchange")
        try:
            server.result()
        except ssl.SSLError:
            pass
        else:
            raise RuntimeError("Server unexpectedly completed the exchange")
    print("PASS s_client rejected a mismatched hostname during the handshake")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as directory:
        test(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(), Path(directory))
