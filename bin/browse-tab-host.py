#!/usr/bin/env python3
"""Native Messaging host and host-manifest installer for browse.omarchy Tab Bridge."""

from __future__ import annotations

import argparse
import json
import os
import signal
import socket
import stat
import struct
import sys
import threading
import time
from pathlib import Path
from typing import Any

HOST_NAME = "com.lalitmee.browse"
DEFAULT_EXTENSION_ID = "oaioheaiemcjmndoefminonblmnnbghn"

NATIVE_HOST_DIRS = [
    ("chrome", Path.home() / ".config/google-chrome/NativeMessagingHosts"),
    ("brave", Path.home() / ".config/BraveSoftware/Brave-Browser/NativeMessagingHosts"),
    ("vivaldi", Path.home() / ".config/vivaldi/NativeMessagingHosts"),
    ("chromium", Path.home() / ".config/chromium/NativeMessagingHosts"),
]


def get_tabs_runtime_dir() -> Path:
    uid = os.getuid()
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if runtime:
        base = Path(runtime) / "browse-omarchy-tabs"
    else:
        base = Path(f"/tmp/browse-omarchy-tabs-{uid}")
    if base.is_symlink():
        raise RuntimeError(f"Refusing symlink runtime directory: {base}")
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    st = os.lstat(base)
    if not stat.S_ISDIR(st.st_mode) or stat.S_ISLNK(st.st_mode):
        raise RuntimeError(f"Runtime path is not a directory: {base}")
    if st.st_uid != uid:
        raise RuntimeError(f"Runtime directory not owned by current user: {base}")
    if (st.st_mode & 0o077) != 0:
        os.chmod(base, 0o700)
        st = os.lstat(base)
        if (st.st_mode & 0o077) != 0:
            raise RuntimeError(f"Failed to secure runtime directory permissions: {base}")
    return base


def write_atomic_json(path: Path, payload: dict[str, Any]) -> None:
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    data = json.dumps(payload, ensure_ascii=False)
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(data)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def read_native_message(stream: Any) -> dict[str, Any] | None:
    raw_len = stream.read(4)
    if not raw_len or len(raw_len) < 4:
        return None
    msg_len = struct.unpack("=I", raw_len)[0]
    if msg_len <= 0 or msg_len > 32 * 1024 * 1024:
        return None
    raw_body = stream.read(msg_len)
    if not raw_body or len(raw_body) < msg_len:
        return None
    return json.loads(raw_body.decode("utf-8"))


def write_native_message(stream: Any, lock: threading.Lock, payload: dict[str, Any]) -> None:
    encoded = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    header = struct.pack("=I", len(encoded))
    with lock:
        stream.write(header)
        stream.write(encoded)
        stream.flush()


def install_native_hosts(extension_ids: list[str]) -> dict[str, Any]:
    ids = [eid.strip() for eid in extension_ids if eid and eid.strip()]
    if not ids:
        ids = [DEFAULT_EXTENSION_ID]
    origins = [f"chrome-extension://{eid}/" for eid in dict.fromkeys(ids)]
    host_script = str(Path(__file__).resolve())
    manifest = {
        "name": HOST_NAME,
        "description": "browse.omarchy Tab Bridge native messaging host",
        "path": host_script,
        "type": "stdio",
        "allowed_origins": origins,
    }
    installed = []
    for browser_id, host_dir in NATIVE_HOST_DIRS:
        host_dir.mkdir(parents=True, exist_ok=True)
        target = host_dir / f"{HOST_NAME}.json"
        with open(target, "w", encoding="utf-8") as fh:
            json.dump(manifest, fh, indent=2)
            fh.write("\n")
        installed.append({"browser": browser_id, "path": str(target)})

    return {
        "ok": True,
        "hostName": HOST_NAME,
        "hostScript": host_script,
        "allowedOrigins": origins,
        "installed": installed,
    }


def detect_parent_browser() -> tuple[str, str] | None:
    """Identify the spawning browser from /proc parent process cmdline/comm."""
    pid = os.getppid()
    for _ in range(4):
        if pid <= 1:
            break
        parts: list[str] = []
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as fh:
                parts.append(fh.read().replace(b"\x00", b" ").decode("utf-8", errors="replace").lower())
        except OSError:
            pass
        try:
            with open(f"/proc/{pid}/comm", "r", encoding="utf-8", errors="replace") as fh:
                parts.append(fh.read().strip().lower())
        except OSError:
            pass
        hay = " ".join(parts)
        if "vivaldi" in hay:
            return ("vivaldi", "Vivaldi")
        if "brave" in hay:
            return ("brave", "Brave")
        if "helium" in hay:
            return ("helium", "Helium")
        if "google-chrome" in hay or "/chrome" in hay:
            return ("chrome", "Google Chrome")
        if "chromium" in hay:
            return ("chromium", "Chromium")
        try:
            with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as fh:
                stat_text = fh.read()
            rparen = stat_text.rfind(")")
            if rparen >= 0:
                fields = stat_text[rparen + 2 :].split()
                if len(fields) >= 2 and fields[1].isdigit():
                    pid = int(fields[1])
                    continue
        except OSError:
            pass
        break
    return None


def run_native_host() -> int:
    runtime_dir = get_tabs_runtime_dir()
    pid = os.getpid()
    sock_path = runtime_dir / f"{pid}.sock"
    snapshot_path = runtime_dir / f"{pid}.json"
    stdout_lock = threading.Lock()
    stop_event = threading.Event()

    if sock_path.exists():
        sock_path.unlink()

    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(str(sock_path))
    os.chmod(sock_path, 0o600)
    server.listen(16)
    server.settimeout(0.5)

    def cleanup() -> None:
        stop_event.set()
        try:
            server.close()
        except OSError:
            pass
        for p in (sock_path, snapshot_path):
            try:
                if p.exists():
                    p.unlink()
            except OSError:
                pass

    def handle_signal(_signum: int, _frame: Any) -> None:
        cleanup()
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    def socket_loop() -> None:
        while not stop_event.is_set():
            try:
                conn, _ = server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            with conn:
                try:
                    raw = conn.recv(65536).decode("utf-8").strip()
                    if not raw:
                        continue
                    req = json.loads(raw)
                    if isinstance(req, dict) and req.get("cmd") in ("focus", "close", "refresh", "ping"):
                        write_native_message(sys.stdout.buffer, stdout_lock, req)
                        conn.sendall(b'{"ok":true}\n')
                    else:
                        conn.sendall(b'{"ok":false,"error":"invalid command"}\n')
                except Exception as exc:
                    try:
                        conn.sendall((json.dumps({"ok": False, "error": str(exc)}) + "\n").encode("utf-8"))
                    except OSError:
                        pass

    sock_thread = threading.Thread(target=socket_loop, daemon=True)
    sock_thread.start()

    parent_browser = detect_parent_browser()

    try:
        while not stop_event.is_set():
            msg = read_native_message(sys.stdin.buffer)
            if msg is None:
                break
            if isinstance(msg, dict) and msg.get("type") == "tabs_snapshot":
                browser_id = parent_browser[0] if parent_browser else str(msg.get("browserId") or "browser")
                browser_name = parent_browser[1] if parent_browser else str(msg.get("browserName") or "Browser")
                snapshot = {
                    "pid": pid,
                    "socketPath": str(sock_path),
                    "browserId": browser_id,
                    "browserName": browser_name,
                    "updatedAt": int(time.time() * 1000),
                    "tabs": msg.get("tabs") if isinstance(msg.get("tabs"), list) else [],
                }
                write_atomic_json(snapshot_path, snapshot)
    finally:
        cleanup()

    return 0


def main() -> int:
    if len(sys.argv) >= 2 and sys.argv[1] == "install-hosts":
        parser = argparse.ArgumentParser(prog="browse-tab-host.py install-hosts")
        parser.add_argument("--extension-id", action="append", default=[])
        args = parser.parse_args(sys.argv[2:])
        result = install_native_hosts(args.extension_id)
        print(json.dumps(result, indent=2))
        return 0

    return run_native_host()


if __name__ == "__main__":
    raise SystemExit(main())
