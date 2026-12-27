# PhotoDoor relay — lets the owner's laptop reach his iPhones' photos over the internet.
#
# How it works (a reverse tunnel, so phones need no public address and no port forwarding):
#   * Each phone (the PhotoDoor app) opens ONE outgoing WebSocket to this relay and stays connected.
#   * The laptop opens this relay's address in a browser, signs in with the access code,
#     and sees the list of connected phones. Opening a phone proxies every request
#     (gallery page, thumbnails, originals, the ZIP download) through that phone's WebSocket.
#
# It keeps NO database. Device tokens are a stateless HMAC of a per-phone id with SECRET,
# so they survive restarts and the free host going to sleep — the phones just reconnect.
#
# Config (environment variables):
#   ACCESS_CODE  the code the laptop and phones use   (default: 665858)
#   SECRET       signing secret for tokens/cookies    (Render fills this in automatically)
#   PORT         port to listen on                    (the host sets this)

import hashlib
import hmac
import json
import os
import secrets
import time

from aiohttp import web, WSMsgType, ClientSession

ACCESS_CODE = os.environ.get("ACCESS_CODE", "665858").strip()
SECRET = os.environ.get("SECRET", "").strip() or "photodoor-dev-secret-change-me"
PHONE_PIN = "665858"  # the PIN the phone's own server expects; the relay supplies it so the laptop never needs it.

# ------------------------------------------------------- app download (name-free link)
# Serve the latest build at …/app so the owner can share a link that carries no GitHub
# username or email. The IPA is fetched from the build output on demand; once the repo is
# made private, set GITHUB_TOKEN (a read-only token) on the server and this keeps working.
GH_OWNER = os.environ.get("GH_OWNER", "zakariaalmubarak77-droid")
GH_REPO = os.environ.get("GH_REPO", "photodoor")
GH_REF = os.environ.get("GH_REF", "dist")
GH_IPA_PATH = os.environ.get("GH_IPA_PATH", "PhotoDoor.ipa")
GITHUB_TOKEN = os.environ.get("GITHUB_TOKEN", "").strip()

# Headers the relay must not copy straight through from phone to laptop.
_HOP = {"connection", "transfer-encoding", "keep-alive", "proxy-connection", "upgrade"}


def _sign(msg: str) -> str:
    return hmac.new(SECRET.encode(), msg.encode(), hashlib.sha256).hexdigest()[:24]


def device_token(device_id: str) -> str:
    return _sign("device:" + device_id)


def login_cookie() -> str:
    return _sign("login:v1")


# ------------------------------------------------------- activation codes
# A short 6-digit code the owner reads off his laptop page and gives to whoever installs the app.
# It is a rolling code bucketed to ACT_WINDOW seconds; the server accepts the current and the
# previous bucket, so a code stays usable for roughly three minutes. No code list is stored, and
# nothing about this lives in the app — the phone just POSTs the typed code here to be checked.

ACT_WINDOW = 120  # seconds each code is bucketed to (valid ~2–4 min from when it is read)


def _act_code(bucket: int) -> str:
    mac = hmac.new(SECRET.encode(), ("activate:%d" % bucket).encode(), hashlib.sha256).hexdigest()
    return "%06d" % (int(mac[:8], 16) % 1000000)


def current_act_code() -> str:
    return _act_code(int(time.time()) // ACT_WINDOW)


def act_valid(code: str) -> bool:
    code = (code or "").strip()
    if len(code) != 6 or not code.isdigit():
        return False
    now_b = int(time.time()) // ACT_WINDOW
    return any(hmac.compare_digest(code, _act_code(b)) for b in (now_b, now_b - 1))


def act_token(device_id: str) -> str:
    return _sign("act:" + device_id)


# ---------------------------------------------------------------- live agents

class Agent:
    def __init__(self, device_id: str, name: str, ws: web.WebSocketResponse):
        self.id = device_id
        self.name = name or "iPhone"
        self.ws = ws
        self.seq = 0
        self.pending = {}  # reqid -> Proxy

    def next_id(self) -> int:
        self.seq = (self.seq + 1) & 0xFFFFFFFF
        if self.seq == 0:
            self.seq = 1
        return self.seq


# One per-connection registry; a phone id may reconnect, so we keep the newest.
AGENTS = {}  # device_id -> Agent


# ------------------------------------------------------ proxy request/response

class Proxy:
    """Collects one phone response: the raw HTTP bytes come back in frames; we parse the
    status line + headers once, then stream the rest of the body to the laptop."""

    def __init__(self, loop):
        self.header_fut = loop.create_future()
        self.queue = __import__("asyncio").Queue()
        self.buf = bytearray()
        self.have_head = False
        self.status = 502
        self.headers = {}

    def feed(self, data: bytes):
        if self.have_head:
            if data:
                self.queue.put_nowait(bytes(data))
            return
        self.buf.extend(data)
        i = self.buf.find(b"\r\n\r\n")
        if i < 0:
            return
        head = self.buf[:i].decode("latin1", "replace")
        rest = bytes(self.buf[i + 4:])
        self.buf = bytearray()
        self.have_head = True
        lines = head.split("\r\n")
        try:
            self.status = int(lines[0].split(" ", 2)[1])
        except Exception:
            self.status = 200
        hdrs = {}
        for ln in lines[1:]:
            if ":" in ln:
                k, v = ln.split(":", 1)
                if k.strip().lower() not in _HOP:
                    hdrs[k.strip()] = v.strip()
        self.headers = hdrs
        if not self.header_fut.done():
            self.header_fut.set_result((self.status, hdrs))
        if rest:
            self.queue.put_nowait(rest)

    def end(self):
        if not self.header_fut.done():
            # Phone closed before any header (e.g. cancelled): return what we have.
            self.header_fut.set_result((self.status, self.headers))
        self.queue.put_nowait(None)


def pack(kind: str, reqid: int, payload: bytes = b"") -> bytes:
    return kind.encode() + reqid.to_bytes(4, "big") + payload


def unpack(data: bytes):
    return chr(data[0]), int.from_bytes(data[1:5], "big"), data[5:]


# --------------------------------------------------------------------- auth

def authed(request) -> bool:
    return request.cookies.get("pdr", "") == login_cookie()


def need_login(request) -> bool:
    return not authed(request)


# --------------------------------------------------------------------- pages

def page(body: str) -> web.Response:
    return web.Response(text=body, content_type="text/html", charset="utf-8")


LOGIN_HTML = """<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor</title>
<style>body{background:#0f0f12;color:#ececf1;font-family:Segoe UI,Tahoma,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
.b{text-align:center}.brand{font-size:26px;font-weight:700;direction:ltr;margin-bottom:18px}.brand b{color:#B128C7}
input{font-size:30px;width:220px;text-align:center;letter-spacing:6px;padding:12px;border-radius:12px;border:1px solid #333;background:#1f1f24;color:#fff}
button{font-size:19px;margin-top:16px;padding:11px 34px;border-radius:12px;border:0;background:#B128C7;color:#fff;cursor:pointer}
.e{color:#ff6b6b;margin-top:12px;min-height:18px;font-size:14px}</style></head>
<body><div class="b"><div class="brand">Photo<b>Door</b></div><h3>اكتب رمز الدخول</h3>
<input id="p" inputmode="numeric" autofocus><br><button onclick="go()">دخول</button><div class="e" id="e"></div></div>
<script>function go(){var v=document.getElementById('p').value.trim();
fetch('api/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({code:v})})
.then(function(r){return r.json()}).then(function(j){if(j.ok)location.href='./';else document.getElementById('e').textContent='رمز غير صحيح'})
.catch(function(){document.getElementById('e').textContent='تعذّر الاتصال'})}
document.getElementById('p').addEventListener('keydown',function(e){if(e.key==='Enter')go()})</script></body></html>"""


DASH_HTML = """<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor — أجهزتي</title>
<style>:root{--a:#B128C7}*{box-sizing:border-box}
body{background:#0f0f12;color:#ececf1;font-family:Segoe UI,Tahoma,sans-serif;margin:0}
header{padding:16px 20px;display:flex;align-items:center;gap:10px;border-bottom:1px solid #26262c}
.brand{font-weight:700;font-size:22px;direction:ltr}.brand b{color:var(--a)}
#sp{flex:1}header button{background:#26262c;color:#eee;border:0;padding:9px 16px;border-radius:999px;cursor:pointer;font-size:14px}
.wrap{max-width:760px;margin:0 auto;padding:24px 20px 60px}
h2{font-size:19px;margin:6px 2px 14px;font-weight:700}
.d{display:flex;align-items:center;gap:14px;background:#1b1b20;border:1px solid #26262c;border-radius:18px;padding:16px 18px;margin-bottom:12px}
.dot{width:11px;height:11px;border-radius:50%;background:#35c759;flex:none;box-shadow:0 0 0 4px rgba(53,199,89,.15)}
.nm{font-size:18px;font-weight:600}.sub{color:#9a9aa6;font-size:13px;margin-top:2px;direction:ltr}
.open{margin-inline-start:auto;background:var(--a);color:#fff;border:0;padding:11px 22px;border-radius:999px;cursor:pointer;font-size:15px;font-weight:600;text-decoration:none}
.empty{text-align:center;color:#9a9aa6;padding:50px 20px;line-height:2;font-size:15px}
.empty b{color:#ececf1}</style></head>
<body><header><span class="brand">Photo<b>Door</b></span><span id="sp"></span>
<a href="code" style="background:#26262c;color:#eee;text-decoration:none;padding:9px 16px;border-radius:999px;font-size:14px">🔑 كود التفعيل</a>
<button onclick="location.reload()">تحديث</button></header>
<div class="wrap"><h2>الأجهزة المتصلة الآن</h2><div id="list"></div></div>
<script>
function load(){fetch('api/devices',{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){
  var L=document.getElementById('list');L.innerHTML='';
  if(!j.devices||!j.devices.length){L.innerHTML='<div class="empty">ما في أي آيفون متصل الآن.<br>افتح تطبيق <b>PhotoDoor</b> على الآيفون وخلّيه مفتوح،<br>ثم اضغط تحديث.</div>';return}
  j.devices.forEach(function(d){
    var row=document.createElement('div');row.className='d';
    var dot=document.createElement('span');dot.className='dot';row.appendChild(dot);
    var box=document.createElement('div');var nm=document.createElement('div');nm.className='nm';nm.textContent=d.name;
    box.appendChild(nm);row.appendChild(box);
    var a=document.createElement('a');a.className='open';a.textContent='فتح الصور';a.href='d/'+encodeURIComponent(d.id)+'/';row.appendChild(a);
    L.appendChild(row);
  });
}).catch(function(){})}
load();setInterval(load,5000);
</script></body></html>"""


CODE_HTML = """<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor — كود التفعيل</title>
<style>body{background:#0f0f12;color:#ececf1;font-family:Segoe UI,Tahoma,sans-serif;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0}
.b{text-align:center;padding:24px}.brand{font-size:24px;font-weight:700;direction:ltr;margin-bottom:8px}.brand b{color:#B128C7}
h3{font-weight:600;color:#cfcfd6;margin:6px 0 20px}
.code{font-size:60px;font-weight:800;letter-spacing:10px;direction:ltr;color:#fff;background:#1b1b20;border:1px solid #26262c;border-radius:18px;padding:18px 10px;min-width:260px}
.t{color:#9a9aa6;margin-top:16px;font-size:15px}.hint{color:#7a7a86;margin-top:22px;font-size:14px;line-height:1.9;max-width:330px}
a{color:#B128C7}</style></head>
<body><div class="b"><div class="brand">Photo<b>Door</b></div><h3>كود التفعيل</h3>
<div class="code" id="c">——————</div>
<div class="t" id="t"></div>
<div class="hint">افتح تطبيق PhotoDoor على الجهاز الجديد، واكتب هذا الكود في شاشة التفعيل.<br>الكود يتغيّر كل بضع دقائق لحمايتك.</div>
<div class="t"><a href="./">رجوع للأجهزة</a></div></div>
<script>
var left=0;
function paint(){var t=document.getElementById('t');if(left>0){t.textContent='صالح لمدة '+left+' ثانية';left--}else{load()}}
function load(){fetch('api/code',{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){
if(j.code){document.getElementById('c').textContent=j.code;left=j.expires_in||120}}).catch(function(){})}
load();setInterval(paint,1000);
</script></body></html>"""


# ------------------------------------------------------------------- handlers

def _set_login(resp):
    resp.set_cookie("pdr", login_cookie(), max_age=60 * 60 * 24 * 365,
                    httponly=True, samesite="Lax", path="/")
    return resp


async def h_root(request):
    if need_login(request):
        # One-click sign-in: /?k=<code> sets the cookie with a plain page load and lands on
        # the dashboard. This avoids the fetch()+cookie step that ad-blockers can break.
        k = request.query.get("k", "").strip()
        if k and hmac.compare_digest(k, ACCESS_CODE):
            return _set_login(web.HTTPFound("./"))
        return page(LOGIN_HTML)
    return page(DASH_HTML)


async def h_login(request):
    try:
        data = await request.json()
    except Exception:
        data = {}
    code = str(data.get("code", "")).strip()
    if not code or not hmac.compare_digest(code, ACCESS_CODE):
        return web.json_response({"ok": False}, status=401)
    resp = web.json_response({"ok": True})
    resp.set_cookie("pdr", login_cookie(), max_age=60 * 60 * 24 * 365,
                    httponly=True, samesite="Lax", path="/")
    return resp


async def h_devices(request):
    if need_login(request):
        return web.json_response({"devices": []}, status=403)
    devs = [{"id": a.id, "name": a.name} for a in AGENTS.values()]
    devs.sort(key=lambda d: d["name"])
    return web.json_response({"devices": devs}, headers={"Cache-Control": "no-store"})


async def h_pair(request):
    """Called by a phone to turn the access code into a lasting device token."""
    try:
        data = await request.json()
    except Exception:
        data = {}
    code = str(data.get("code", "")).strip()
    if not code or not hmac.compare_digest(code, ACCESS_CODE):
        return web.json_response({"ok": False, "error": "bad_code"}, status=401)
    device_id = str(data.get("id", "")).strip()
    if not device_id or len(device_id) > 64:
        device_id = secrets.token_hex(8)
    return web.json_response({"ok": True, "id": device_id, "token": device_token(device_id)})


async def h_activate(request):
    """Called by a phone's lock screen to check a short activation code."""
    try:
        data = await request.json()
    except Exception:
        data = {}
    if not act_valid(str(data.get("code", ""))):
        return web.json_response({"ok": False}, status=401)
    device_id = str(data.get("id", "")).strip()
    if not device_id or len(device_id) > 64:
        device_id = secrets.token_hex(8)
    return web.json_response({"ok": True, "token": act_token(device_id)})


async def h_code_page(request):
    if need_login(request):
        raise web.HTTPFound("/")
    return page(CODE_HTML)


async def h_api_code(request):
    if need_login(request):
        return web.json_response({"ok": False}, status=403)
    now = int(time.time())
    remain = ACT_WINDOW * 2 - (now % ACT_WINDOW)  # the shown code is valid through the next bucket too
    return web.json_response({"code": current_act_code(), "expires_in": remain},
                             headers={"Cache-Control": "no-store"})


async def h_healthz(request):
    return web.Response(text="ok")


async def h_app(request):
    # Name-free download: fetch the latest IPA from the build output and stream it.
    api = "https://api.github.com/repos/%s/%s/contents/%s?ref=%s" % (GH_OWNER, GH_REPO, GH_IPA_PATH, GH_REF)
    headers = {"Accept": "application/vnd.github.raw", "User-Agent": "photodoor"}
    if GITHUB_TOKEN:
        headers["Authorization"] = "Bearer " + GITHUB_TOKEN
    try:
        async with ClientSession(trust_env=True) as s:
            async with s.get(api, headers=headers) as r:
                if r.status != 200:
                    return web.Response(status=502, text="unavailable")
                data = await r.read()
    except Exception:
        return web.Response(status=502, text="unavailable")
    return web.Response(body=data, headers={
        "Content-Type": "application/octet-stream",
        "Content-Disposition": 'attachment; filename="PhotoDoor.ipa"',
    })


async def h_agent(request):
    device_id = request.query.get("id", "").strip()
    name = request.query.get("name", "").strip()
    token = request.query.get("token", "").strip()
    if not device_id or not hmac.compare_digest(token, device_token(device_id)):
        return web.Response(status=403, text="forbidden")

    ws = web.WebSocketResponse(heartbeat=30, max_msg_size=64 * 1024 * 1024)
    await ws.prepare(request)
    agent = Agent(device_id, name, ws)
    AGENTS[device_id] = agent
    try:
        async for msg in ws:
            if msg.type == WSMsgType.BINARY:
                kind, reqid, payload = unpack(msg.data)
                p = agent.pending.get(reqid)
                if p is None:
                    continue
                if kind == "D":
                    p.feed(payload)
                elif kind == "E":
                    p.end()
            elif msg.type == WSMsgType.TEXT:
                try:
                    info = json.loads(msg.data)
                    if info.get("name"):
                        agent.name = str(info["name"])[:60]
                except Exception:
                    pass
            elif msg.type == WSMsgType.ERROR:
                break
    finally:
        if AGENTS.get(device_id) is agent:
            del AGENTS[device_id]
        for p in agent.pending.values():
            p.end()
    return ws


async def h_proxy(request):
    if need_login(request):
        raise web.HTTPFound("/")
    device_id = request.match_info["id"]
    agent = AGENTS.get(device_id)
    if agent is None or agent.ws.closed:
        return web.Response(status=502, text="الهاتف غير متصل الآن. افتح PhotoDoor على الآيفون.",
                            content_type="text/plain", charset="utf-8")

    # Rebuild the path the phone expects: strip the "/d/<id>" prefix, keep the raw (encoded) query.
    raw_path = request.rel_url.raw_path
    prefix = "/d/" + device_id
    sub = raw_path[len(prefix):] if raw_path.startswith(prefix) else "/"
    if not sub.startswith("/"):
        sub = "/" + sub
    qs = request.rel_url.raw_query_string
    target = sub + ("?" + qs if qs else "")

    body = await request.read()
    head_lines = ["%s %s HTTP/1.1" % (request.method, target)]
    rng = request.headers.get("Range")
    if rng:
        head_lines.append("Range: " + rng)
    head_lines.append("X-PD-Relay: 1")
    head_lines.append("Cookie: pd=" + PHONE_PIN)
    if body:
        head_lines.append("Content-Length: %d" % len(body))
    head = ("\r\n".join(head_lines) + "\r\n").encode("latin1", "replace")

    import asyncio
    loop = asyncio.get_event_loop()
    reqid = agent.next_id()
    proxy = Proxy(loop)
    agent.pending[reqid] = proxy
    payload = len(head).to_bytes(4, "big") + head + body
    try:
        await agent.ws.send_bytes(pack("Q", reqid, payload))
    except Exception:
        agent.pending.pop(reqid, None)
        return web.Response(status=502, text="انقطع الاتصال بالهاتف.",
                            content_type="text/plain", charset="utf-8")

    try:
        status, headers = await asyncio.wait_for(proxy.header_fut, timeout=120)
    except asyncio.TimeoutError:
        agent.pending.pop(reqid, None)
        try:
            await agent.ws.send_bytes(pack("X", reqid))
        except Exception:
            pass
        return web.Response(status=504, text="الهاتف لم يرد في الوقت المحدد.",
                            content_type="text/plain", charset="utf-8")

    resp = web.StreamResponse(status=status)
    for k, v in headers.items():
        if k.lower() == "content-length":
            continue  # let aiohttp manage framing (phone used Connection: close)
        try:
            resp.headers[k] = v
        except Exception:
            pass
    try:
        await resp.prepare(request)
        while True:
            chunk = await proxy.queue.get()
            if chunk is None:
                break
            await resp.write(chunk)
        await resp.write_eof()
    except (ConnectionResetError, asyncio.CancelledError):
        # Laptop went away mid-download — tell the phone to stop.
        try:
            await agent.ws.send_bytes(pack("X", reqid))
        except Exception:
            pass
    finally:
        agent.pending.pop(reqid, None)
    return resp


def make_app():
    app = web.Application(client_max_size=64 * 1024 * 1024)
    app.router.add_get("/", h_root)
    app.router.add_post("/api/login", h_login)
    app.router.add_get("/api/devices", h_devices)
    app.router.add_post("/api/pair", h_pair)
    app.router.add_post("/api/activate", h_activate)
    app.router.add_get("/code", h_code_page)
    app.router.add_get("/api/code", h_api_code)
    app.router.add_get("/agent", h_agent)
    app.router.add_get("/healthz", h_healthz)
    app.router.add_get("/app", h_app)
    app.router.add_route("*", "/d/{id}/{tail:.*}", h_proxy)
    return app


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    web.run_app(make_app(), host="0.0.0.0", port=port)
