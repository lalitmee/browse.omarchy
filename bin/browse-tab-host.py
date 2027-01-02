#!/usr/bin/env python3
"""Native Messaging host and host-manifest installer for browse.omarchy Tab Bridge."""

from __future__ import annotations

import argparse
import json
import os
import re
import secrets
import signal
import socket
import stat
import struct
import sys
import tempfile
import threading
import time
from contextlib import ExitStack
from pathlib import Path
from typing import Any

from browse_tab_runtime import tabs_runtime_dir

HOST_NAME = "com.lalitmee.browse"
DEFAULT_EXTENSION_ID = "mjamhggmckmeiglcdplfgpaaecggbjdf"

NATIVE_HOST_DIRS = [
    ("chrome", Path.home() / ".config/google-chrome/NativeMessagingHosts"),
    ("brave", Path.home() / ".config/BraveSoftware/Brave-Browser/NativeMessagingHosts"),
    ("vivaldi", Path.home() / ".config/vivaldi/NativeMessagingHosts"),
    ("chromium", Path.home() / ".config/chromium/NativeMessagingHosts"),
]


def write_atomic_json(path: Path, payload: dict[str, Any]) -> None:
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    tmp = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            os.fchmod(fh.fileno(), 0o600)
            json.dump(payload, fh, ensure_ascii=False)
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)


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


def require_trusted_host_parent(fd: int, path: Path) -> None:
    """Validate the opened directory itself, not a raceable pathname."""
    info = os.fstat(fd)
    # Root-owned sticky shared parents (such as /tmp) protect child entries
    # owned by root or this user from replacement by another local user.
    root_owned_sticky = info.st_uid == 0 and info.st_mode & stat.S_ISVTX
    if (
        not stat.S_ISDIR(info.st_mode)
        or info.st_uid not in (0, os.geteuid())
        or (info.st_mode & 0o022 and not root_owned_sticky)
    ):
        raise PermissionError(f"unsafe native host parent directory: {path}")


def open_host_directory(path: Path) -> int:
    """Walk and validate every directory; never follow symlinks in the destination."""
    if not path.is_absolute() or ".." in path.parts:
        raise ValueError("native host directory must be an absolute path without parent traversal")
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    current = Path(path.anchor)
    fd = os.open(current, flags)
    try:
        require_trusted_host_parent(fd, current)
        for part in path.parts[1:]:
            try:
                child = os.open(part, flags, dir_fd=fd)
            except FileNotFoundError:
                try:
                    os.mkdir(part, 0o700, dir_fd=fd)
                except FileExistsError:
                    pass
                child = os.open(part, flags, dir_fd=fd)
            os.close(fd)
            fd = child
            current /= part
            require_trusted_host_parent(fd, current)
        info = os.fstat(fd)
        if info.st_uid != os.geteuid() or info.st_mode & 0o022:
            raise ValueError("native host directory must be user-owned and not writable by others")
        return fd
    except BaseException:
        os.close(fd)
        raise


def check_existing_host(fd: int, name: str, manifest: dict[str, Any]) -> bool:
    """An identical regular manifest is already installed; any collision is refused."""
    try:
        existing = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
    except FileNotFoundError:
        return False
    with os.fdopen(existing, "rb") as fh:
        info = os.fstat(fh.fileno())
        if (
            not stat.S_ISREG(info.st_mode)
            or info.st_uid != os.geteuid()
            or info.st_mode & 0o022
            or info.st_nlink != 1
            or info.st_size > 65536
        ):
            raise ValueError(
                "existing native host manifest is not a safe user-owned regular file; left unchanged"
            )
        try:
            current = json.loads(fh.read(65537))
        except (ValueError, UnicodeError) as exc:
            raise ValueError("existing native host manifest is invalid; left unchanged") from exc
        if current != manifest:
            raise ValueError("existing native host manifest differs; left unchanged")
    return True


def create_host_manifest(fd: int, name: str, manifest: dict[str, Any]) -> None:
    """Publish a complete new manifest atomically, without replacing any file."""
    temporary = f".{name}.{secrets.token_hex(16)}"
    handle = os.open(
        temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd
    )
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as fh:
            os.fchmod(fh.fileno(), 0o600)
            json.dump(manifest, fh, indent=2)
            fh.write("\n")
        # link() fails if the destination appeared since our preflight. Unlike
        # replace(), it cannot clobber an unrelated manifest or a symlink.
        os.link(temporary, name, src_dir_fd=fd, dst_dir_fd=fd, follow_symlinks=False)
    finally:
        os.unlink(temporary, dir_fd=fd)


def install_native_hosts(browser_ids: list[str], extension_ids: list[str]) -> dict[str, Any]:
    destinations = dict(NATIVE_HOST_DIRS)
    selected = list(dict.fromkeys(browser_ids))
    if not selected or any(browser not in destinations for browser in selected):
        raise ValueError("select at least one supported browser")
    ids = list(dict.fromkeys(extension_ids or [DEFAULT_EXTENSION_ID]))
    if any(not re.fullmatch(r"[a-p]{32}", eid) for eid in ids):
        raise ValueError("extension IDs must contain exactly 32 characters from a to p")
    origins = [f"chrome-extension://{eid}/" for eid in ids]
    host_script = str(Path(__file__).resolve())
    manifest = {
        "name": HOST_NAME,
        "description": "browse.omarchy Tab Bridge native messaging host",
        "path": host_script,
        "type": "stdio",
        "allowed_origins": origins,
    }
    name = f"{HOST_NAME}.json"
    installed = []
    with ExitStack() as directories:
        pending = []
        # Preflight every selected destination before publishing any manifest.
        # Directory descriptors keep writes pinned even if a path is renamed.
        for browser_id in selected:
            host_dir = destinations[browser_id]
            try:
                fd = open_host_directory(host_dir)
                directories.callback(os.close, fd)
                exists = check_existing_host(fd, name, manifest)
            except (OSError, ValueError) as exc:
                raise ValueError(f"{browser_id}: {exc}") from exc
            pending.append((browser_id, host_dir, fd, exists))

        for browser_id, host_dir, fd, exists in pending:
            try:
                if not exists:
                    create_host_manifest(fd, name, manifest)
            except OSError as exc:
                raise ValueError(f"{browser_id}: native host not created: {exc}") from exc
            installed.append({"browser": browser_id, "path": str(host_dir / name)})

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
                parts.append(
                    fh.read().replace(b"\x00", b" ").decode("utf-8", errors="replace").lower()
                )
        except OSError:
            pass
        try:
            with open(f"/proc/{pid}/comm", encoding="utf-8", errors="replace") as fh:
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
            with open(f"/proc/{pid}/stat", encoding="utf-8", errors="replace") as fh:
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
    runtime_dir = tabs_runtime_dir(create=True)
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
            except TimeoutError:
                continue
            except OSError:
                break
            with conn:
                try:
                    raw = conn.recv(65536).decode("utf-8").strip()
                    if not raw:
                        continue
                    req = json.loads(raw)
                    if isinstance(req, dict) and req.get("cmd") in (
                        "focus",
                        "close",
                        "refresh",
                        "ping",
                    ):
                        write_native_message(sys.stdout.buffer, stdout_lock, req)
                        conn.sendall(b'{"ok":true}\n')
                    else:
                        conn.sendall(b'{"ok":false,"error":"invalid command"}\n')
                except Exception as exc:
                    try:
                        conn.sendall(
                            (json.dumps({"ok": False, "error": str(exc)}) + "\n").encode("utf-8")
                        )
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
                browser_id = (
                    parent_browser[0] if parent_browser else str(msg.get("browserId") or "browser")
                )
                browser_name = (
                    parent_browser[1]
                    if parent_browser
                    else str(msg.get("browserName") or "Browser")
                )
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
        parser.add_argument(
            "--browser", action="append", required=True, choices=dict(NATIVE_HOST_DIRS)
        )
        parser.add_argument("--extension-id", action="append", default=[])
        args = parser.parse_args(sys.argv[2:])
        try:
            result = install_native_hosts(args.browser, args.extension_id)
        except (OSError, ValueError) as exc:
            print(f"Tab Bridge setup refused: {exc}", file=sys.stderr)
            return 1
        print(json.dumps(result, indent=2))
        return 0

    try:
        return run_native_host()
    except OSError as exc:
        print(f"Tab bridge: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
