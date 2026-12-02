"""Explicit HTTP proxy for a user's registered loopback test services."""
import argparse
import asyncio
import base64
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import signal
import sys
import tempfile
import time
import weakref

# The signed .app carries the pinned wheels. Development uses the build venv.
vendor = Path(__file__).resolve().parent / "vendor"
if vendor.is_dir():
    sys.path.insert(0, str(vendor))

from mitmproxy import ctx, http, master, options
from mitmproxy.addons import core, errorcheck, next_layer, proxyserver, tlsconfig
from mitmproxy.addons.savehar import SaveHar

PREVIEW = 128 * 1024
LOCAL = {"localhost", "127.0.0.1", "::1"}


def emit(**event):
    print(json.dumps(event, ensure_ascii=True, allow_nan=False), flush=True)


class Recorder:
    def __init__(self, ports, tls):
        self.ports = ports
        self.tls = tls
        self.seen = weakref.WeakSet()
        self.har = SaveHar()

    def allowed(self, host, port):
        return host.lower() in LOCAL and port in self.ports

    def http_connect(self, flow):
        if not self.tls or not self.allowed(flow.request.host, flow.request.port):
            flow.response = http.Response.make(403, b"Enable test TLS and register the loopback service port.")

    def requestheaders(self, flow):
        req = flow.request
        if not self.allowed(req.host, req.port) or (req.scheme == "https" and not self.tls):
            flow.metadata["excluded"] = True
            flow.response = http.Response.make(403, b"Only registered loopback test services are available.")

    def tls_clienthello(self, data):
        sni = data.client_hello.sni
        if not self.tls or (sni and sni.lower() not in LOCAL):
            data.ignore_connection = True

    def server_connect(self, data):
        # Enforce at the actual dial as well, including TLS and protocol upgrades.
        host, port = data.server.address
        if not self.allowed(host, port):
            data.server.error = "Destination outside registered loopback services."
        elif host.lower() == "localhost":
            data.server.address = ("127.0.0.1", port)

    def running(self):
        addr = ctx.master.addons.get("proxyserver").listen_addrs()[0]
        ca = Path(ctx.options.confdir) / "mitmproxy-ca-cert.pem"
        emit(ready=addr[1], ca=str(ca) if self.tls else "")

    def tls_failed_client(self, data):
        addr = data.context.server.address
        if not self.tls or not addr or not self.allowed(*addr):
            return
        host, port = addr
        if ":" in host:
            host = "[" + host + "]"
        start = data.conn.timestamp_start or time.time()
        elapsed = max(0, (time.time() - start) * 1000)
        emit(entry={"_id": data.conn.id, "_failureStage": "客户端 TLS 握手",
                    "startedDateTime": datetime.fromtimestamp(start, timezone.utc).isoformat(),
                    "time": elapsed, "cache": {},
                    "request": {"method": "CONNECT", "url": f"https://{host}:{port}/", "httpVersion": "",
                                "cookies": [], "queryString": [], "headers": [], "headersSize": -1, "bodySize": 0},
                    "response": {"status": 0, "statusText": "", "httpVersion": "", "headers": [], "cookies": [],
                                 "content": {"size": 0, "mimeType": ""}, "redirectURL": "", "headersSize": -1,
                                 "bodySize": 0, "_error": data.conn.error or "TLS handshake failed"},
                    "timings": {"send": 0, "wait": 0, "receive": 0, "connect": elapsed, "ssl": elapsed}})

    def responseheaders(self, flow):
        if flow.metadata.get("excluded") or flow.response.status_code == 101:
            return
        hdr = flow.response.headers
        media = hdr.get("content-type", "").lower()
        if hdr.get("transfer-encoding", "").lower() == "chunked" or any(
            value in media for value in ("text/event-stream", "application/x-ndjson")
        ):
            preview = bytearray()
            flow.metadata["stream_bytes"] = 0
            flow.metadata["preview"] = preview
            def forward(chunk):
                flow.metadata["stream_bytes"] += len(chunk)
                preview.extend(chunk[:max(0, PREVIEW - len(preview))])
                return chunk
            flow.response.stream = forward

    def response(self, flow):
        self.record(flow)

    def error(self, flow):
        self.record(flow)

    def websocket_message(self, flow):
        # Only a bounded window of frames is retained by the protocol object.
        messages = flow.websocket.messages
        if len(messages) > 200:
            del messages[:-200]
            flow.metadata["frames_limited"] = True
        self.record(flow)

    def websocket_end(self, flow):
        self.record(flow)

    def record(self, flow):
        if flow.metadata.get("excluded") or not self.allowed(flow.request.host, flow.request.port):
            return
        entry = self.har.flow_entry(flow, self.seen)
        # Preserve the first connection measurement on subsequent WebSocket updates.
        timings = entry["timings"]
        for k in ("connect", "ssl"):
            timings[k] = flow.metadata.setdefault("first_" + k, timings[k])
        response = entry["response"]
        content = response["content"]
        if "stream_bytes" in flow.metadata:
            blob = bytes(flow.metadata["preview"])
            size = flow.metadata["stream_bytes"]
            try:
                content["text"] = blob.decode("utf-8")
            except UnicodeError:
                content.update(text=base64.b64encode(blob).decode(), encoding="base64")
            content["size"] = response["bodySize"] = size
            entry["_truncated"] = size > PREVIEW
        for side in (content, entry["request"].get("postData", {})):
            text = side.get("text") or ""
            if len(text) > PREVIEW:
                side["text"] = text[:PREVIEW]
                entry["_truncated"] = True
        for msg in entry.get("_webSocketMessages", []):
            if len(msg["data"]) > 4096:
                msg["data"] = msg["data"][:4096]
                msg["_truncated"] = True
        if flow.metadata.get("frames_limited"):
            entry["_framesLimited"] = True
        entry["_id"] = flow.id
        entry["_app"] = flow.request.headers.get("X-Debug-Client", "未标记客户端")[:128]
        if flow.error:
            response["_error"] = flow.error.msg
            if not flow.server_conn.timestamp_tcp_setup:
                entry["_failureStage"] = "连接测试服务"
            elif flow.server_conn.tls and not flow.server_conn.timestamp_tls_setup:
                entry["_failureStage"] = "服务端 TLS 握手"
            else:
                entry["_failureStage"] = "HTTP 传输"
        end = (flow.response and flow.response.timestamp_end) or (flow.error and flow.error.timestamp) or time.time()
        entry["time"] = max(0, (end - flow.request.timestamp_start) * 1000)
        if not flow.response:
            timings["wait"] = max(0, entry["time"] - max(0, timings["send"]))
        emit(entry=entry)


async def serve(args):
    if not all(0 < p < 65536 for p in args.targets) or not 0 <= args.port < 65536:
        raise ValueError("端口必须在 1–65535 之间，监听端口 0 表示自动分配。")
    with tempfile.TemporaryDirectory(prefix="local-trace-") as config:
        opts = options.Options(confdir=config, listen_host="127.0.0.1", listen_port=args.port,
                               mode=["regular"], rawtcp=False, http3=False)
        app = master.Master(opts, with_termlog=False)
        app.addons.add(core.Core(), proxyserver.Proxyserver(), next_layer.NextLayer(),
                       tlsconfig.TlsConfig(), errorcheck.ErrorCheck(True), Recorder(set(args.targets), args.tls))
        opts.update(connection_strategy="lazy", body_size_limit="32m",
                    ssl_verify_upstream_trusted_ca=args.upstream_ca)
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGTERM, signal.SIGINT):
            loop.add_signal_handler(sig, app.shutdown)
        # Finder-launched app may be force-quit. Do not leave an orphan listener.
        parent = os.getppid()
        async def monitor():
            while os.getppid() == parent:
                await asyncio.sleep(1)
            app.shutdown()
        monitor_task = asyncio.create_task(monitor())
        try:
            await app.run()
        finally:
            monitor_task.cancel()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--targets", required=True, type=lambda s: [int(x) for x in s.split(",")])
    parser.add_argument("--tls", action="store_true")
    parser.add_argument("--upstream-ca")
    os.umask(0o077)
    asyncio.run(serve(parser.parse_args()))
