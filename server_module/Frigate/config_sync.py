"""
config_sync.py — keep the Windows config.yml copy and the running Frigate
container in sync, whichever way /config is mounted.

The detected mode ("bind" or "volume") is stored in config.json under
"frigate_config_mode" so the module always knows which steps to take:

  bind   -> the Windows file IS the container file; nothing to do
  volume -> copy the Windows file into the named volume with `docker cp`

Set the key manually to "bind" or "volume" in config.json to skip detection.
"""
from __future__ import annotations

import json
import subprocess

from config import FRIGATE_CONFIG_PATH, FRIGATE_CONTAINER_NAME

try:
    from config import _cfg
except Exception:
    _cfg = {}

try:
    from config import set_user_config_value
except Exception:
    # Older deployed config.py files may not have this helper yet.
    def set_user_config_value(key, value):
        import json
        from pathlib import Path
        try:
            config_file = Path(__file__).with_name("config.json")
            data = json.loads(config_file.read_text(encoding="utf-8")) \
                if config_file.exists() else {}
            if not isinstance(data, dict):
                data = {}
            data[key] = value
            config_file.write_text(json.dumps(data, indent=4), encoding="utf-8")
            return True
        except Exception as e:
            print(f"[config_sync] Could not save {key}: {e}")
            return False


def current_mode() -> str:
    return str(_cfg.get("frigate_config_mode") or "auto").strip().lower()


def set_mode(mode: str) -> None:
    mode = str(mode).strip().lower()
    _cfg["frigate_config_mode"] = mode
    set_user_config_value("frigate_config_mode", mode)


def detect_mode(force: bool = False) -> str:
    """Return 'bind' or 'volume', detecting from docker inspect when needed."""
    mode = current_mode()
    if mode in ("bind", "volume") and not force:
        return mode

    try:
        result = subprocess.run(
            ["docker", "inspect", str(FRIGATE_CONTAINER_NAME),
             "--format", "{{json .Mounts}}"],
            capture_output=True,
            text=True,
            timeout=20,
        )
        if result.returncode == 0:
            mounts = json.loads((result.stdout or "[]").strip() or "[]")
            for mount in mounts:
                if mount.get("Destination") == "/config":
                    detected = ("volume"
                                if str(mount.get("Type", "")).lower() == "volume"
                                else "bind")
                    set_mode(detected)
                    print(f"[config_sync] Detected /config mode: {detected}")
                    return detected
    except Exception as e:
        print(f"[config_sync] Could not detect /config mode: {e}")
    return "auto"


def sync_config() -> tuple[bool, str]:
    """Push the Windows config.yml into the container when using a volume."""
    mode = detect_mode()
    if mode != "volume":
        return True, f"no sync needed (mode={mode})"

    try:
        result = subprocess.run(
            ["docker", "cp", str(FRIGATE_CONFIG_PATH),
             f"{str(FRIGATE_CONTAINER_NAME).strip()}:/config/config.yml"],
            capture_output=True,
            text=True,
            timeout=60,
        )
        if result.returncode == 0:
            print("[config_sync] Synced config.yml into Frigate container")
            return True, ""
        return False, (result.stderr or result.stdout or "docker cp failed").strip()
    except Exception as e:
        return False, str(e)


def live_config_text() -> str | None:
    """Read the config actually used by the container (volume mode only)."""
    if detect_mode() != "volume":
        return None
    try:
        result = subprocess.run(
            ["docker", "exec", str(FRIGATE_CONTAINER_NAME).strip(),
             "cat", "/config/config.yml"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        if result.returncode == 0 and result.stdout:
            return result.stdout
    except Exception as e:
        print(f"[config_sync] Could not read live config: {e}")
    return None
