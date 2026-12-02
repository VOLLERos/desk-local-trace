"""Exercise protocol, timing, scope and HAR round-trip through the shipped recorder."""
import asyncio
from datetime import datetime
import http.client
import json
import os
from pathlib import Path
import socket
import ssl
import sys
import tempfile
import time
from urllib.parse import urlsplit
from wsproto import WSConnection, ConnectionType
from wsproto.events import Request, AcceptConnection, TextMessage, CloseConnection

from service import services, PNG, EVENTS
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"Sources"))
from share import export


def clients(http_port, https_port, proxy_port, ca):
    base = f"http://127.0.0.1:{http_port}"
    samples = {}
    def fetch(path, method="GET", body=None, hdr=None):
        c = http.client.HTTPConnection("127.0.0.1", proxy_port, timeout=4)
        start = time.time()
        c.request(method, base+path, body=body, headers={"X-Debug-Client": "Journal Tests", **(hdr or {})})
        r = c.getresponse()
        chunks = []
        if path.endswith("events"):
            first = r.readline()
            first_at = time.time()
            chunks.append(first)
        chunks.append(r.read())
        data = b"".join(chunks)
        if path.endswith("events"):
            assert data == b"".join(EVENTS) and time.time()-first_at > .07
        if path.endswith("image"): assert data == PNG
        samples[path.split("?")[0]] = r.status
        c.close()
    for name in ("status", "slow", "missing", "failed", "deadline", "image", "events"):
        fetch("/api/"+name)
    fetch("/api/json?token=TEST-QUERY-PRIVATE&view=compact", "POST",
          '{"profile":{"customer_email":"TEST-POST-PRIVATE","name":"Sample"}}',
          {"Authorization": "Bearer TEST-AUTH-PRIVATE", "Cookie": "s=TEST-COOK-PRIVATE", "Content-Type":"application/json"})
    fetch("/api/form", "POST", "customer_email=TEST-FORM-PRIVATE&kind=note",
          {"Content-Type":"application/x-www-form-urlencoded"})
    # CONNECT to the own TLS service. Only this SSLContext trusts the session CA.
    for trust in (False, True):
        context = ssl.create_default_context(cafile=ca if trust else None)
        c = http.client.HTTPSConnection("127.0.0.1", proxy_port, context=context, timeout=4)
        c.set_tunnel("127.0.0.1", https_port)
        try:
            c.request("GET", "/api/secure", headers={"X-Debug-Client":"Journal TLS"})
            r = c.getresponse()
            assert trust and r.status == 200 and b"secure" in r.read()
            samples["/api/secure"] = r.status
        except ssl.SSLCertVerificationError:
            assert not trust
        finally:
            c.close()
    from h2.connection import H2Connection
    from h2.events import StreamEnded, ResponseReceived
    context = ssl.create_default_context(cafile=ca)
    context.set_alpn_protocols(["h2"])
    c = http.client.HTTPSConnection("127.0.0.1", proxy_port, context=context, timeout=4)
    c.set_tunnel("127.0.0.1", https_port)
    c.connect()
    assert c.sock.selected_alpn_protocol() == "h2"
    h2 = H2Connection()
    h2.initiate_connection()
    h2.send_headers(1, [(":method", "GET"), (":scheme", "https"), (":authority", f"127.0.0.1:{https_port}"), (":path", "/api/h2")], end_stream=True)
    c.sock.sendall(h2.data_to_send())
    done = False
    while not done:
        data = c.sock.recv(65535)
        assert data
        for event in h2.receive_data(data):
            if isinstance(event, ResponseReceived):
                samples["/api/h2"] = int(dict(event.headers)[b":status"])
            done |= isinstance(event, StreamEnded)
        c.sock.sendall(h2.data_to_send())
    c.close()
    ws = WSConnection(ConnectionType.CLIENT)
    with socket.create_connection(("127.0.0.1",proxy_port),timeout=4) as sock:
        sock.sendall(ws.send(Request(host=f"127.0.0.1:{http_port}",target=base+"/ws")))
        sent = False
        while True:
            buf = sock.recv(4096)
            if not buf: raise RuntimeError("WebSocket closed before echo")
            ws.receive_data(buf)
            for ev in ws.events():
                if isinstance(ev, AcceptConnection):
                    sock.sendall(ws.send(TextMessage(data='{"note":"hello","token":"TEST-WS-PRIVATE"}')))
                    sent = True
                elif isinstance(ev, TextMessage):
                    assert sent and "hello" in ev.data
                    sock.sendall(ws.send(CloseConnection(code=1000)))
                    samples["/ws"] = 101
                    return samples


async def main():
    os.umask(0o077)
    result = ROOT/"tests/results"
    result.mkdir(exist_ok=True)
    log, recorded = [], {}
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        silence, eps = await services(folder, log)
        hp, sp = [e[1] for e in eps]
        # Reserve a closed loopback port to verify a transport-level failure.
        sock = socket.socket()
        sock.bind(("127.0.0.1",0))
        offline = sock.getsockname()[1]
        sock.close()
        engine = Path(os.environ.get("TRACE_ENGINE", ROOT/"Sources/engine.py"))
        p = await asyncio.create_subprocess_exec(os.environ.get("TRACE_PYTHON", sys.executable), "-I", "-B", str(engine), "--targets",f"{hp},{sp},{offline}",
                "--tls","--upstream-ca",str(folder/"fixture-ca.pem"),stdout=asyncio.subprocess.PIPE,
                limit=2**20)
        try:
            ready = json.loads(await asyncio.wait_for(p.stdout.readline(),10))
            port = ready["ready"]
            async def read():
                async for line in p.stdout:
                    entry = json.loads(line)["entry"]
                    recorded[entry["_id"]] = entry
            reader = asyncio.create_task(read())
            observed = await asyncio.to_thread(clients,hp,sp,port,ready["ca"])
            def check_failure(target, path):
                c = http.client.HTTPConnection("127.0.0.1",port,timeout=4)
                c.request("GET",f"http://127.0.0.1:{target}/{path}")
                r = c.getresponse()
                r.read()
                c.close()
                return r.status
            assert await asyncio.to_thread(check_failure,silence.sockets[0].getsockname()[1],"excluded") == 403
            assert await asyncio.to_thread(check_failure,offline,"offline") == 502
            for _ in range(100):
                if len(log) == 12 and len(recorded) == 14 and any(len(x.get("_webSocketMessages",[]))==2 for x in recorded.values()):
                    break
                await asyncio.sleep(.03)
        finally:
            p.terminate()
            await asyncio.wait_for(p.wait(),8)
            if "reader" in locals(): await reader
            for server, _ in eps:
                server.stop()
                await server.close_all_connections()
            silence.close()
            await silence.wait_closed()
            sock.close()
    entries = list(recorded.values())
    by_path = {urlsplit(e["request"]["url"]).path:e for e in entries}
    assert len(log) == len(observed) == 12 and len(entries) == 14, (log, list(by_path))
    for row in log:
        e = by_path[row["path"]]
        assert row["status"] == e["response"]["status"] == observed[row["path"]]
        assert row["method"] == e["request"]["method"]
        ts = datetime.fromisoformat(e["startedDateTime"]).timestamp()
        assert abs(row["start"]-ts) < .5
        assert abs(row["duration_ms"]-e["time"]) < 200, (row, e["time"])
    assert by_path["/api/h2"]["request"]["httpVersion"] == "HTTP/2.0"
    assert by_path["/api/slow"]["timings"]["wait"] >= 200
    assert by_path["/api/deadline"]["timings"]["wait"] >= 140
    assert by_path["/offline"]["response"]["_error"]
    assert by_path["/offline"]["_failureStage"] == "连接测试服务"
    assert any(e.get("_failureStage") == "客户端 TLS 握手" for e in entries)
    stream = by_path["/api/events"]
    assert stream["_truncated"] and stream["response"]["bodySize"] == sum(map(len, EVENTS))
    assert len(stream["response"]["content"]["text"]) == 128 * 1024
    assert by_path["/api/image"]["response"]["content"]["encoding"] == "base64"
    assert [m["type"] for m in by_path["/ws"]["_webSocketMessages"]] == ["send","receive"]
    full = {"log":{"version":"1.2","creator":{"name":"Fixture","version":"1"},"entries":entries}}
    share = export(full, ["customer_email"])
    path = result/"sample-share.har"
    path.write_text(json.dumps(share, ensure_ascii=False, indent=2))
    again = json.loads(path.read_text())["log"]["entries"]
    assert len(again) == 14 and "TEST-" not in path.read_text() and "[REDACTED]" in path.read_text()
    assert [e["time"] for e in again] == [e["time"] for e in entries]
    assert "compact" in path.read_text() and "hello" in path.read_text()
    # Full data stays in the ignored build folder for local UI tests.
    (ROOT/".build/sample-local.har").write_text(json.dumps(full,ensure_ascii=False))
    (result/"server-log.jsonl").write_text("".join(json.dumps(r)+"\n" for r in log))
    checks = []
    for row in log:
        e = by_path[row["path"]]
        checks.append({"path": row["path"], "method": row["method"],
                       "server_status": row["status"], "capture_status": e["response"]["status"],
                       "server_ms": row["duration_ms"], "capture_ms": round(e["time"], 2),
                       "capture_start": e["startedDateTime"], "http_version": e["request"]["httpVersion"]})
    evidence = {"upstream_requests":len(log),"captured":len(entries),"shared_reopened":len(again),
                "offline_error":by_path["/offline"]["response"]["_error"],"stream_arrived_before_finish":True,
                "stream_bytes":stream["response"]["bodySize"],"retained_stream_bytes":len(stream["response"]["content"]["text"]),
                "untrusted_tls_rejected":True,"unregistered_loopback_port":403,"websocket_directions":["send","receive"],
                "checks":checks}
    (result/"verification.json").write_text(json.dumps(evidence,ensure_ascii=False,indent=2)+"\n")
    print(json.dumps(evidence,ensure_ascii=False))

if __name__ == "__main__":
    asyncio.run(main())
