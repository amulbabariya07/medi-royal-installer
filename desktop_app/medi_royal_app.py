import base64
import html
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
import webview


def get_app_dir():
    """Return the directory where the executable or script resides."""
    if getattr(sys, "frozen", False):
        return os.path.dirname(sys.executable)
    return os.path.dirname(os.path.abspath(__file__))


def get_app_branding(app_dir):
    """Load custom desktop app name, icon path, and logo data URI from app_config.json."""
    branding = {
        "app_name": "Medi Royal ERP",
        "icon_path": os.path.join(app_dir, "app_icon.ico"),
        "logo_path": os.path.join(app_dir, "app_logo.png"),
        "logo_data_uri": "",
    }
    config_path = os.path.join(app_dir, "app_config.json")
    if os.path.exists(config_path):
        try:
            with open(config_path, "r", encoding="utf-8-sig") as f:
                data = json.load(f)
            if isinstance(data, dict):
                name = str(data.get("app_name") or "").strip()
                if name:
                    branding["app_name"] = name
                for key in ("icon_path", "logo_path"):
                    val = str(data.get(key) or "").strip()
                    if val:
                        branding[key] = val if os.path.isabs(val) else os.path.join(app_dir, val)
        except Exception:
            pass

    logo_path = branding["logo_path"]
    if os.path.exists(logo_path):
        try:
            ext = os.path.splitext(logo_path)[1].lower().lstrip(".")
            mime = "image/jpeg" if ext in ("jpg", "jpeg") else ("image/x-icon" if ext == "ico" else "image/png")
            with open(logo_path, "rb") as f:
                b64 = base64.b64encode(f.read()).decode("ascii")
            branding["logo_data_uri"] = f"data:{mime};base64,{b64}"
        except Exception:
            pass
    return branding


def apply_window_icon(window, icon_path, logo_path):
    """Apply the configured custom icon onto the WinForms window titlebar and taskbar."""
    native = getattr(window, "native", None)
    if not native:
        return
    try:
        import clr
        clr.AddReference("System")
        clr.AddReference("System.Drawing")
        from System import Action
        from System.Drawing import Bitmap, Icon

        def _set_icon():
            if os.path.exists(icon_path):
                try:
                    native.Icon = Icon(icon_path)
                    return
                except Exception:
                    pass
            if os.path.exists(logo_path):
                bmp = Bitmap(logo_path)
                try:
                    native.Icon = Icon.FromHandle(bmp.GetHicon())
                finally:
                    bmp.Dispose()

        if getattr(native, "InvokeRequired", False):
            native.Invoke(Action(_set_icon))
        else:
            _set_icon()
    except Exception:
        pass


def get_server_url(app_dir):
    """Read the Odoo server URL from server_url.txt, creating a default if missing."""
    config_path = os.path.join(app_dir, "server_url.txt")
    default_url = "http://127.0.0.1:8069"
    if not os.path.exists(config_path):
        with open(config_path, "w", encoding="utf-8") as f:
            f.write(default_url + "\n")
        return default_url
    with open(config_path, "r", encoding="utf-8-sig") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                return line.rstrip("/")
    return default_url


def is_server_ready(url, timeout=2.0):
    """Check whether the Odoo HTTP server is reachable."""
    probe_url = f"{url}/web/health"
    try:
        with urllib.request.urlopen(probe_url, timeout=timeout) as resp:
            return resp.status < 500
    except urllib.error.HTTPError as err:
        return err.code < 500
    except Exception:
        try:
            with urllib.request.urlopen(url, timeout=timeout) as resp:
                return resp.status < 500
        except urllib.error.HTTPError as err:
            return err.code < 500
        except Exception:
            return False


def loading_html(server_url, app_name, logo_data_uri):
    safe_url = html.escape(server_url)
    safe_name = html.escape(app_name)
    logo_block = (
        f'<img src="{logo_data_uri}" alt="{safe_name}" class="app-logo">'
        if logo_data_uri
        else ""
    )
    return f"""<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>{safe_name}</title>
<style>
  body {{
    margin: 0; height: 100vh; display: flex; align-items: center; justify-content: center;
    font-family: 'Segoe UI', Tahoma, sans-serif; background: #0f172a; color: #f8fafc;
  }}
  .card {{
    text-align: center; padding: 36px 44px; border-radius: 14px;
    background: #1e293b; box-shadow: 0 20px 50px rgba(0,0,0,0.45); max-width: 460px;
  }}
  .app-logo {{
    width: 76px; height: 76px; object-fit: contain; display: block;
    margin: 0 auto 14px; border-radius: 12px;
  }}
  h1 {{ margin: 0 0 10px; font-size: 24px; color: #38bdf8; }}
  p {{ margin: 8px 0; color: #cbd5e1; font-size: 14px; line-height: 1.5; }}
  .spinner {{
    width: 38px; height: 38px; border: 4px solid #334155; border-top-color: #38bdf8;
    border-radius: 50%; animation: spin 0.9s linear infinite; margin: 20px auto;
  }}
  @keyframes spin {{ to {{ transform: rotate(360deg); }} }}
  code {{ background: #0f172a; padding: 3px 8px; border-radius: 6px; color: #93c5fd; }}
  .btn {{
    display: none; margin-top: 18px; padding: 10px 22px; border: none; border-radius: 8px;
    background: #2563eb; color: #fff; font-size: 14px; font-weight: 600; cursor: pointer;
  }}
  .btn:hover {{ background: #1d4ed8; }}
</style>
</head>
<body>
  <div class="card">
    {logo_block}
    <h1>{safe_name}</h1>
    <div id="spinner" class="spinner"></div>
    <p id="status">Connecting to {safe_name} Server...</p>
    <p><code>{safe_url}</code></p>
    <p id="hint" style="display:none; color:#fca5a5;">
      Server is not responding. Ensure Main Server PC / MediRoyalOdoo service is running, or check <code>server_url.txt</code>.
    </p>
    <button id="retry" class="btn" data-url="{safe_url}" onclick="window.location.href=this.getAttribute('data-url')">Retry Now</button>
  </div>
  <script>
    setTimeout(function() {{
      var el = document.getElementById('hint');
      var sp = document.getElementById('spinner');
      var st = document.getElementById('status');
      var bt = document.getElementById('retry');
      if (el) el.style.display = 'block';
      if (sp) sp.style.display = 'none';
      if (st) st.textContent = 'Unable to connect automatically.';
      if (bt) bt.style.display = 'inline-block';
    }}, 35000);
  </script>
</body>
</html>"""


def create_branded_window(branding, url=None, html_body=None):
    """Create the PyWebView window with configured title and runtime taskbar/titlebar icon."""
    window = webview.create_window(
        title=branding["app_name"],
        url=url,
        html=html_body,
        maximized=True,
        confirm_close=True,
        text_select=True,
    )

    def _on_shown(*_args):
        apply_window_icon(window, branding["icon_path"], branding["logo_path"])

    window.events.shown += _on_shown
    return window


def main():
    app_dir = get_app_dir()
    server_url = get_server_url(app_dir)
    branding = get_app_branding(app_dir)
    cache_dir = os.path.join(app_dir, "webview_cache")
    os.makedirs(cache_dir, exist_ok=True)

    webview.settings["ALLOW_DOWNLOADS"] = True

    if is_server_ready(server_url, timeout=1.5):
        create_branded_window(branding, url=server_url)
        webview.start(gui="edgechromium", private_mode=False, storage_path=cache_dir)
        return

    window = create_branded_window(
        branding,
        html_body=loading_html(server_url, branding["app_name"], branding["logo_data_uri"]),
    )

    def wait_and_load():
        lan_fallback = "http://192.168.10.1:8069"
        is_local = any(h in server_url for h in ("127.0.0.1", "localhost"))
        deadline = time.time() + 35.0
        while time.time() < deadline:
            if is_server_ready(server_url, timeout=1.5):
                window.load_url(server_url)
                return
            if not is_local and server_url != lan_fallback and is_server_ready(lan_fallback, timeout=1.2):
                try:
                    config_path = os.path.join(app_dir, "server_url.txt")
                    with open(config_path, "w", encoding="utf-8") as f:
                        f.write(lan_fallback + "\n")
                except OSError:
                    pass
                window.load_url(lan_fallback)
                return
            time.sleep(1.0)

    threading.Thread(target=wait_and_load, daemon=True).start()
    webview.start(gui="edgechromium", private_mode=False, storage_path=cache_dir)


if __name__ == "__main__":
    main()
