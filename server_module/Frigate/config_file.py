"""
config_file.py — read / write Frigate and go2rtc config files for the PX editor.

Uses paths from config.py. Always creates a timestamped backup before overwrite.
Restart runs in a background thread so the HTTP response returns quickly and
the client can show the RestartPopup while Frigate comes back up.
"""
from __future__ import annotations

import os
import time
import shutil
import threading
from pathlib import Path

from config import (
    FRIGATE_CONFIG_PATH,
    GO2RTC_CONFIG_PATH,
    FRIGATE_CONTAINER_NAME,
    GO2RTC_CONTAINER_NAME,
)
from config_sync import live_config_text, sync_config

try:
    import yaml
except Exception:
    yaml = None


def _read_text(path: Path) -> tuple[bool, str, str]:
    try:
        if not path.exists():
            return False, "", f"File not found: {path}"
        text = path.read_text(encoding="utf-8")
        return True, text, ""
    except Exception as e:
        return False, "", str(e)


def _backup(path: Path, stamp: str | None = None) -> str | None:
    if not path.exists():
        return None
    backup = path.with_name(f"{path.name}.bak_{stamp or int(time.time() * 1000)}")
    shutil.copy2(path, backup)
    print(f"[config_file] backup → {backup}")
    return str(backup)


def _backup_configs() -> tuple[str | None, str | None]:
    """Back up both configs with one shared stamp before changing either."""
    stamp = str(int(time.time() * 1000))
    print(f"[config_file] Backing up configs before changes (stamp={stamp})")
    backups = (
        _backup(Path(FRIGATE_CONFIG_PATH), stamp),
        _backup(Path(GO2RTC_CONFIG_PATH), stamp),
    )

    # Also keep a copy of the Frigate config in the Frigate config folder
    # (C:\frigate\config), alongside the config.yml path from config.json.
    try:
        src = Path(FRIGATE_CONFIG_PATH)
        if src.exists():
            if os.name == "nt":
                dest_dir = Path(GO2RTC_CONFIG_PATH).parent / "config"
            else:
                dest_dir = Path(FRIGATE_CONFIG_PATH).parent
            dest_dir.mkdir(parents=True, exist_ok=True)
            dest = dest_dir / f"config.yml.bak_{stamp}"
            shutil.copy2(src, dest)
            print(f"[config_file] backup → {dest}")
    except Exception as e:
        print(f"[config_file] ERROR copying config.yml into config folder: {e}")

    return backups


def _mirror_config_file(src: Path) -> None:
    r"""Keep C:\frigate\config\config.yml in sync with the live config."""
    try:
        if not src.exists():
            return
        if os.name == "nt":
            dest_dir = Path(GO2RTC_CONFIG_PATH).parent / "config"
        else:
            dest_dir = Path(FRIGATE_CONFIG_PATH).parent
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest = dest_dir / "config.yml"
        shutil.copy2(src, dest)
        print(f"[config_file] copied {src} → {dest}")
    except Exception as e:
        print(f"[config_file] could not mirror config.yml: {e}")


def _validate_yaml(content: str) -> tuple[bool, str]:
    if yaml is None:
        return True, ""
    try:
        data = yaml.safe_load(content)
        if content.strip() and data is None:
            return False, "YAML parsed to empty/null"
        return True, ""
    except Exception as e:
        return False, f"Invalid YAML: {e}"


def _write_text(path: Path, content: str) -> tuple[bool, str]:
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return True, ""
    except Exception as e:
        return False, str(e)


def _restart_named(name: str) -> bool:
    if not name or not str(name).strip():
        return True
    import subprocess
    try:
        r = subprocess.run(
            ["docker", "restart", str(name).strip()],
            capture_output=True,
            text=True,
            timeout=180,
        )
        if r.returncode == 0:
            print(f"[config_file] restarted {name}")
            return True
        print(f"[config_file] restart failed {name}: {r.stderr or r.stdout}")
        r2 = subprocess.run(
            ["docker", "start", str(name).strip()],
            capture_output=True,
            text=True,
            timeout=120,
        )
        return r2.returncode == 0
    except Exception as e:
        print(f"[config_file] restart error {name}: {e}")
        return False


def _restart_async(names: list) -> None:
    """Restart containers after the HTTP response has been sent."""
    def worker():
        time.sleep(0.5)
        for name in names:
            if not name:
                continue
            print(f"[config_file] background restart: {name}")
            _restart_named(name)

    threading.Thread(target=worker, daemon=True).start()


def get_frigate_config() -> dict:
    path = Path(FRIGATE_CONFIG_PATH)
    ok, content, err = _read_text(path)
    # In volume mode the container's copy is authoritative.
    live = live_config_text()
    if live is not None:
        ok, content, err = True, live, ""
    return {
        "ok": ok,
        "event": "getFrigateConfig",
        "path": str(path),
        "content": content if ok else "",
        "message": "ok" if ok else err,
    }


def get_go2rtc_config() -> dict:
    path = Path(GO2RTC_CONFIG_PATH)
    ok, content, err = _read_text(path)
    if not ok and "not found" in err.lower():
        return {
            "ok": True,
            "event": "getGo2rtcConfig",
            "path": str(path),
            "content": "streams: {}\n",
            "message": "file missing — returning empty template",
        }
    return {
        "ok": ok,
        "event": "getGo2rtcConfig",
        "path": str(path),
        "content": content if ok else "",
        "message": "ok" if ok else err,
    }


def save_frigate_config(content, restart: bool = True) -> dict:
    if content is None:
        return {
            "ok": False,
            "event": "saveFrigateConfig",
            "message": "Missing content",
        }
    text = content if isinstance(content, str) else str(content)
    path = Path(FRIGATE_CONFIG_PATH)

    valid, verr = _validate_yaml(text)
    if not valid:
        return {
            "ok": False,
            "event": "saveFrigateConfig",
            "path": str(path),
            "message": verr,
        }

    try:
        backups = _backup_configs()
        backup = backups[0]
    except Exception as e:
        return {
            "ok": False,
            "event": "saveFrigateConfig",
            "path": str(path),
            "message": f"Backup failed: {e}",
        }

    wok, werr = _write_text(path, text)
    if not wok:
        return {
            "ok": False,
            "event": "saveFrigateConfig",
            "path": str(path),
            "message": f"Write failed: {werr}",
        }

    synced, serr = sync_config()
    if not synced:
        return {
            "ok": False,
            "event": "saveFrigateConfig",
            "path": str(path),
            "message": f"Saved locally but could not sync to container: {serr}",
        }

    _mirror_config_file(path)

    if restart:
        names = []
        go = str(GO2RTC_CONTAINER_NAME or "").strip()
        fr = str(FRIGATE_CONTAINER_NAME or "").strip()
        if go:
            names.append(go)
        if fr:
            names.append(fr)
        _restart_async(names)

    msg = f"Saved {path}"
    if backup:
        msg += f" (backup {backup})"
    if restart:
        msg += " — restart started in background"

    return {
        "ok": True,
        "event": "saveFrigateConfig",
        "path": str(path),
        "backup": backup,
        "restarted": bool(restart),
        "message": msg,
    }


def save_go2rtc_config(content, restart: bool = True) -> dict:
    if content is None:
        return {
            "ok": False,
            "event": "saveGo2rtcConfig",
            "message": "Missing content",
        }
    text = content if isinstance(content, str) else str(content)
    path = Path(GO2RTC_CONFIG_PATH)

    valid, verr = _validate_yaml(text)
    if not valid:
        return {
            "ok": False,
            "event": "saveGo2rtcConfig",
            "path": str(path),
            "message": verr,
        }

    try:
        backups = _backup_configs()
        backup = backups[1]
    except Exception as e:
        return {
            "ok": False,
            "event": "saveGo2rtcConfig",
            "path": str(path),
            "message": f"Backup failed: {e}",
        }

    wok, werr = _write_text(path, text)
    if not wok:
        return {
            "ok": False,
            "event": "saveGo2rtcConfig",
            "path": str(path),
            "message": f"Write failed: {werr}",
        }

    if restart:
        name = str(GO2RTC_CONTAINER_NAME or "").strip()
        if name:
            _restart_async([name])
        else:
            fr = str(FRIGATE_CONTAINER_NAME or "").strip()
            if fr:
                _restart_async([fr])

    msg = f"Saved {path}"
    if backup:
        msg += f" (backup {backup})"
    if restart:
        msg += " — restart started in background"

    return {
        "ok": True,
        "event": "saveGo2rtcConfig",
        "path": str(path),
        "backup": backup,
        "restarted": bool(restart),
        "message": msg,
    }