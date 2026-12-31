"""Receive a test message on loopback. Requires Python 3, aiohttp and OpenSSL.

Run in LocalSend's isolated network namespace after its HTTPS server starts.
Select Send > Text, enter "Perry outbound test", confirm and choose Loopback Test.
Alternatively select a file containing the same bytes without a trailing newline.
"""
import asyncio
import hashlib
from pathlib import Path
import secrets
import ssl
import subprocess
import tempfile

import aiohttp
from aiohttp import web

HOST = "127.0.0.1"
API = "/api/localsend/v2/"
EXPECTED = b"Perry outbound test"


async def receive(folder):
    cert, key = folder / "test.pem", folder / "test.key"
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                    "-keyout", key, "-out", cert, "-days", "1", "-subj", "/CN=Loopback"],
                   check=True, stderr=subprocess.DEVNULL)
    der = ssl.PEM_cert_to_DER_cert(cert.read_text())
    info = dict(alias="Loopback Test", version="2.2", deviceType="desktop",
                deviceModel="Test receiver", port=53318, protocol="https",
                fingerprint=hashlib.sha256(der).hexdigest().upper(), download=False)
    received = asyncio.Event()
    ticket = None

    async def identify(request):
        return web.json_response(info)

    async def prepare(request):
        nonlocal ticket
        files = (await request.json())["files"]
        if len(files) != 1 or next(iter(files.values()))["size"] != len(EXPECTED):
            raise web.HTTPBadRequest()
        file_id = next(iter(files))
        session, token = secrets.token_hex(16), secrets.token_hex(16)
        ticket = {"sessionId": session, "fileId": file_id, "token": token}
        print("Accepted one file", flush=True)
        return web.json_response({"sessionId": session, "files": {file_id: token}})

    async def upload(request):
        if ticket is None or request.query != ticket:
            raise web.HTTPForbidden()
        if await request.read() != EXPECTED:
            raise web.HTTPBadRequest()
        received.set()
        return web.json_response({})

    app = web.Application(client_max_size=65536)
    app.router.add_get(API + "info", identify)
    app.router.add_post(API + "register", identify)
    app.router.add_post(API + "prepare-upload", prepare)
    app.router.add_post(API + "upload", upload)
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(cert, key)
    runner = web.AppRunner(app, access_log=None)
    await runner.setup()
    try:
        await web.TCPSite(runner, HOST, 53318, ssl_context=tls).start()
        # Trust just this disposable server's self-signed certificate.
        client = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        client.check_hostname = False
        client.load_verify_locations(cadata=ssl.get_server_certificate((HOST, 53317), timeout=5))
        client.load_cert_chain(cert, key)
        async with aiohttp.ClientSession() as session:
            async with session.post(f"https://{HOST}:53317{API}register", json=info,
                                    ssl=client, allow_redirects=False, timeout=10) as response:
                if response.status != 200:
                    raise RuntimeError(f"Registration returned {response.status}")
                print("Registered Loopback Test", flush=True)
        await asyncio.wait_for(received.wait(), timeout=240)
        print("PASS received", len(EXPECTED), "matching bytes", flush=True)
    finally:
        await runner.cleanup()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        asyncio.run(receive(Path(work)))
