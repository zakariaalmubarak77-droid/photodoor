# End-to-end test for the PhotoDoor relay, with no phone and no Mac.
#
# It starts the real relay, connects a MOCK phone agent that speaks the exact same frame
# protocol and raw-HTTP responses the Swift app produces, then drives the laptop side:
# sign in, list devices, and proxy GET / range / POST-stream requests through the tunnel.
#
# Run:  python3 Remote/relay/test_relay.py      (exit code 0 = all passed)

import asyncio
import json
import os
import sys

os.environ.setdefault("ACCESS_CODE", "665858")
os.environ.setdefault("SECRET", "test-secret-fixed")

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import aiohttp
from aiohttp import web
from aiohttp.test_utils import TestServer

import app as relay

ACCESS = os.environ["ACCESS_CODE"]
DEVICE_ID = "phone-abc123"
NAME = "آيفون البيت"
BLOB = bytes(range(256)) * 8  # 2048 bytes of known data for the range test

passed = 0
failed = 0


def check(cond, label):
    global passed, failed
    if cond:
        passed += 1
        print("  ok  -", label)
    else:
        failed += 1
        print("  FAIL-", label)


def raw_response(status_line, headers: dict, body: bytes) -> bytes:
    head = "HTTP/1.1 %s\r\n" % status_line
    for k, v in headers.items():
        head += "%s: %s\r\n" % (k, v)
    head += "\r\n"
    return head.encode("latin1") + body


async def mock_agent(url: str, ready: asyncio.Event, stop: asyncio.Event):
    """Pretends to be a PhotoDoor phone: replies to proxied requests exactly like the app."""
    session = aiohttp.ClientSession()
    ws = await session.ws_connect(url, heartbeat=30)
    await ws.send_str(json.dumps({"name": NAME}))
    ready.set()
    try:
        async for msg in ws:
            if msg.type != aiohttp.WSMsgType.BINARY:
                continue
            kind, reqid, payload = relay.unpack(msg.data)
            if kind != "Q":
                continue
            hlen = int.from_bytes(payload[:4], "big")
            head = payload[4:4 + hlen].decode("latin1")
            body = payload[4 + hlen:]
            lines = head.split("\r\n")
            method, target, _ = lines[0].split(" ", 2)
            hdrs = {}
            for ln in lines[1:]:
                if ":" in ln:
                    k, v = ln.split(":", 1)
                    hdrs[k.strip().lower()] = v.strip()
            path = target.split("?", 1)[0]

            # The relay must prove the laptop is authorised by injecting these.
            assert hdrs.get("x-pd-relay") == "1", "relay header missing"
            assert hdrs.get("cookie") == "pd=665858", "pin cookie missing"

            async def send_once(data: bytes):
                await ws.send_bytes(relay.pack("D", reqid, data))
                await ws.send_bytes(relay.pack("E", reqid))

            if path == "/who":
                out = json.dumps({"app": "PhotoDoor", "name": NAME}).encode()
                await send_once(raw_response("200 OK",
                    {"Content-Type": "application/json; charset=utf-8",
                     "Content-Length": str(len(out)), "Connection": "close"}, out))

            elif path == "/api/list":
                out = json.dumps({"total": 1, "offset": 0,
                                  "items": [{"id": "mock-1", "t": "i", "d": 1700000000}]}).encode()
                await send_once(raw_response("200 OK",
                    {"Content-Type": "application/json; charset=utf-8",
                     "Content-Length": str(len(out)), "Connection": "close"}, out))

            elif path == "/full":
                rng = hdrs.get("range", "")
                if rng.startswith("bytes="):
                    a, b = rng[6:].split("-")
                    a = int(a); b = int(b) if b else len(BLOB) - 1
                    part = BLOB[a:b + 1]
                    await send_once(raw_response("206 Partial Content",
                        {"Content-Type": "application/octet-stream",
                         "Content-Range": "bytes %d-%d/%d" % (a, b, len(BLOB)),
                         "Accept-Ranges": "bytes",
                         "Content-Length": str(len(part)), "Connection": "close"}, part))
                else:
                    await send_once(raw_response("200 OK",
                        {"Content-Type": "application/octet-stream",
                         "Content-Length": str(len(BLOB)), "Connection": "close"}, BLOB))

            elif path == "/api/zip" and method == "POST":
                # Streamed, no Content-Length (like the real ZIP): header, then body in pieces.
                ids = body.decode().split("\n")
                header = ("HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\n"
                          "Content-Disposition: attachment; filename=\"PhotoDoor.zip\"\r\n"
                          "Connection: close\r\n\r\n").encode()
                await ws.send_bytes(relay.pack("D", reqid, header))
                for i in ids:
                    await ws.send_bytes(relay.pack("D", reqid, ("ZIP[%s]" % i).encode()))
                await ws.send_bytes(relay.pack("E", reqid))

            else:
                out = b"not found"
                await send_once(raw_response("404 Not Found",
                    {"Content-Type": "text/plain", "Content-Length": str(len(out)),
                     "Connection": "close"}, out))
    except asyncio.CancelledError:
        pass
    finally:
        await ws.close()
        await session.close()


async def main():
    server = TestServer(relay.make_app())
    await server.start_server()
    base = str(server.make_url("/")).rstrip("/")

    token = relay.device_token(DEVICE_ID)
    agent_url = "%s/agent?id=%s&name=%s&token=%s" % (base, DEVICE_ID, "phone", token)
    ready = asyncio.Event()
    stop = asyncio.Event()
    agent_task = asyncio.create_task(mock_agent(agent_url, ready, stop))
    await asyncio.wait_for(ready.wait(), timeout=5)
    await asyncio.sleep(0.2)

    # unsafe=True so the cookie jar keeps cookies for the 127.0.0.1 test host
    # (a real deploy uses a hostname like onrender.com, where this is not needed).
    async with aiohttp.ClientSession(cookie_jar=aiohttp.CookieJar(unsafe=True)) as s:
        # Wrong code is rejected.
        async with s.post(base + "/api/login", json={"code": "000000"}) as r:
            check(r.status == 401, "wrong access code rejected")

        # Devices are hidden before sign-in.
        async with s.get(base + "/api/devices") as r:
            check(r.status == 403, "devices hidden before login")

        # Correct code signs in.
        async with s.post(base + "/api/login", json={"code": ACCESS}) as r:
            j = await r.json()
            check(r.status == 200 and j.get("ok") is True, "access code accepted")

        # The connected phone shows up.
        async with s.get(base + "/api/devices") as r:
            j = await r.json()
            devs = j.get("devices", [])
            check(any(d["id"] == DEVICE_ID and d["name"] == NAME for d in devs),
                  "phone listed with its Arabic name")

        d = base + "/d/" + DEVICE_ID

        # /who proxied through the tunnel.
        async with s.get(d + "/who") as r:
            j = await r.json()
            check(r.status == 200 and j.get("app") == "PhotoDoor", "proxied /who")

        # Gallery listing proxied.
        async with s.get(d + "/api/list?kind=a&offset=0&limit=3") as r:
            j = await r.json()
            check(r.status == 200 and j["items"][0]["id"] == "mock-1", "proxied /api/list")

        # Full file.
        async with s.get(d + "/full?id=mock-1") as r:
            data = await r.read()
            check(r.status == 200 and data == BLOB, "proxied full download (2048 bytes intact)")

        # Range request (video scrubbing) passes through as 206.
        async with s.get(d + "/full?id=mock-1", headers={"Range": "bytes=10-19"}) as r:
            data = await r.read()
            check(r.status == 206 and data == BLOB[10:20] and
                  r.headers.get("Content-Range") == "bytes 10-19/2048", "proxied range 206")

        # POST body + multi-chunk streamed response (the ZIP path).
        async with s.post(d + "/api/zip", data="mock-1\nmock-2\nmock-3") as r:
            data = await r.read()
            check(r.status == 200 and
                  r.headers.get("Content-Disposition", "").startswith("attachment"),
                  "proxied ZIP keeps attachment header")
            check(data == b"ZIP[mock-1]ZIP[mock-2]ZIP[mock-3]", "proxied ZIP streamed in order")

        # A request for a device that is not connected.
        async with s.get(base + "/d/ghost-device/api/list") as r:
            check(r.status == 502, "unknown device -> 502")

    agent_task.cancel()
    try:
        await agent_task
    except Exception:
        pass
    await server.close()

    print("\n%d passed, %d failed" % (passed, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
