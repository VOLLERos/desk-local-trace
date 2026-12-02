"""Local-only HTTP/HTTPS fixtures with independent server timestamps."""
import asyncio
import struct
import zlib
import json
import ssl
import time
from pathlib import Path
from datetime import datetime, timedelta, timezone
import ipaddress
from cryptography import x509
from cryptography.x509.oid import NameOID
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from tornado import httpserver, netutil, web, websocket

def fixture_png():
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    width, height = 72, 48
    sky, ink = bytes((102, 178, 203)), bytes((34, 64, 84))
    scanlines = b"".join(b"\0" + b"".join(sky if (x//12 + y//12)%2 else ink for x in range(width)) for y in range(height))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB",width,height,8,2,0,0,0))
            + chunk(b"IDAT", zlib.compress(scanlines)) + chunk(b"IEND", b""))


PNG = fixture_png()
EVENTS = [b"data: 0\n\n", b"data: " + b"x" * (150 * 1024) + b"\n\n", b"data: 2\n\n"]


class Samples(web.RequestHandler):
    async def get(self, name):
        if name == "slow":
            await asyncio.sleep(.24)
        elif name == "deadline":
            # A real deadline on the upstream fixture's socket read.
            r, w = await asyncio.open_connection("127.0.0.1", self.application.settings["pause_port"])
            try:
                await asyncio.wait_for(r.read(1), timeout=.16)
            except TimeoutError:
                self.set_status(504)
            finally:
                w.close()
                await w.wait_closed()
        elif name == "missing":
            self.set_status(404)
        elif name == "failed":
            self.set_status(500)
        elif name == "image":
            self.set_header("Content-Type", "image/png")
            self.finish(PNG)
            return
        elif name == "events":
            self.set_header("Content-Type", "text/event-stream")
            for packet in EVENTS:
                self.write(packet)
                await self.flush()
                await asyncio.sleep(.055)
            return
        self.set_header("Set-Cookie", "session=TEST-COOKIE-PRIVATE; HttpOnly")
        self.write({"service": "Local Journal", "route": name, "ok": self.get_status() < 400,
                    "account": {"customer_email": "TEST-EMAIL-PRIVATE", "token": "TEST-TOKEN-PRIVATE"}})

    async def post(self, name):
        if name == "form":
            self.write({"received": sorted(self.request.body_arguments)})
        else:
            self.set_header("Content-Type", "application/json")
            self.finish(self.request.body)


class Echo(websocket.WebSocketHandler):
    def on_message(self, message):
        self.write_message(message)


def fixture_tls(folder):
    now = datetime.now(timezone.utc)
    def key():
        return ec.generate_private_key(ec.SECP256R1())
    def name(s):
        return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, s)])
    def builder(subject, issuer, pub):
        return (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer).public_key(pub)
                .serial_number(x509.random_serial_number()).not_valid_before(now-timedelta(minutes=5))
                .not_valid_after(now+timedelta(days=1)))
    ca_key, leaf_key = key(), key()
    issuer = name("Temporary Fixture Root")
    ca = (builder(issuer, issuer, ca_key.public_key()).add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
          .add_extension(x509.KeyUsage(False, False, False, False, False, True, True, False, False),critical=True)
          .add_extension(x509.SubjectKeyIdentifier.from_public_key(ca_key.public_key()),False).sign(ca_key, hashes.SHA256()))
    leaf = (builder(name("localhost"), issuer, leaf_key.public_key())
            .add_extension(x509.SubjectAlternativeName([x509.DNSName("localhost"), x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]), False)
            .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(ca_key.public_key()), False)
            .add_extension(x509.BasicConstraints(ca=False, path_length=None), True)
            .sign(ca_key, hashes.SHA256()))
    for filename, cert in [("fixture-ca.pem", ca), ("fixture.pem", leaf)]:
        (folder/filename).write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    (folder/"fixture.key").write_bytes(leaf_key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder/"fixture.pem", folder/"fixture.key")
    return context


async def services(folder, log):
    async def pause(r, w):
        await r.read()
        w.close()
    silence = await asyncio.start_server(pause, "127.0.0.1", 0)
    def log_request(h):
        log.append({"path": h.request.path, "method": h.request.method, "status": h.get_status(),
                    "start": h.request._start_time, "duration_ms": round(h.request.request_time()*1000, 2)})
    app = web.Application([(r"/ws", Echo), (r"/api/(\w+)", Samples)], log_function=log_request,
                          pause_port=silence.sockets[0].getsockname()[1])
    endpoints = []
    for tls in (None, fixture_tls(folder)):
        sockets = netutil.bind_sockets(0, address="127.0.0.1")
        server = httpserver.HTTPServer(app, ssl_options=tls)
        server.add_sockets(sockets)
        endpoints.append((server, sockets[0].getsockname()[1]))
    return silence, endpoints


async def demo():
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        silent, endpoints = await services(Path(tmp), [])
        http_port = endpoints[0][1]
        print(f"本机 HTTP 测试服务：127.0.0.1:{http_port}", flush=True)
        print(f"在接入设置填入 {http_port}，开始记录后，从另一终端访问 /api/slow 或 /api/failed。", flush=True)
        try:
            await asyncio.Event().wait()
        finally:
            for server, _ in endpoints:
                server.stop()
                await server.close_all_connections()
            silent.close()
            await silent.wait_closed()


if __name__ == "__main__":
    try:
        asyncio.run(demo())
    except KeyboardInterrupt:
        pass
