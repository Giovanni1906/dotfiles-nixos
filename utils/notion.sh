#!/usr/bin/env bash
# =============================================================================
# Lanzador de Notion y Notion Calendar en modo App sin distracciones (Wayland)
# =============================================================================
# Uso:
#   utils/notion.sh            -> Abre Notion (https://www.notion.so)
#   utils/notion.sh calendar   -> Abre Notion Calendar (https://calendar.notion.so)
#   utils/notion.sh sync       -> Re-sincroniza cookies desde Zen Browser

set -euo pipefail

MODO="${1:-notion}"
PERFIL_DIR="$HOME/.local/share/notion-pwa"
mkdir -p "$PERFIL_DIR/Default"

# Preconfigurar preferencias del perfil para permitir popups OAuth (Microsoft/Google)
PREFS_FILE="$PERFIL_DIR/Default/Preferences"
if [ ! -f "$PREFS_FILE" ]; then
    cat > "$PREFS_FILE" <<'EOF'
{
  "profile": {
    "default_content_setting_values": {
      "popups": 1
    },
    "content_settings": {
      "exceptions": {
        "popups": {
          "https://[*.]notion.so,*": { "setting": 1 },
          "https://[*.]notion.com,*": { "setting": 1 },
          "https://[*.]microsoft.com,*": { "setting": 1 },
          "https://[*.]microsoftonline.com,*": { "setting": 1 },
          "https://[*.]live.com,*": { "setting": 1 }
        }
      }
    }
  }
}
EOF
else
    python3 - "$PREFS_FILE" <<'PY' 2>/dev/null || true
import json, sys, pathlib
p = pathlib.Path(sys.argv[1])
d = json.loads(p.read_text())
prof = d.setdefault("profile", {})
prof.setdefault("default_content_setting_values", {})["popups"] = 1
exc = prof.setdefault("content_settings", {}).setdefault("exceptions", {}).setdefault("popups", {})
for domain in ("https://[*.]notion.so,*", "https://[*.]notion.com,*", "https://[*.]microsoft.com,*", "https://[*.]microsoftonline.com,*", "https://[*.]live.com,*"):
    exc[domain] = {"setting": 1}
p.write_text(json.dumps(d))
PY
fi

# Si el perfil de Notion aún no tiene token_v2 (o se pide 'sync') y no hay una ventana corriendo,
# importa automáticamente la sesión activa desde Zen Browser vía CDP (Network.setCookies + Browser.close).
sincronizar_sesion_zen() {
    local forzar="${1:-0}"
    if pgrep -f "chromium.*notion-pwa" >/dev/null 2>&1; then
        return 0
    fi
    python3 - "$PERFIL_DIR" "$forzar" <<'PY' 2>/dev/null || true
import sqlite3, shutil, tempfile, os, sys, json, time, socket, base64, urllib.request, subprocess, glob

perfil_dir = sys.argv[1]
forzar = sys.argv[2] == "1"
cookies_db = os.path.join(perfil_dir, "Default", "Cookies")

if not forzar and os.path.exists(cookies_db):
    try:
        con = sqlite3.connect(cookies_db)
        has_token = con.execute("SELECT 1 FROM cookies WHERE host_key LIKE '%notion%' AND name='token_v2' LIMIT 1").fetchone()
        con.close()
        if has_token:
            sys.exit(0)
    except Exception:
        pass

zen_patterns = [
    os.path.expanduser("~/.var/app/app.zen_browser.zen/.zen/*/cookies.sqlite"),
    os.path.expanduser("~/.zen/*/cookies.sqlite"),
    os.path.expanduser("~/.mozilla/firefox/*/cookies.sqlite"),
]
zen_dbs = []
for pat in zen_patterns:
    zen_dbs.extend(glob.glob(pat))

rows = []
for zdb in zen_dbs:
    try:
        tmp = tempfile.mktemp()
        shutil.copy2(zdb, tmp)
        con = sqlite3.connect(tmp)
        r = con.execute("SELECT host, name, value, path, expiry, isSecure, isHttpOnly, sameSite FROM moz_cookies WHERE host LIKE '%notion%' OR host LIKE '%microsoft%' OR host LIKE '%live.com%'").fetchall()
        con.close()
        os.remove(tmp)
        if any(x[1] == "token_v2" for x in r):
            rows = r
            break
    except Exception:
        pass

if not rows:
    sys.exit(0)

proc = subprocess.Popen([
    "chromium",
    "--headless=new",
    "--remote-debugging-port=9444",
    "--remote-allow-origins=*",
    f"--user-data-dir={perfil_dir}",
    "about:blank"
], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

try:
    ws_url = None
    for _ in range(30):
        try:
            targets = json.loads(urllib.request.urlopen("http://127.0.0.1:9444/json/list").read())
            if targets:
                ws_url = targets[0]["webSocketDebuggerUrl"]
                break
        except Exception:
            pass
        time.sleep(0.2)
    if not ws_url:
        sys.exit(0)

    path = "/" + ws_url.split("/", 3)[3]
    s = socket.create_connection(("127.0.0.1", 9444))
    key = base64.b64encode(os.urandom(16)).decode()
    req = f"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:9444\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    s.sendall(req.encode())
    resp = s.recv(4096)
    if b"HTTP/1.1 101" not in resp:
        sys.exit(0)

    def send_cdp(msg_id, method, params):
        msg = json.dumps({"id": msg_id, "method": method, "params": params}).encode()
        header = bytearray([0x81])
        l = len(msg)
        if l < 126:
            header.append(0x80 | l)
        elif l < 65536:
            header.append(0x80 | 126)
            header.extend(l.to_bytes(2, "big"))
        else:
            header.append(0x80 | 127)
            header.extend(l.to_bytes(8, "big"))
        mask = os.urandom(4)
        header.extend(mask)
        masked = bytearray(b ^ mask[i % 4] for i, b in enumerate(msg))
        s.sendall(header + masked)
        return s.recv(65536)

    now_sec = time.time()
    cookies_payload = []
    for host, name, value, cpath, expiry, is_sec, is_http, same_site in rows:
        ss_val = same_site & 0xFF
        c = {
            "name": name,
            "value": value,
            "domain": host,
            "path": cpath or "/",
            "secure": bool(is_sec),
            "httpOnly": bool(is_http),
            "expires": now_sec + 86400 * 300,
        }
        if ss_val == 2:
            c["sameSite"] = "Strict"
        elif ss_val == 1:
            c["sameSite"] = "Lax"
        elif is_sec:
            c["sameSite"] = "None"
        cookies_payload.append(c)
        if name in ("token_v2", "notion_user_id", "notion_users", "file_token"):
            for extra_dom in (".notion.so", ".www.notion.so", ".app.notion.com", ".notion.com"):
                c2 = dict(c, domain=extra_dom, secure=True, sameSite="Lax")
                cookies_payload.append(c2)

    send_cdp(1, "Network.setCookies", {"cookies": cookies_payload})
    send_cdp(2, "Browser.close", {})
    s.close()
    proc.wait(timeout=5)
except Exception:
    proc.terminate()
    proc.wait()
PY
}

if [ "$MODO" = "sync" ]; then
    sincronizar_sesion_zen 1
    exit 0
fi

sincronizar_sesion_zen 0

case "$MODO" in
    calendar|calendario)
        URL="https://calendar.notion.so"
        ;;
    *)
        URL="https://www.notion.so"
        ;;
esac

exec chromium \
    --enable-features=UseOzonePlatform \
    --ozone-platform=wayland \
    --disable-popup-blocking \
    --no-first-run \
    --no-default-browser-check \
    --user-data-dir="$PERFIL_DIR" \
    --app="$URL"
