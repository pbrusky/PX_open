import http.server
import json
import socket
import threading
import time
import subprocess
import sys
import uuid
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from config import (
    LAN_IP, HTTP_PORT, HTTPS_PORT, BROADCAST_IP,
    PROGRESS_FILE, MODULE_ID, SYSTEM_ID, SYSTEM_NAME,
    FRIGATE_CONFIG_PATH, FRIGATE_MEDIA_PATH, FRIGATE_CACHE_PATH,
    GO2RTC_CONFIG_PATH,
    CONFIG_FILE,
    FRIGATE_VERSION,
    PX_OPEN_VERSION,
)

from https_server import start_https_server
import onvif_scan

from add_camera import add_camera, restart_frigate, restart_go2rtc
from edit_camera import edit_camera
from remove_camera import remove_camera
from config_file import get_frigate_config, save_frigate_config, get_go2rtc_config, save_go2rtc_config

# The PyInstaller onefile may inherit a cp1252 console. Unicode log text
# (arrows, dashes) otherwise raises UnicodeEncodeError and aborts startup when
# stdout is redirected. Force UTF-8 output on both streams where supported.
for _stream in (sys.stdout, sys.stderr):
    if hasattr(_stream, "reconfigure"):
        try:
            _stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

# Detect how Frigate sees /config at startup and persist it in config.json.
# Fresh installs (config.json deleted) get the correct mode automatically.
try:
    from config_sync import detect_mode
    _config_mode = detect_mode()
    if _config_mode in ("bind", "volume"):
        print(f"[config_sync] /config mode: {_config_mode} (saved to config.json)")
except Exception as e:
    print(f"[config_sync] startup detection skipped: {e}")

HOST = "0.0.0.0"
DISCOVERY_PORT = 3666

# All config-changing endpoints reply immediately and restart containers in a
# background thread. Clients poll /api/restartStatus to follow the restart.
_restart_lock = threading.Lock()
_restart_state = {"running": False, "reason": ""}


def _restart_in_background(reason=""):
    """Start one shared restart worker; ignore duplicate requests."""
    with _restart_lock:
        if _restart_state["running"]:
            return False
        _restart_state["running"] = True
        _restart_state["reason"] = reason or "restart"

    def worker():
        try:
            print(f"[restart] background start ({_restart_state['reason']})")
            restart_frigate()
        except Exception as e:
            print(f"[restart] background ERROR: {e}")
        finally:
            with _restart_lock:
                _restart_state["running"] = False
                _restart_state["reason"] = ""

    threading.Thread(target=worker, daemon=True).start()
    return True

# ONVIF scans run in the background; clients poll /api/onvifProgress?jobId=...
_onvif_jobs = {}
_onvif_jobs_lock = threading.Lock()


def _onvif_progress_lines():
    try:
        with open(PROGRESS_FILE, "r", encoding="utf-8") as f:
            return [line.strip() for line in f if line.strip()]
    except Exception:
        return []


def _prune_onvif_jobs_locked():
    """Called with _onvif_jobs_lock held."""
    now = time.time()
    for job_id, job in list(_onvif_jobs.items()):
        if job.get("status") == "done" and now - job.get("finished", 0) > 600:
            del _onvif_jobs[job_id]

    done = [jid for jid, job in _onvif_jobs.items() if job.get("status") == "done"]
    if len(done) > 10:
        for job_id in done[:-10]:
            del _onvif_jobs[job_id]


def _finish_onvif_job(job_id, devices=None, error=""):
    with _onvif_jobs_lock:
        job = _onvif_jobs.get(job_id)
        if job is None:
            return
        job["status"] = "done"
        job["devices"] = devices or []
        job["error"] = error
        job["finished"] = time.time()


def _run_onvif_job(job_id, prefix, username, password):
    try:
        # Run in-process: under PyInstaller sys.executable is this server exe,
        # so launching a subprocess would start a second server on port 8001.
        onvif_scan.PROGRESS_FILE = PROGRESS_FILE
        devices = onvif_scan.run_scan(prefix, username, password)
        print(f"[ONVIF] Job {job_id} found {len(devices)} device(s)")
        _finish_onvif_job(job_id, devices)
    except Exception as e:
        print(f"[ONVIF] Job {job_id} error: {e}")
        _finish_onvif_job(job_id, error=str(e))


def get_onvif_scan_prefix() -> str:
    """
    Subnet prefix for onvif_scan.py, e.g. "10.36.24."

    Priority:
      1) config.json key "scan_subnet" (e.g. "10.36.24" or "10.36.24.")
      2) Derived from LAN_IP from config (auto-detected or lan_ip override)
    """
    try:
        if CONFIG_FILE.exists():
            with open(CONFIG_FILE, "r", encoding="utf-8") as f:
                cfg = json.load(f) or {}
            raw = str(cfg.get("scan_subnet") or "").strip()
            if raw:
                raw = raw.rstrip(".")
                parts = raw.split(".")
                if len(parts) >= 3:
                    return ".".join(parts[:3]) + "."
                return raw + "."
    except Exception as e:
        print(f"[ONVIF] Could not read scan_subnet from config: {e}")

    try:
        parts = str(LAN_IP).strip().split(".")
        if len(parts) == 4 and all(p.isdigit() for p in parts):
            return ".".join(parts[:3]) + "."
    except Exception:
        pass

    print(f"[ONVIF] WARN: could not derive subnet from LAN_IP={LAN_IP!r}, using 192.168.1.")
    return "192.168.1."


def broadcast_discovery():
    packet = json.dumps({
        "id": MODULE_ID,
        "systemId": SYSTEM_ID,
        "name": SYSTEM_NAME,
        "port": HTTP_PORT,
        "type": "frigate",
        "address": LAN_IP,
        "version": FRIGATE_VERSION,
    }).encode("utf-8")

    print(f"[Discovery] Broadcasting as {SYSTEM_NAME} @ {LAN_IP}:{HTTP_PORT}")
    print(f"[Discovery] Primary broadcast target: {BROADCAST_IP}")

    while True:
        try:
            sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)

            targets = set()

            if BROADCAST_IP:
                targets.add(BROADCAST_IP)

            try:
                base = LAN_IP.rsplit(".", 1)[0]
                targets.update([
                    f"{base}.255",
                    f"{base}.1",
                    f"{base}.254",
                    "255.255.255.255",
                ])
            except Exception:
                targets.add("255.255.255.255")

            for target in targets:
                try:
                    sock.sendto(packet, (target, DISCOVERY_PORT))
                except Exception:
                    continue

            sock.close()
        except Exception as e:
            print(f"[Discovery] Broadcast error: {e}")

        time.sleep(2)


class VMSHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def send_json(self, data, code=200):
        payload = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_POST(self):
        try:
            length = int(self.headers.get("Content-Length", 0))
            body = self.rfile.read(length) if length > 0 else b""
            data = json.loads(body) if body else {}

            if self.path == "/api/onvifDiscover":
                username = data.get("username", "")
                password = data.get("password", "")

                req_subnet = str(data.get("subnet") or data.get("scan_subnet") or "").strip()
                if req_subnet:
                    prefix = req_subnet.rstrip(".") + "."
                else:
                    prefix = get_onvif_scan_prefix()

                job_id = uuid.uuid4().hex
                with _onvif_jobs_lock:
                    _prune_onvif_jobs_locked()
                    _onvif_jobs[job_id] = {
                        "status": "running",
                        "devices": [],
                        "error": "",
                    }

                print(f"[ONVIF] Discovery job {job_id} queued user='{username}' subnet={prefix}")
                threading.Thread(
                    target=_run_onvif_job,
                    args=(job_id, prefix, username, password),
                    daemon=True,
                ).start()

                return self.send_json({"jobId": job_id, "status": "running"})

            if self.path == "/api/getRtsp":
                ip = data.get("ip")
                username = data.get("username", "")
                password = data.get("password", "")

                if not ip:
                    return self.send_json({"rtsp": None})

                try:
                    from requests.auth import HTTPDigestAuth
                    import requests
                    import xml.etree.ElementTree as ET

                    print(f"[RTSP] Attempting to get URL for {ip}")
                    auth = HTTPDigestAuth(username, password) if username else None
                    endpoint = f"http://{ip}/onvif/device_service"

                    tokens = ["Profile_1", "profile_1", "0", "1", "Main"]

                    for token in tokens:
                        try:
                            SOAP = f"""<?xml version="1.0"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Body>
    <GetStreamUri xmlns="http://www.onvif.org/ver10/media/wsdl">
      <StreamSetup>
        <Stream xmlns="http://www.onvif.org/ver10/schema">RTP-Unicast</Stream>
        <Transport xmlns="http://www.onvif.org/ver10/schema">
          <Protocol>RTSP</Protocol>
        </Transport>
      </StreamSetup>
      <ProfileToken>{token}</ProfileToken>
    </GetStreamUri>
  </s:Body>
</s:Envelope>"""

                            r = requests.post(endpoint, data=SOAP, timeout=2.5, auth=auth)

                            if r.status_code == 200:
                                xml = ET.fromstring(r.text)
                                uri = xml.find(".//{*}Uri")
                                if uri is not None and uri.text:
                                    rtsp = uri.text.strip()
                                    print(f"[RTSP] SUCCESS with token '{token}'")
                                    if username and password:
                                        rtsp = rtsp.replace(
                                            "rtsp://",
                                            f"rtsp://{username}:{password}@",
                                        )
                                    return self.send_json({"rtsp": rtsp})

                        except Exception:
                            continue

                    print(f"[RTSP] ONVIF failed for {ip}, using fallback")

                    if username:
                        fallback = (
                            f"rtsp://{username}:{password}@{ip}:554/"
                            f"Streaming/Channels/101"
                        )
                    else:
                        fallback = (
                            f"rtsp://{ip}:554/cam/realmonitor?channel=1&subtype=0"
                        )

                    return self.send_json({"rtsp": fallback})

                except Exception as e:
                    print("[getRtsp ERROR]", e)
                    return self.send_json({"rtsp": None})

            if self.path == "/api/addCamera":
                result = add_camera(
                    data.get("id"),
                    data.get("rtsp"),
                    bool(data.get("record", True)),
                    data.get("rtsp_sub"),
                )
                if result.get("ok"):
                    _restart_in_background("add camera")
                result["restarting"] = bool(result.get("ok"))
                return self.send_json(result)

            if self.path == "/api/editCamera":
                result = edit_camera(
                    data.get("id"),
                    data.get("rtsp"),
                    data.get("rtsp_sub"),
                    bool(data.get("record", True)),
                )
                if result.get("ok"):
                    _restart_in_background("edit camera")
                result["restarting"] = bool(result.get("ok"))
                return self.send_json(result)

            if self.path == "/api/removeCamera":
                result = remove_camera(data.get("id"))
                if result.get("ok"):
                    _restart_in_background("remove camera")
                result["restarting"] = bool(result.get("ok"))
                return self.send_json(result)

            if self.path == "/api/saveFrigateConfig":
                want_restart = bool(data.get("restart", True))
                result = save_frigate_config(data.get("content"), restart=False)
                if result.get("ok") and want_restart:
                    _restart_in_background("save Frigate config")
                result["restarting"] = bool(result.get("ok")) and want_restart
                return self.send_json(result)

            if self.path == "/api/saveGo2rtcConfig":
                want_restart = bool(data.get("restart", True))
                result = save_go2rtc_config(data.get("content"), restart=False)
                if result.get("ok") and want_restart:
                    _restart_in_background("save go2rtc config")
                result["restarting"] = bool(result.get("ok")) and want_restart
                return self.send_json(result)

            if self.path == "/api/restartFrigate":
                return self.send_json({"success": _restart_in_background("manual restart")})

            if self.path == "/api/restartGo2rtc":
                return self.send_json({"success": _restart_in_background("manual go2rtc restart")})

            return self.send_json({"status": "ok"})

        except Exception as e:
            import traceback
            print(f"[HTTP ERROR] {self.path}: {e}")
            print(traceback.format_exc())
            return self.send_json({"status": "error", "message": str(e)}, code=500)

    def do_GET(self):
        if self.path.startswith("/api/restartStatus"):
            with _restart_lock:
                state = dict(_restart_state)
            return self.send_json({
                "restarting": bool(state["running"]),
                "reason": state["reason"],
            })

        if self.path.startswith("/api/moduleInformation"):
            return self.send_json({
                "reply": {
                    "id": MODULE_ID,
                    "systemId": SYSTEM_ID,
                    "name": SYSTEM_NAME,
                    "version": PX_OPEN_VERSION,
                    "frigateVersion": FRIGATE_VERSION,
                    "status": "online",
                    "httpPort": HTTP_PORT,
                    "httpsPort": HTTPS_PORT,
                }
            })

        if self.path.startswith("/api/getFrigateConfig"):
            return self.send_json(get_frigate_config())

        if self.path.startswith("/api/getGo2rtcConfig"):
            return self.send_json(get_go2rtc_config())

        if self.path.startswith("/api/onvifProgress"):
            query = parse_qs(urlparse(self.path).query)
            job_id = query.get("jobId", [""])[0]
            with _onvif_jobs_lock:
                job = dict(_onvif_jobs.get(job_id, {}))
            return self.send_json({
                "status": job.get("status", "unknown"),
                "devices": job.get("devices", []),
                "error": job.get("error", ""),
                "progress": _onvif_progress_lines(),
            })

        return self.send_json({"status": "ok"})


if __name__ == "__main__":
    print(f"[*] Starting Frigate Integration Module on {LAN_IP}")
    print(f"[*] ONVIF scan subnet prefix: {get_onvif_scan_prefix()}")

    threading.Thread(target=broadcast_discovery, daemon=True).start()

    httpd = http.server.ThreadingHTTPServer((HOST, HTTP_PORT), VMSHandler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    print(f"[*] HTTP server running → http://{LAN_IP}:{HTTP_PORT}")

    start_https_server(HOST, HTTPS_PORT, VMSHandler)

    print("[MAIN] All services started. Press Ctrl+C to stop.")

    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        print("\nShutdown.")