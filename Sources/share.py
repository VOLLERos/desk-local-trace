"""Build a shareable HAR from known fields; never copy imported HAR extensions."""
import argparse
import base64
import json
import re
import sys
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

MASK = "[REDACTED]"
OMIT = "[正文已省略]"
DEFAULT = ("authorization proxy-authorization cookie set-cookie password passwd secret token "
           "access_token refresh_token id_token api_key x-api-key session sessionid csrf_token").split()


def norm(s):
    return re.sub(r"[\W_]+", "", str(s)).casefold()


def cleaned_entry(entry, fields):
    def private(key):
        n = norm(key)
        return n in fields or n.endswith(("token", "password", "secret", "apikey"))

    def pairs(items):
        return [(k, MASK if private(k) else v) for k, v in items]

    def clean_obj(obj):
        if isinstance(obj, list):
            return [clean_obj(v) for v in obj]
        if isinstance(obj, dict):
            return {k: MASK if private(k) else clean_obj(v) for k, v in obj.items()}
        return obj

    def mime(value):
        value = str(value).partition(";")[0].strip().lower()
        return value if re.fullmatch(r"[\w.+-]+/[\w.+-]+", value) else "application/octet-stream"

    def head(rows):
        out = []
        for row in rows:
            k, v = row.get("name", ""), str(row.get("value", ""))
            if private(k):
                v = MASK
            elif k.casefold() == "content-type":
                v = mime(v)
            elif k.casefold() == "content-length" and v.isdecimal():
                pass
            else:
                v = MASK
            out.append({"name": k, "value": v})
        return out

    def numbers(obj, names):
        return {k: obj[k] for k in names if type(obj.get(k)) in (int, float)}

    def body(src):
        typ = mime(src.get("mimeType", ""))
        raw = src.get("text")
        result = {"mimeType": typ, **numbers(src, ["size"])}
        if raw is None and src.get("params") and typ == "application/x-www-form-urlencoded":
            raw = urlencode([(p.get("name", ""), p.get("value", "")) for p in src["params"]])
        if not raw:
            return result
        result["text"] = OMIT
        if entry.get("_truncated"):
            return result
        try:
            if src.get("encoding") == "base64":
                raw = base64.b64decode(raw, validate=True).decode("utf-8")
            if typ.endswith(("/json", "+json")):
                result["text"] = json.dumps(clean_obj(json.loads(raw)), ensure_ascii=False)
            elif typ == "application/x-www-form-urlencoded":
                ps = pairs(parse_qsl(raw, keep_blank_values=True, strict_parsing=True))
                result["text"] = urlencode(ps)
                result["params"] = [{"name": k, "value": v} for k, v in ps]
        except (TypeError, ValueError, UnicodeError, RecursionError):
            pass
        return result

    req, res = entry["request"], entry["response"]
    u = urlsplit(req["url"])
    hostname = u.hostname or ""
    host = "[" + hostname + "]" if ":" in hostname else hostname
    host += ":" + str(u.port) if u.port else ""
    query = pairs(parse_qsl(u.query, keep_blank_values=True))
    request = {"url": urlunsplit((u.scheme, host, u.path, urlencode(query), "")),
               "method": req["method"], "httpVersion": req.get("httpVersion", ""),
               "headers": head(req.get("headers", [])), "cookies": [],
               "headersSize": -1, "bodySize": req.get("bodySize", -1),
               "queryString": [{"name": k, "value": v} for k, v in query]}
    if req.get("postData"):
        request["postData"] = body(req["postData"])
    response = {"status": res["status"], "statusText": "", "httpVersion": res.get("httpVersion", ""),
                "headers": head(res.get("headers", [])), "cookies": [], "redirectURL": "",
                "headersSize": -1, "bodySize": res.get("bodySize", -1),
                "content": body(res.get("content", {}))}
    response["content"].setdefault("size", 0)
    if res.get("_error"):
        response["_error"] = "连接未完成"
    out = {"startedDateTime": entry.get("startedDateTime", ""), "time": entry.get("time", 0),
           "request": request, "response": response, "cache": {},
           "timings": numbers(entry.get("timings", {}), ["blocked","dns","connect","ssl","send","wait","receive"])}
    if entry.get("_failureStage") in ("客户端 TLS 握手", "服务端 TLS 握手", "连接测试服务", "HTTP 传输"):
        out["_failureStage"] = entry["_failureStage"]
    if "_webSocketMessages" in entry:
        out["_webSocketMessages"] = []
        for msg in entry["_webSocketMessages"]:
            value = OMIT
            if msg.get("opcode") == 1 and not msg.get("_truncated"):
                try:
                    obj = json.loads(msg.get("data", ""))
                    if isinstance(obj, (dict, list)):
                        value = json.dumps(clean_obj(obj), ensure_ascii=False)
                except (ValueError, TypeError, RecursionError):
                    pass
            out["_webSocketMessages"].append({"type": "send" if msg.get("type") == "send" else "receive",
                                             **numbers(msg, ["time","opcode"]), "data": value})
    return out


def export(har, extra):
    fields = {norm(k) for k in [*DEFAULT, *extra] if k.strip()}
    entries = [cleaned_entry(e, fields) for e in har["log"]["entries"]]
    return {"log": {"version": "1.2", "creator": {"name": "本机请求台", "version": "1.0"}, "entries": entries}}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source")
    parser.add_argument("target")
    parser.add_argument("fields", nargs="?", default="")
    args = parser.parse_args()
    with open(args.source, encoding="utf-8") as f:
        result = export(json.load(f), re.split(r"[,，\s]+", args.fields))
    with open(args.target, "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=2, allow_nan=False)
