"""
config.py — single config.json for Windows and Linux.

On first run, writes config.json next to this module with OS-appropriate
defaults. Docker mount detection overrides paths when containers are found.
Env vars always win for a given key when set.

Frigate version is fetched live from GET /api/version when possible.
"""
import os
import ssl
import base64
import sys
import socket
import struct
import json
import platform
import psutil
from pathlib import Path
import subprocess
import urllib.request
import urllib.error
import uuid

# ---------------------------------------------------------
# APP DIRECTORY (source or frozen binary)
# ---------------------------------------------------------

def get_app_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys.executable).resolve().parent
    return Path(__file__).resolve().parent


APP_DIR = get_app_dir()
CONFIG_FILE = APP_DIR / "config.json"
IS_WINDOWS = platform.system() == "Windows"


# ---------------------------------------------------------
# NETWORK DETECTION
# ---------------------------------------------------------

def get_local_ip() -> str:
    env_ip = os.getenv("HOST_IP") or os.getenv("FRIGATE_SERVER_IP")
    if env_ip:
        return env_ip

    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if not ip.startswith("169.254"):
            return ip
    except Exception:
        pass

    try:
        skip = ("Virtual", "VMware", "Hyper-V", "Loopback", "Docker", "vEthernet", "VPN", "veth", "br-")
        for iface, addrs in psutil.net_if_addrs().items():
            if any(x in iface for x in skip):
                continue
            for addr in addrs:
                if addr.family == socket.AF_INET and not addr.address.startswith("169.254"):
                    return addr.address
    except Exception:
        pass

    return "127.0.0.1"


def get_ip_and_mask():
    skip = ("Virtual", "VMware", "Hyper-V", "Loopback", "Docker", "vEthernet", "VPN", "veth", "br-")
    for iface, addrs in psutil.net_if_addrs().items():
        if any(x in iface for x in skip):
            continue
        for addr in addrs:
            if addr.family == socket.AF_INET:
                return addr.address, addr.netmask or "255.255.255.0"
    return "127.0.0.1", "255.255.255.0"


def compute_broadcast(ip: str, mask: str):
    try:
        ip_packed = struct.unpack("!I", socket.inet_aton(ip))[0]
        mask_packed = struct.unpack("!I", socket.inet_aton(mask))[0]
        if mask_packed in (0xFFFFFFFF, 0xFFFFFFFE):
            return None
        broadcast_packed = ip_packed | (~mask_packed & 0xFFFFFFFF)
        return socket.inet_ntoa(struct.pack("!I", broadcast_packed))
    except Exception:
        return None


# ---------------------------------------------------------
# PX OPEN VERSION (shared with the desktop client)
# ---------------------------------------------------------

def _read_px_open_version() -> str:
    here = Path(__file__).resolve()
    candidates = []
    for parent in (here.parent, *here.parents):
        candidates.append(parent / "version.txt")
        candidates.append(parent / "client" / "version.txt")

    for path in candidates:
        try:
            text = path.read_text(encoding="utf-8").strip()
            if text:
                return text.splitlines()[0].strip()
        except Exception:
            pass

    # Deployed copies (e.g. C:\frigate) may not have version.txt beside them.
    return os.environ.get("PX_OPEN_VERSION", "1.0.9")


PX_OPEN_VERSION = _read_px_open_version()


# ---------------------------------------------------------
# FRIGATE VERSION (live from API)
# ---------------------------------------------------------

def fetch_frigate_version(api_base: str = None, timeout: float = 2.0) -> str | None:
    """
    Query Frigate's GET /api/version endpoint.
    Returns e.g. "0.18.3-a19e23a" or None on failure.
    """
    explicit = (api_base or os.environ.get("FRIGATE_API_BASE") or "").strip().rstrip("/")
    bases = [explicit] if explicit else [
        "http://127.0.0.1:5000",
        "https://127.0.0.1:8971",
    ]
    user = os.environ.get("FRIGATE_API_USER", "")
    password = os.environ.get("FRIGATE_API_PASSWORD", "")

    for base in bases:
        if not base:
            continue
        url = f"{base}/api/version"
        try:
            req = urllib.request.Request(url, method="GET")
            if user:
                token = base64.b64encode(f"{user}:{password}".encode()).decode("ascii")
                req.add_header("Authorization", f"Basic {token}")
            ctx = None
            if base.startswith("https"):
                ctx = ssl._create_unverified_context()
            with urllib.request.urlopen(req, timeout=timeout, context=ctx) as resp:
                if resp.status != 200:
                    continue
                text = resp.read().decode("utf-8", errors="replace").strip()
                if text and len(text) < 64 and not text.startswith("{"):
                    return text
                try:
                    data = json.loads(text)
                    if isinstance(data, str):
                        return data.strip()
                    if isinstance(data, dict):
                        for key in ("version", "frigate_version", "ver"):
                            if key in data and data[key]:
                                return str(data[key]).strip()
                except Exception:
                    pass
                return text or None
        except Exception as e:
            print(f"[CONFIG] Could not fetch Frigate version from {url}: {e}")
    return None


# ---------------------------------------------------------
# DOCKER HELPERS
# ---------------------------------------------------------

def detect_paths_from_docker(container_name):
    try:
        result = subprocess.run(
            ["docker", "inspect", container_name],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if result.returncode != 0 or not result.stdout.strip():
            return None, None, None
        data = json.loads(result.stdout)[0]
        mounts = data.get("Mounts", [])

        media_path = None
        cache_path = None
        config_path = None

        for m in mounts:
            dest = m.get("Destination", "")
            src = m.get("Source", "")
            if not src:
                continue
            if dest in ("/media/frigate", "/media"):
                media_path = Path(src)
            if dest in ("/tmp/cache", "/cache"):
                cache_path = Path(src)
            if dest == "/config":
                config_path = Path(src) / "config.yml"

        return media_path, cache_path, config_path
    except Exception as e:
        print("[CONFIG] docker inspect failed:", e)
        return None, None, None


def detect_go2rtc_config_from_docker(container_name):
    """
    Resolve host path to go2rtc.yaml from the go2rtc container mounts.
    Handles file mounts (.../go2rtc.yaml) and directory mounts (.../config).
    """
    if not container_name:
        return None
    try:
        result = subprocess.run(
            ["docker", "inspect", container_name],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if result.returncode != 0 or not result.stdout.strip():
            print(f"[CONFIG] go2rtc inspect failed for '{container_name}' (container missing?)")
            return None
        data = json.loads(result.stdout)[0]
        mounts = data.get("Mounts", []) or []

        file_hits = []
        dir_hits = []

        for m in mounts:
            src = (m.get("Source") or "").strip()
            dest = (m.get("Destination") or "").strip()
            if not src:
                continue
            src_path = Path(src)
            dest_l = dest.lower()

            if src_path.name == "go2rtc.yaml" or dest_l.endswith("go2rtc.yaml"):
                file_hits.append(src_path)
                continue

            if dest_l in ("/config", "/etc/go2rtc", "/etc/config") or dest_l.rstrip("/").endswith("/config"):
                dir_hits.append(src_path / "go2rtc.yaml")
                continue

            if src_path.is_dir():
                candidate = src_path / "go2rtc.yaml"
                if candidate.exists():
                    dir_hits.append(candidate)

        if file_hits:
            chosen = file_hits[0]
            print(f"[CONFIG] go2rtc yaml from file mount: {chosen}")
            return chosen
        if dir_hits:
            chosen = dir_hits[0]
            print(f"[CONFIG] go2rtc yaml from dir mount: {chosen}")
            return chosen

        print(f"[CONFIG] go2rtc container '{container_name}' has no usable go2rtc.yaml mount")
        for m in mounts:
            print(f"[CONFIG]   mount: {m.get('Source')} -> {m.get('Destination')}")
        return None
    except Exception as e:
        print("[CONFIG] go2rtc docker inspect error:", e)
        return None


def auto_detect_container(name_hint: str):
    try:
        result = subprocess.run(
            ["docker", "ps", "-a", "--format", "{{.Names}}|{{.Image}}"],
            capture_output=True,
            text=True,
            timeout=15,
        )
        entries = result.stdout.strip().splitlines()
        hint = name_hint.lower()

        for entry in entries:
            if not entry.strip():
                continue
            parts = entry.split("|", 1)
            if len(parts) != 2:
                continue
            name = parts[0].strip()
            image = parts[1].strip().lower()
            if hint in name.lower() or hint in image:
                return name
    except Exception:
        pass
    return None


def detect_install_type():
    if os.path.exists("/data/options.json"):
        return "hassio"

    try:
        result = subprocess.run(
            ["docker", "ps", "-a", "--format", "{{.Names}}|{{.Image}}"],
            capture_output=True,
            text=True,
            timeout=15,
        )
        for line in result.stdout.splitlines():
            if "frigate" in line.lower() or "go2rtc" in line.lower():
                return "docker"
    except Exception:
        pass

    try:
        result = subprocess.run(
            ["systemctl", "status", "frigate"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        if "Loaded:" in result.stdout:
            return "baremetal"
    except Exception:
        pass

    return "unknown"


def platform_path_defaults() -> dict:
    """OS-specific fallback paths when Docker does not reveal mounts."""
    if IS_WINDOWS:
        return {
            "frigate_media_path": r"C:\frigate\media",
            "frigate_cache_path": r"C:\frigate\cache",
            "frigate_config_path": r"C:\frigate\config\config.yml",
            "go2rtc_config_path": r"C:\frigate\go2rtc.yaml",
            "progress_file": str(APP_DIR / "onvif_progress.log"),
        }

    home_frigate = home_dir_variants("frigate")

    candidates_config = [
        Path("/etc/frigate/config.yml"),
        Path("/config/config.yml"),
        Path("/opt/frigate/config/config.yml"),
    ] + [d / "config" / "config.yml" for d in home_frigate]
    candidates_go2rtc = [
        Path("/etc/go2rtc/go2rtc.yaml"),
        Path("/opt/frigate/go2rtc.yaml"),
    ] + [d / "go2rtc.yaml" for d in home_frigate] + [Path("/config/go2rtc.yaml")]
    candidates_media = [
        Path("/media/frigate"),
        Path("/opt/frigate/media"),
    ] + [d / "media" for d in home_frigate]
    candidates_cache = [
        Path("/tmp/cache"),
        Path("/opt/frigate/cache"),
    ] + [d / "cache" for d in home_frigate]

    def first_existing(paths, fallback: Path) -> str:
        for p in paths:
            # Docker creates a directory at the bind-mount source when it is
            # missing; a directory is never a usable config file.
            if p.exists() and not p.is_dir():
                return str(p)
        return str(fallback)

    return {
        "frigate_media_path": first_existing(candidates_media, Path("/media/frigate")),
        "frigate_cache_path": first_existing(candidates_cache, Path("/tmp/cache")),
        "frigate_config_path": first_existing(candidates_config, Path("/etc/frigate/config.yml")),
        "go2rtc_config_path": first_existing(candidates_go2rtc, Path("/etc/go2rtc/go2rtc.yaml")),
        "progress_file": str(APP_DIR / "onvif_progress.log"),
    }


def path_looks_foreign(path_str: str) -> bool:
    if not path_str:
        return False
    s = str(path_str)
    if IS_WINDOWS:
        return s.startswith("/") and not s.startswith("//")
    return len(s) >= 2 and s[1] == ":" and s[0].isalpha()


def path_unusable(key: str, value) -> bool:
    """True when a configured path is empty or the wrong type on disk."""
    s = str(value or "").strip()
    if not s:
        return True
    p = Path(s)
    if key in ("frigate_config_path", "go2rtc_config_path", "progress_file"):
        return p.exists() and p.is_dir()
    return p.exists() and p.is_file()


# ---------------------------------------------------------
# BUILD DEFAULTS
# ---------------------------------------------------------

def home_dir_variants(name: str) -> list:
    """Find directories in the home folder whose name matches, ignoring case."""
    home = Path.home()
    found = []
    try:
        for child in home.iterdir():
            if child.is_dir() and child.name.lower() == name.lower():
                found.append(child)
    except Exception:
        pass
    found.append(home / name)
    return found


def build_defaults() -> dict:
    lan_ip = get_local_ip()
    if lan_ip == "127.0.0.1":
        lan_ip, subnet_mask = get_ip_and_mask()
    else:
        subnet_mask = "255.255.255.0"

    broadcast = compute_broadcast(lan_ip, subnet_mask)

    frigate_container = os.getenv("FRIGATE_CONTAINER_NAME", "frigate")
    go2rtc_container = os.getenv("GO2RTC_CONTAINER_NAME", "go2rtc")

    detected_frigate = auto_detect_container("frigate")
    if detected_frigate:
        frigate_container = detected_frigate

    detected_go2rtc = auto_detect_container("go2rtc")
    if detected_go2rtc:
        go2rtc_container = detected_go2rtc

    media, cache, config = detect_paths_from_docker(frigate_container)
    os_paths = platform_path_defaults()

    media_path = str(media) if media else os_paths["frigate_media_path"]
    cache_path = str(cache) if cache else os_paths["frigate_cache_path"]
    config_path = str(config) if config else os_paths["frigate_config_path"]

    # go2rtc: container mounts first, then Frigate sibling, then defaults
    go2rtc_path = os_paths["go2rtc_config_path"]
    from_go2rtc = detect_go2rtc_config_from_docker(go2rtc_container)
    if from_go2rtc:
        go2rtc_path = str(from_go2rtc)
    elif config:
        sibling = Path(config).parent / "go2rtc.yaml"
        if sibling.exists() and not sibling.is_dir():
            go2rtc_path = str(sibling)
            print(f"[CONFIG] go2rtc yaml sibling of Frigate config: {go2rtc_path}")
        else:
            print(f"[CONFIG] go2rtc path fallback default: {go2rtc_path}")
    else:
        print(f"[CONFIG] go2rtc path fallback default: {go2rtc_path}")

    if Path(go2rtc_path).is_dir():
        print(f"[CONFIG] WARNING: go2rtc path is a directory, not a file: {go2rtc_path}")
        print("[CONFIG] Using default go2rtc.yaml path; fix the bind mount or config.json")
        go2rtc_path = os_paths["go2rtc_config_path"]

    return {
        "http_port": int(os.getenv("HTTP_PORT", 8001)),
        "https_port": int(os.getenv("HTTPS_PORT", 8002)),
        # Unique per install. Generated once and saved in config.json; an
        # existing config.json keeps its IDs.
        "system_id": "{" + str(uuid.uuid4()).upper() + "}",
        "module_id": "{" + str(uuid.uuid4()).upper() + "}",
        "system_name": "Frigate System",
        "progress_file": os_paths["progress_file"],

        "lan_ip": "",
        "subnet_mask": "",
        "broadcast_ip": "",

        "auto_detect_frigate_container": True,
        "auto_detect_go2rtc_container": True,
        "frigate_container_name": frigate_container,
        "go2rtc_container_name": go2rtc_container,

        "frigate_service_name": os.getenv("FRIGATE_SERVICE_NAME", "frigate"),
        # Prefer the live Frigate version when creating a fresh config so the
        # file records the full version (e.g. 0.18.3-a19e23a), not just a major.
        "frigate_version": (os.getenv("FRIGATE_VERSION")
                            or fetch_frigate_version()
                            or "0.18.3"),
        "frigate_api_enabled": True,

        "frigate_media_path": media_path,
        "frigate_cache_path": cache_path,
        "frigate_config_path": config_path,
        # How the container sees /config: "bind" (Windows folder) or
        # "volume" (named Docker volume). "auto" detects via docker inspect.
        "frigate_config_mode": "auto",
        "go2rtc_config_path": go2rtc_path,
    }


# ---------------------------------------------------------
# LOAD / CREATE USER CONFIG
# ---------------------------------------------------------

def set_user_config_value(key: str, value) -> bool:
    """Persist a single setting into config.json without touching other keys."""
    try:
        data = {}
        if CONFIG_FILE.exists():
            loaded = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                data = loaded
        data[key] = value
        CONFIG_FILE.write_text(json.dumps(data, indent=4), encoding="utf-8")
        return True
    except Exception as e:
        print(f"[CONFIG] Could not save {key} to config.json: {e}")
        return False


def load_user_config() -> dict:
    defaults = build_defaults()

    if not CONFIG_FILE.exists():
        try:
            with open(CONFIG_FILE, "w", encoding="utf-8") as f:
                json.dump(defaults, f, indent=4)
            print(f"[CONFIG] Created default config -> {CONFIG_FILE}")
            print(f"[CONFIG] Platform: {platform.system()}")
        except Exception as e:
            print(f"[CONFIG] Could not write default config: {e}")
        return defaults

    try:
        with open(CONFIG_FILE, "r", encoding="utf-8") as f:
            user = json.load(f)
        if not isinstance(user, dict):
            print("[CONFIG] config.json is not an object — using defaults")
            return defaults

        merged = {**defaults, **user}

        path_keys = (
            "frigate_media_path",
            "frigate_cache_path",
            "frigate_config_path",
            "go2rtc_config_path",
            "progress_file",
        )
        fixed = False
        for key in path_keys:
            val = str(merged.get(key, ""))
            if path_looks_foreign(val) or path_unusable(key, val):
                print(f"[CONFIG] {key} invalid for {platform.system()} ({val}) — using auto-detected path")
                merged[key] = defaults[key]
                fixed = True

        # Normalise an abbreviated version such as "18" or "0.18" to the full
        # version so config.json records what Frigate actually reports.
        version_value = str(merged.get("frigate_version") or "")
        if version_value.count(".") < 2:
            merged["frigate_version"] = (fetch_frigate_version()
                                         or os.getenv("FRIGATE_VERSION")
                                         or "0.18.3")
            print(f"[CONFIG] Upgraded frigate_version to {merged['frigate_version']}")
            fixed = True

        if not merged.get("frigate_config_mode"):
            merged["frigate_config_mode"] = "auto"
            print("[CONFIG] Added frigate_config_mode = auto to config.json")
            fixed = True

        if fixed:
            try:
                with open(CONFIG_FILE, "w", encoding="utf-8") as f:
                    json.dump(merged, f, indent=4)
                print(f"[CONFIG] Updated config.json")
            except Exception as e:
                print(f"[CONFIG] Could not rewrite config.json: {e}")

        return merged
    except Exception as e:
        print(f"[CONFIG] Failed to read {CONFIG_FILE}: {e}")
        print("[CONFIG] Falling back to defaults")
        return defaults


# ---------------------------------------------------------
# FINAL VALUES
# ---------------------------------------------------------

_cfg = load_user_config()

LAN_IP = get_local_ip()
if LAN_IP == "127.0.0.1":
    LAN_IP, SUBNET_MASK = get_ip_and_mask()
else:
    SUBNET_MASK = "255.255.255.0"

if _cfg.get("lan_ip"):
    LAN_IP = str(_cfg["lan_ip"]).strip()
if _cfg.get("subnet_mask"):
    SUBNET_MASK = str(_cfg["subnet_mask"]).strip()

BROADCAST_IP = compute_broadcast(LAN_IP, SUBNET_MASK)
if _cfg.get("broadcast_ip"):
    val = str(_cfg["broadcast_ip"]).strip()
    BROADCAST_IP = val if val else BROADCAST_IP

HTTP_PORT = int(_cfg["http_port"])
HTTPS_PORT = int(_cfg["https_port"])

SYSTEM_ID = _cfg["system_id"]
MODULE_ID = _cfg["module_id"]
SYSTEM_NAME = _cfg["system_name"]

PROGRESS_FILE = Path(_cfg["progress_file"])

FRIGATE_CONTAINER_NAME = _cfg["frigate_container_name"]
GO2RTC_CONTAINER_NAME = _cfg["go2rtc_container_name"]
FRIGATE_SERVICE_NAME = _cfg["frigate_service_name"]

FRIGATE_INSTALL_TYPE = detect_install_type()
FRIGATE_API_ENABLED = bool(_cfg["frigate_api_enabled"])

FRIGATE_MEDIA_PATH = Path(_cfg["frigate_media_path"])
FRIGATE_CACHE_PATH = Path(_cfg["frigate_cache_path"])
FRIGATE_CONFIG_PATH = Path(_cfg["frigate_config_path"])
GO2RTC_CONFIG_PATH = Path(_cfg["go2rtc_config_path"])

if os.getenv("FRIGATE_CONFIG_PATH"):
    FRIGATE_CONFIG_PATH = Path(os.getenv("FRIGATE_CONFIG_PATH"))
if os.getenv("GO2RTC_CONFIG_PATH"):
    GO2RTC_CONFIG_PATH = Path(os.getenv("GO2RTC_CONFIG_PATH"))
if os.getenv("FRIGATE_MEDIA_PATH"):
    FRIGATE_MEDIA_PATH = Path(os.getenv("FRIGATE_MEDIA_PATH"))
if os.getenv("FRIGATE_CACHE_PATH"):
    FRIGATE_CACHE_PATH = Path(os.getenv("FRIGATE_CACHE_PATH"))

# Live Frigate version (preferred) → config/env fallback → "0.18.3"
_live_version = fetch_frigate_version()
if _live_version:
    FRIGATE_VERSION = _live_version
    print(f"[CONFIG] Frigate version (live): {FRIGATE_VERSION}")
else:
    FRIGATE_VERSION = str(_cfg.get("frigate_version") or os.getenv("FRIGATE_VERSION") or "0.18.3")
    print(f"[CONFIG] Frigate version (fallback): {FRIGATE_VERSION}")

print(f"[CONFIG] Config file : {CONFIG_FILE}")
print(f"[CONFIG] Platform    : {platform.system()}")
print(f"[CONFIG] LAN IP      : {LAN_IP} | Mask: {SUBNET_MASK} | Broadcast: {BROADCAST_IP}")
print(f"[CONFIG] HTTP/HTTPS  : {HTTP_PORT} / {HTTPS_PORT}")
print(f"[CONFIG] Frigate ctr : {FRIGATE_CONTAINER_NAME}")
print(f"[CONFIG] go2rtc ctr  : {GO2RTC_CONTAINER_NAME}")
print(f"[CONFIG] Install type: {FRIGATE_INSTALL_TYPE}")
print(f"[CONFIG] Media path  : {FRIGATE_MEDIA_PATH}")
print(f"[CONFIG] Cache path  : {FRIGATE_CACHE_PATH}")
print(f"[CONFIG] Config path : {FRIGATE_CONFIG_PATH}")
print(f"[CONFIG] go2rtc path : {GO2RTC_CONFIG_PATH}")