#!/usr/bin/env python3
"""Python 3 stdlib helper for browse.omarchy.

Provides browser opener and bookmark source discovery, SQLite & external
bookmark synchronization, atomic JSON writes, validated URL launching,
and CLI list/add operations.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import shutil
import socket
import sqlite3
import stat
import struct
import subprocess
import sys
import tempfile
import time
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

from browse_tab_runtime import require_private_entry, tabs_runtime_dir

SCHEMA_VERSION = 1
DEFAULT_PROMPT = "Enter query\u2026"

SYSTEM_OPENER = {
    "id": "system",
    "name": "System Default (Omarchy)",
    "desktopId": "",
    "exec": "omarchy-launch-browser",
    "privateFlag": "--private",
}

CANONICAL_BROWSER_BY_EXEC: dict[str, tuple[str, str]] = {
    "brave": ("brave", "--incognito"),
    "brave-browser": ("brave", "--incognito"),
    "brave-bin": ("brave", "--incognito"),
    "vivaldi": ("vivaldi", "--incognito"),
    "vivaldi-stable": ("vivaldi", "--incognito"),
    "vivaldi-snapshot": ("vivaldi", "--incognito"),
    "google-chrome": ("google-chrome", "--incognito"),
    "google-chrome-stable": ("google-chrome", "--incognito"),
    "google-chrome-beta": ("google-chrome", "--incognito"),
    "google-chrome-unstable": ("google-chrome", "--incognito"),
    "chromium": ("chromium", "--incognito"),
    "chromium-browser": ("chromium", "--incognito"),
    "firefox": ("firefox", "--private-window"),
    "firefox-bin": ("firefox", "--private-window"),
    "firefox-esr": ("firefox", "--private-window"),
    "zen": ("zen", "--private-window"),
    "zen-browser": ("zen", "--private-window"),
    "zen-bin": ("zen", "--private-window"),
    "librewolf": ("librewolf", "--private-window"),
    "waterfox": ("waterfox", "--private-window"),
    "floorp": ("floorp", "--private-window"),
    "microsoft-edge": ("microsoft-edge", "--inprivate"),
    "microsoft-edge-stable": ("microsoft-edge", "--inprivate"),
    "microsoft-edge-beta": ("microsoft-edge", "--inprivate"),
    "microsoft-edge-dev": ("microsoft-edge", "--inprivate"),
    "opera": ("opera", "--private"),
    "helium": ("helium", "--incognito"),
    "helium-browser": ("helium", "--incognito"),
    "ungoogled-chromium": ("ungoogled-chromium", "--incognito"),
}

SQLITE_SOURCE_LABELS: dict[str, str] = {
    "firefox": "Firefox",
    "zen": "Zen",
}

FIREFOX_ROOT_GUIDS = frozenset(
    {
        "root________",
        "menu________",
        "toolbar_____",
        "unfiled_____",
        "mobile______",
        "tags________",
    }
)

FIREFOX_ROOT_TITLES = frozenset(
    {
        "",
        "placesRoot",
        "menu",
        "toolbar",
        "unfiled",
        "mobile",
        "tags",
        "Bookmarks Menu",
        "Bookmarks Toolbar",
        "Other Bookmarks",
        "Mobile Bookmarks",
    }
)

FIELD_CODE_RE = re.compile(r"^%[fFuUdDnNickvm]$")
SAFE_HTTP_PREFIX_RE = re.compile(r"^https?://[^/?#]+", re.IGNORECASE)
CONTROL_OR_SPACE_RE = re.compile(r"[\x00-\x1f\x7f\s]")


def get_home_dir() -> Path:
    env_home = os.environ.get("HOME", "").strip()
    if env_home:
        return Path(env_home).expanduser()
    return Path.home()


def get_xdg_config_home() -> Path:
    xdg_cfg = os.environ.get("XDG_CONFIG_HOME", "").strip()
    if xdg_cfg:
        return Path(xdg_cfg).expanduser()
    return get_home_dir() / ".config"


def resolve_browse_config_dir(config_dir_arg: str | None) -> Path:
    if config_dir_arg and config_dir_arg.strip():
        return Path(config_dir_arg.strip()).expanduser()
    return get_xdg_config_home() / "omarchy" / "browse"


def get_xdg_data_dirs() -> list[Path]:
    xdg_data_home = os.environ.get("XDG_DATA_HOME", "").strip()
    home_dir = (
        Path(xdg_data_home).expanduser() if xdg_data_home else (get_home_dir() / ".local" / "share")
    )

    if "XDG_DATA_DIRS" in os.environ:
        raw_sys = os.environ["XDG_DATA_DIRS"]
    else:
        raw_sys = "/usr/local/share:/usr/share"

    dirs: list[Path] = [home_dir]
    for entry in raw_sys.split(":"):
        cleaned = entry.strip()
        if cleaned:
            dirs.append(Path(cleaned).expanduser())
    return dirs


def is_safe_http_url(url: Any) -> bool:
    """Return True only for non-empty http:// or https:// URLs without spaces/control chars."""
    if not isinstance(url, str):
        return False
    trimmed = url.strip()
    if not trimmed or CONTROL_OR_SPACE_RE.search(trimmed):
        return False
    if not SAFE_HTTP_PREFIX_RE.match(trimmed):
        return False
    try:
        parsed = urllib.parse.urlsplit(trimmed)
    except ValueError:
        return False
    return parsed.scheme.lower() in ("http", "https") and bool(parsed.netloc)


def has_input_placeholder(url: Any) -> bool:
    return isinstance(url, str) and ("{input}" in url or "%s" in url)


def normalize_string_list(raw: Any) -> list[str]:
    if not isinstance(raw, list):
        return []
    result: list[str] = []
    for item in raw:
        if isinstance(item, str):
            trimmed = item.strip()
            if trimmed:
                result.append(trimmed)
    return result


def valid_container(container: Any) -> bool:
    return (
        isinstance(container, str)
        and bool(container.strip())
        and len(container) <= 128
        and not re.search(r"[\x00-\x1f\x7f]", container)
    )


def validate_global_bookmark(entry: Any) -> tuple[dict[str, Any] | None, str | None]:
    """Validate and normalize a global bookmarks.json entry matching core/Schema.js."""
    if not isinstance(entry, dict):
        return None, "Bookmark entry must be an object."

    raw_title = entry.get("title")
    title = raw_title.strip() if isinstance(raw_title, str) else ""
    if not title:
        return None, "Title is required."

    raw_url = entry.get("url")
    url = raw_url.strip() if isinstance(raw_url, str) else ""
    if not url:
        return None, "URL is required."
    if not is_safe_http_url(url):
        return None, "URL must use http:// or https://."

    raw_prompt = entry.get("prompt")
    prompt_str = raw_prompt.strip() if isinstance(raw_prompt, str) else ""
    prompt = prompt_str if prompt_str else (DEFAULT_PROMPT if has_input_placeholder(url) else "")

    raw_browser = entry.get("browser")
    browser_str = raw_browser.strip() if isinstance(raw_browser, str) else ""
    browser = browser_str if browser_str else "default"

    raw_alias = entry.get("alias")
    alias = raw_alias.strip() if isinstance(raw_alias, str) else ""

    tags = normalize_string_list(entry.get("tags"))
    container = entry.get("container")
    if "container" in entry and (browser != "brave" or not valid_container(container)):
        return None, "A named container requires Brave."

    return {
        "title": title,
        "url": url,
        "prompt": prompt,
        "browser": browser,
        "alias": alias,
        "tags": tags,
        **({"container": container.strip()} if container is not None else {}),
    }, None


def make_synced_entry(
    *,
    title: str,
    url: str,
    source_id: str,
    source_label: str,
    source_kind: str,
    folder: str = "",
    prompt: str = "",
    browser: str = "default",
    alias: str = "",
    tags: list[str] | None = None,
    container: Any = None,
) -> dict[str, Any] | None:
    clean_url = url.strip() if isinstance(url, str) else ""
    if not is_safe_http_url(clean_url):
        return None
    clean_title = title.strip() if isinstance(title, str) else ""
    if not clean_title:
        clean_title = clean_url
    parameterized = has_input_placeholder(clean_url)
    clean_prompt = prompt.strip() if isinstance(prompt, str) else ""
    if not clean_prompt and parameterized:
        clean_prompt = DEFAULT_PROMPT
    clean_browser = browser.strip() if isinstance(browser, str) and browser.strip() else "default"
    if container is not None and (clean_browser != "brave" or not valid_container(container)):
        return None
    clean_alias = alias.strip() if isinstance(alias, str) else ""
    return {
        "title": clean_title,
        "url": clean_url,
        "prompt": clean_prompt,
        "browser": clean_browser,
        **({"container": container.strip()} if container is not None else {}),
        "alias": clean_alias,
        "tags": tags if tags is not None else [],
        "folder": folder.strip() if isinstance(folder, str) else "",
        "sourceId": source_id,
        "sourceLabel": source_label,
        "sourceKind": source_kind,
        "parameterized": parameterized,
    }


def _parse_desktop_entry_section(path: Path) -> dict[str, str]:
    """Read key=value pairs from [Desktop Entry], tolerating duplicate keys."""
    fields: dict[str, str] = {}
    try:
        content = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return fields

    in_main_section = False
    for raw_line in content.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            if line == "[Desktop Entry]":
                in_main_section = True
                continue
            if in_main_section:
                break
            continue
        if not in_main_section or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        if key and key not in fields:
            fields[key] = value.strip()
    return fields


def _extract_exec_binary(exec_raw: str) -> tuple[str, list[str]] | None:
    if not exec_raw:
        return None
    try:
        tokens = shlex.split(exec_raw)
    except ValueError:
        tokens = exec_raw.split()

    cleaned = [tok.replace("%%", "%") for tok in tokens if not FIELD_CODE_RE.match(tok)]
    if not cleaned:
        return None

    idx = 0
    if os.path.basename(cleaned[0]) == "env":
        idx = 1
        while idx < len(cleaned) and "=" in cleaned[idx] and not cleaned[idx].startswith("-"):
            idx += 1
    if idx >= len(cleaned):
        return None

    cmd = cleaned[idx]
    args = cleaned[idx + 1 :]
    return cmd, args


def _slugify(value: str) -> str:
    slug = re.sub(r"[^a-z0-9._-]+", "-", value.strip().lower()).strip("-")
    return slug or "browser"


def _classify_browser(exec_cmd: str, desktop_id: str) -> tuple[str, str]:
    exec_base = os.path.basename(exec_cmd).lower()
    if exec_base in CANONICAL_BROWSER_BY_EXEC:
        return CANONICAL_BROWSER_BY_EXEC[exec_base]

    stem = desktop_id[:-8] if desktop_id.endswith(".desktop") else desktop_id
    stem_lower = stem.lower()
    combined = f"{exec_base} {stem_lower}"

    if any(
        token in combined
        for token in (
            "firefox",
            "zen",
            "librewolf",
            "waterfox",
            "floorp",
            "torbrowser",
            "tor-browser",
        )
    ):
        private_flag = "--private-window"
    elif "edge" in combined:
        private_flag = "--inprivate"
    elif "opera" in combined:
        private_flag = "--private"
    elif any(
        token in combined
        for token in ("brave", "vivaldi", "chrome", "chromium", "helium", "thorium")
    ):
        private_flag = "--incognito"
    else:
        private_flag = ""

    return _slugify(stem), private_flag


def discover_openers() -> list[dict[str, str]]:
    discovered: list[dict[str, str]] = []
    seen_desktop_ids: set[str] = set()
    seen_opener_ids: set[str] = set()

    for data_dir in get_xdg_data_dirs():
        apps_dir = data_dir / "applications"
        if not apps_dir.is_dir():
            continue
        try:
            entries = sorted(apps_dir.glob("*.desktop"), key=lambda p: p.name)
        except OSError:
            continue

        for desktop_path in entries:
            desktop_id = desktop_path.name
            if desktop_id in seen_desktop_ids:
                continue
            seen_desktop_ids.add(desktop_id)

            if desktop_id == "omarchy-browser.desktop":
                continue
            if not desktop_path.is_file():
                continue

            fields = _parse_desktop_entry_section(desktop_path)
            if not fields:
                continue
            if fields.get("Type", "Application") != "Application":
                continue
            if fields.get("Hidden", "").lower() == "true":
                continue
            if fields.get("NoDisplay", "").lower() == "true":
                continue

            categories = {c.strip() for c in fields.get("Categories", "").split(";") if c.strip()}
            mimetypes = {m.strip() for m in fields.get("MimeType", "").split(";") if m.strip()}
            if "WebBrowser" not in categories and "x-scheme-handler/https" not in mimetypes:
                continue

            try_exec = fields.get("TryExec", "").strip()
            if try_exec and not shutil.which(try_exec):
                continue

            parsed_exec = _extract_exec_binary(fields.get("Exec", ""))
            if not parsed_exec:
                continue
            exec_cmd, exec_args = parsed_exec
            if desktop_id.endswith(".settings.desktop") or "--settings" in exec_args:
                continue
            if not shutil.which(exec_cmd):
                continue

            opener_id, private_flag = _classify_browser(exec_cmd, desktop_id)
            if opener_id == "system" or opener_id in seen_opener_ids:
                continue
            seen_opener_ids.add(opener_id)

            name = fields.get("Name", "").strip() or opener_id
            discovered.append(
                {
                    "id": opener_id,
                    "name": name,
                    "desktopId": desktop_id,
                    "exec": exec_cmd,
                    "privateFlag": private_flag,
                }
            )

    discovered.sort(key=lambda item: (item["name"].lower(), item["id"]))
    return [dict(SYSTEM_OPENER), *discovered]


def _find_mozilla_places(base_dirs: list[Path], fallback_pattern: Path) -> tuple[str, bool]:
    candidates: list[Path] = []
    for base in base_dirs:
        if not base.is_dir():
            continue
        for pattern in ("*.default*/places.sqlite", "*/places.sqlite"):
            matched = [p for p in base.glob(pattern) if p.is_file()]
            if matched:
                candidates.extend(matched)
                break
        if candidates:
            break

    if not candidates:
        return str(fallback_pattern), False

    best = max(candidates, key=lambda p: p.stat().st_mtime)
    return str(best), True


def _find_chromium_bookmarks(browser_dir: Path) -> tuple[Path, bool]:
    default_dir = browser_dir / "Default"
    for filename in ("Bookmarks", "AccountBookmarks"):
        candidate = default_dir / filename
        if candidate.is_file():
            return candidate, True

    if browser_dir.is_dir():
        for profile_dir in sorted(browser_dir.glob("Profile *")):
            if not profile_dir.is_dir():
                continue
            for filename in ("Bookmarks", "AccountBookmarks"):
                candidate = profile_dir / filename
                if candidate.is_file():
                    return candidate, True

    return default_dir / "Bookmarks", False


def discover_bookmark_sources() -> list[dict[str, Any]]:
    config_home = get_xdg_config_home()
    home_dir = get_home_dir()

    chromium_defs = [
        ("brave", "Brave", config_home / "BraveSoftware" / "Brave-Browser"),
        ("vivaldi", "Vivaldi", config_home / "vivaldi"),
        ("google-chrome", "Google Chrome", config_home / "google-chrome"),
        ("chromium", "Chromium", config_home / "chromium"),
    ]

    sources: list[dict[str, Any]] = []
    for source_id, label, browser_dir in chromium_defs:
        bookmark_path, found = _find_chromium_bookmarks(browser_dir)
        sources.append(
            {
                "id": source_id,
                "label": label,
                "path": str(bookmark_path),
                "found": found,
                "kind": "chromium-json",
            }
        )

    ff_path, ff_found = _find_mozilla_places(
        [home_dir / ".mozilla" / "firefox"],
        home_dir / ".mozilla" / "firefox" / "*.default*" / "places.sqlite",
    )
    sources.append(
        {
            "id": "firefox",
            "label": "Firefox",
            "path": ff_path,
            "found": ff_found,
            "kind": "sqlite",
        }
    )

    zen_path, zen_found = _find_mozilla_places(
        [home_dir / ".zen", config_home / "zen"],
        home_dir / ".zen" / "*.default*" / "places.sqlite",
    )
    sources.append(
        {
            "id": "zen",
            "label": "Zen",
            "path": zen_path,
            "found": zen_found,
            "kind": "sqlite",
        }
    )

    return sources


def read_sqlite_places(source_id: str, db_path: Path, warnings: list[str]) -> list[dict[str, Any]]:
    source_label = SQLITE_SOURCE_LABELS.get(source_id, source_id.replace("-", " ").title())
    if not db_path.is_file():
        warnings.append(f"SQLite bookmark file not found for {source_id}: {db_path}")
        return []

    entries: list[dict[str, Any]] = []
    try:
        with tempfile.TemporaryDirectory(prefix="browse-sqlite-") as tmpdir:
            tmp_dir_path = Path(tmpdir)
            tmp_db = tmp_dir_path / db_path.name
            shutil.copy2(db_path, tmp_db)
            for suffix in ("-wal", "-shm"):
                sidecar = Path(f"{db_path}{suffix}")
                if sidecar.is_file():
                    try:
                        shutil.copy2(sidecar, tmp_dir_path / f"{db_path.name}{suffix}")
                    except OSError:
                        pass

            conn = sqlite3.connect(str(tmp_db))
            try:
                cols = {
                    row[1] for row in conn.execute("PRAGMA table_info(moz_bookmarks)").fetchall()
                }
                if not {"id", "type", "fk", "parent", "title"}.issubset(cols):
                    warnings.append(f"Unexpected moz_bookmarks schema in {db_path}")
                    return []

                has_guid = "guid" in cols
                has_position = "position" in cols
                guid_expr = "guid" if has_guid else "''"
                order_expr = "b.position, b.id" if has_position else "b.id"

                folder_rows = conn.execute(
                    f"SELECT id, parent, title, {guid_expr} FROM moz_bookmarks WHERE type = 2 OR fk IS NULL"
                ).fetchall()
                folders: dict[int, tuple[int | None, str, str]] = {}
                tags_roots: set[int] = set()
                for row_id, parent_id, title, guid in folder_rows:
                    clean_title = title.strip() if isinstance(title, str) else ""
                    clean_guid = guid.strip() if isinstance(guid, str) else ""
                    folders[row_id] = (parent_id, clean_title, clean_guid)
                    if clean_guid == "tags________" or (
                        not clean_guid and clean_title == "tags" and parent_id in (0, 1, None)
                    ):
                        tags_roots.add(row_id)

                def resolve_folder_path(parent_id: int | None) -> tuple[str, bool]:
                    parts: list[str] = []
                    seen: set[int] = set()
                    curr = parent_id
                    while curr is not None and curr not in seen:
                        seen.add(curr)
                        if curr in tags_roots:
                            return "", True
                        info = folders.get(curr)
                        if info is None:
                            break
                        next_parent, f_title, f_guid = info
                        is_system_root = f_guid in FIREFOX_ROOT_GUIDS or (
                            not f_guid
                            and next_parent in (0, 1, None)
                            and f_title in FIREFOX_ROOT_TITLES
                        )
                        if not is_system_root and f_title:
                            parts.append(f_title)
                        curr = next_parent
                    parts.reverse()
                    return " / ".join(parts), False

                query = (
                    "SELECT b.parent, b.title, p.url, p.title "
                    "FROM moz_bookmarks b "
                    "JOIN moz_places p ON b.fk = p.id "
                    "WHERE b.type = 1 "
                    f"ORDER BY {order_expr}"
                )
                for parent_id, bm_title, place_url, place_title in conn.execute(query).fetchall():
                    folder_path, is_tag = resolve_folder_path(parent_id)
                    if is_tag:
                        continue
                    title = ""
                    if isinstance(bm_title, str) and bm_title.strip():
                        title = bm_title.strip()
                    elif isinstance(place_title, str) and place_title.strip():
                        title = place_title.strip()
                    elif isinstance(place_url, str):
                        title = place_url.strip()

                    entry = make_synced_entry(
                        title=title,
                        url=place_url or "",
                        folder=folder_path,
                        source_id=source_id,
                        source_label=source_label,
                        source_kind="browser",
                    )
                    if entry is not None:
                        entries.append(entry)
            finally:
                conn.close()
    except (OSError, sqlite3.DatabaseError) as exc:
        warnings.append(f"Failed to read SQLite bookmarks from {db_path}: {exc}")
        return []

    return entries


def _strip_yaml_comment(line: str) -> str:
    in_single = False
    in_double = False
    i = 0
    length = len(line)
    while i < length:
        ch = line[i]
        if ch == "\\" and in_double and i + 1 < length:
            i += 2
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == "#" and not in_single and not in_double:
            if i == 0 or line[i - 1].isspace():
                return line[:i].rstrip()
        i += 1
    return line.rstrip()


def _unquote_yaml_scalar(raw: str) -> str:
    text = raw.strip()
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        inner = text[1:-1]
        return (
            inner.replace('\\"', '"')
            .replace("\\\\", "\\")
            .replace("\\n", "\n")
            .replace("\\t", "\t")
        )
    if len(text) >= 2 and text[0] == "'" and text[-1] == "'":
        return text[1:-1].replace("''", "'")
    return text


def _split_yaml_kv(text: str) -> tuple[str, str | None] | None:
    if not text:
        return None
    if text[0] in ('"', "'"):
        quote = text[0]
        i = 1
        while i < len(text):
            if text[i] == "\\" and quote == '"' and i + 1 < len(text):
                i += 2
                continue
            if text[i] == quote:
                if quote == "'" and i + 1 < len(text) and text[i + 1] == "'":
                    i += 2
                    continue
                break
            i += 1
        if i >= len(text) or text[i] != quote:
            return None
        key = _unquote_yaml_scalar(text[: i + 1])
        rest = text[i + 1 :].lstrip()
        if not rest.startswith(":"):
            return None
        after = rest[1:].strip()
        if not after:
            return key, None
        return key, _unquote_yaml_scalar(after)

    for idx, ch in enumerate(text):
        if ch == ":" and (idx + 1 == len(text) or text[idx + 1].isspace()):
            key = text[:idx].strip()
            if not key:
                return None
            after = text[idx + 1 :].strip()
            if not after:
                return key, None
            return key, _unquote_yaml_scalar(after)
    return None


def parse_minimal_yaml(content: str) -> Any:
    """Parse indentation-based YAML mappings and simple lists using stdlib only."""
    cleaned_lines: list[tuple[int, str]] = []
    for raw_line in content.splitlines():
        if "\t" in raw_line[: len(raw_line) - len(raw_line.lstrip(" \t"))]:
            raise ValueError("Tab indentation is not supported in YAML")
        stripped_comment = _strip_yaml_comment(raw_line)
        content_part = stripped_comment.lstrip(" ")
        if not content_part or content_part in ("---", "..."):
            continue
        indent = len(stripped_comment) - len(content_part)
        cleaned_lines.append((indent, content_part))

    if not cleaned_lines:
        return {}

    root: dict[str, Any] | list[Any] = (
        [] if cleaned_lines[0][1].startswith("- ") or cleaned_lines[0][1] == "-" else {}
    )
    stack: list[tuple[int, dict[str, Any] | list[Any]]] = [(cleaned_lines[0][0], root)]

    idx = 0
    total = len(cleaned_lines)
    while idx < total:
        indent, text = cleaned_lines[idx]
        while len(stack) > 1 and indent < stack[-1][0]:
            stack.pop()

        current_indent, container = stack[-1]
        if indent > current_indent:
            raise ValueError(f"Unexpected YAML indentation at: {text}")

        if isinstance(container, list):
            if text == "-":
                next_container: dict[str, Any] | list[Any] = {}
                if idx + 1 < total and cleaned_lines[idx + 1][0] > indent:
                    next_text = cleaned_lines[idx + 1][1]
                    if next_text == "-" or next_text.startswith("- "):
                        next_container = []
                    container.append(next_container)
                    stack.append((cleaned_lines[idx + 1][0], next_container))
                else:
                    container.append("")
                idx += 1
                continue

            if text.startswith("- "):
                item_body = text[2:].strip()
                kv = _split_yaml_kv(item_body)
                if kv is not None:
                    key, val = kv
                    item_dict: dict[str, Any] = {}
                    container.append(item_dict)
                    # Nested entries under "- key: val" align at indent + 2
                    dict_indent = indent + 2
                    if val is None:
                        if idx + 1 < total and cleaned_lines[idx + 1][0] > indent:
                            next_text = cleaned_lines[idx + 1][1]
                            child: dict[str, Any] | list[Any] = (
                                [] if (next_text == "-" or next_text.startswith("- ")) else {}
                            )
                            item_dict[key] = child
                            stack.append((dict_indent, item_dict))
                            stack.append((cleaned_lines[idx + 1][0], child))
                        else:
                            item_dict[key] = {}
                    else:
                        item_dict[key] = val
                        if idx + 1 < total and cleaned_lines[idx + 1][0] > indent:
                            stack.append((cleaned_lines[idx + 1][0], item_dict))
                else:
                    container.append(_unquote_yaml_scalar(item_body))
                idx += 1
                continue

            raise ValueError(f"Expected YAML list item at: {text}")

        # Mapping container
        if text == "-" or text.startswith("- "):
            raise ValueError(f"Unexpected YAML list item inside mapping: {text}")

        kv = _split_yaml_kv(text)
        if kv is None:
            raise ValueError(f"Invalid YAML mapping line: {text}")
        key, val = kv
        if val is None:
            if idx + 1 < total and cleaned_lines[idx + 1][0] > indent:
                next_indent, next_text = cleaned_lines[idx + 1]
                child_container: dict[str, Any] | list[Any] = (
                    [] if (next_text == "-" or next_text.startswith("- ")) else {}
                )
                container[key] = child_container
                stack.append((next_indent, child_container))
            else:
                container[key] = {}
        else:
            container[key] = val
        idx += 1

    return root


def _flatten_mapping_tree(
    node: Any,
    folder_parts: list[str],
    source_id: str,
    source_label: str,
    *,
    fallback_title: str = "",
) -> list[dict[str, Any]]:
    results: list[dict[str, Any]] = []
    if isinstance(node, str):
        title = fallback_title or node.strip()
        entry = make_synced_entry(
            title=title,
            url=node,
            folder=" / ".join(folder_parts),
            source_id=source_id,
            source_label=source_label,
            source_kind="external",
        )
        if entry is not None:
            results.append(entry)
        return results

    if isinstance(node, list):
        for item in node:
            results.extend(
                _flatten_mapping_tree(
                    item,
                    folder_parts,
                    source_id,
                    source_label,
                )
            )
        return results

    if isinstance(node, dict):
        if isinstance(node.get("url"), str):
            raw_title = node.get("title")
            if not isinstance(raw_title, str) or not raw_title.strip():
                raw_title = node.get("name")
            title = (
                raw_title.strip()
                if isinstance(raw_title, str) and raw_title.strip()
                else fallback_title
            )
            raw_folder = node.get("folder")
            extra_folder = (
                raw_folder.strip() if isinstance(raw_folder, str) and raw_folder.strip() else ""
            )
            full_folder = " / ".join(
                [*folder_parts, extra_folder] if extra_folder else folder_parts
            )
            entry = make_synced_entry(
                title=title,
                url=node["url"],
                prompt=node.get("prompt") if isinstance(node.get("prompt"), str) else "",
                browser=node.get("browser") if isinstance(node.get("browser"), str) else "default",
                alias=node.get("alias") if isinstance(node.get("alias"), str) else "",
                tags=normalize_string_list(node.get("tags")),
                container=node.get("container", None)
                if node.get("container", 0) is not None
                else False,
                folder=full_folder,
                source_id=source_id,
                source_label=source_label,
                source_kind="external",
            )
            if entry is not None:
                results.append(entry)
            return results

        next_folder = [*folder_parts, fallback_title] if fallback_title else list(folder_parts)
        for key, value in node.items():
            key_str = str(key).strip()
            if key_str == "name" and isinstance(value, str) and not is_safe_http_url(value):
                continue
            results.extend(
                _flatten_mapping_tree(
                    value,
                    next_folder,
                    source_id,
                    source_label,
                    fallback_title=key_str,
                )
            )
    return results


def parse_txt_bookmarks(content: str, source_id: str, source_label: str) -> list[dict[str, Any]]:
    results: list[dict[str, Any]] = []
    for raw_line in content.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or line.startswith("//"):
            continue
        if is_safe_http_url(line):
            entry = make_synced_entry(
                title=line,
                url=line,
                source_id=source_id,
                source_label=source_label,
                source_kind="external",
            )
            if entry is not None:
                results.append(entry)
            continue

        match = re.match(r"^(.+):\s+([a-zA-Z][a-zA-Z0-9+.-]*:.*)$", line)
        if not match:
            match = re.match(r"^(.+?):\s*(https?://.*)$", line, re.IGNORECASE)
        if not match:
            continue
        title, url = match.group(1).strip(), match.group(2).strip()
        entry = make_synced_entry(
            title=title,
            url=url,
            source_id=source_id,
            source_label=source_label,
            source_kind="external",
        )
        if entry is not None:
            results.append(entry)
    return results


def parse_external_file(path: Path, source_id: str, warnings: list[str]) -> list[dict[str, Any]]:
    if not path.is_file():
        warnings.append(f"External bookmark file not found: {path}")
        return []

    source_label = path.name
    suffix = path.suffix.lower()
    try:
        content = path.read_text(encoding="utf-8")
    except OSError as exc:
        warnings.append(f"Failed to read external bookmark file {path}: {exc}")
        return []

    try:
        if suffix == ".json":
            parsed = json.loads(content)
            if isinstance(parsed, dict) and isinstance(parsed.get("bookmarks"), list):
                return _flatten_mapping_tree(parsed["bookmarks"], [], source_id, source_label)
            return _flatten_mapping_tree(parsed, [], source_id, source_label)
        if suffix == ".toml":
            parsed = tomllib.loads(content)
            return _flatten_mapping_tree(parsed, [], source_id, source_label)
        if suffix in (".yaml", ".yml"):
            parsed = parse_minimal_yaml(content)
            return _flatten_mapping_tree(parsed, [], source_id, source_label)
        if suffix == ".txt":
            return parse_txt_bookmarks(content, source_id, source_label)
    except (json.JSONDecodeError, tomllib.TOMLDecodeError, ValueError) as exc:
        warnings.append(f"Failed to parse {path}: {exc}")
        return []

    warnings.append(f"Unsupported external bookmark format for {path}")
    return []


def assign_external_source_ids(paths: list[Path]) -> list[tuple[Path, str]]:
    stems = [_slugify(p.stem) for p in paths]
    counts: dict[str, int] = {}
    for stem in stems:
        counts[stem] = counts.get(stem, 0) + 1

    assigned: list[tuple[Path, str]] = []
    used_ids: set[str] = set()
    for path, stem in zip(paths, stems, strict=False):
        candidate = f"ext-{stem}" if counts[stem] == 1 else f"ext-{_slugify(path.name)}"
        final_id = candidate
        suffix = 2
        while final_id in used_ids:
            final_id = f"{candidate}-{suffix}"
            suffix += 1
        used_ids.add(final_id)
        assigned.append((path, final_id))
    return assigned


def atomic_write_json(dest_path: Path, data: Any) -> None:
    serialized = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    dest_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path: str | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=str(dest_path.parent),
            prefix=f".{dest_path.name}.",
            suffix=".tmp",
            delete=False,
        ) as tmp_file:
            tmp_path = tmp_file.name
            tmp_file.write(serialized)
            tmp_file.flush()
            os.fsync(tmp_file.fileno())
        os.replace(tmp_path, dest_path)
        tmp_path = None
    finally:
        if tmp_path is not None and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def load_bookmarks_file(bookmarks_path: Path) -> tuple[list[dict[str, Any]], str | None]:
    if not bookmarks_path.exists():
        return [], None
    try:
        raw_text = bookmarks_path.read_text(encoding="utf-8")
        parsed = json.loads(raw_text)
    except (OSError, json.JSONDecodeError) as exc:
        return [], f"Failed to read {bookmarks_path}: {exc}"

    raw_list: Any
    if isinstance(parsed, list):
        raw_list = parsed
    elif isinstance(parsed, dict) and isinstance(parsed.get("bookmarks"), list):
        raw_list = parsed["bookmarks"]
    else:
        return (
            [],
            f"Invalid bookmarks format in {bookmarks_path}: expected object with bookmarks array.",
        )

    normalized: list[dict[str, Any]] = []
    for item in raw_list:
        entry, _err = validate_global_bookmark(item)
        if entry is not None:
            normalized.append(entry)
    return normalized, None


def resolve_default_browser_from_config(config_dir: Path) -> str:
    config_path = config_dir / "config.json"
    if not config_path.is_file():
        return "system"
    try:
        parsed = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return "system"
    if isinstance(parsed, dict):
        val = parsed.get("defaultBrowser")
        if isinstance(val, str) and val.strip():
            return val.strip()
    return "system"


def print_json(data: Any) -> None:
    sys.stdout.write(json.dumps(data, ensure_ascii=False) + "\n")


def fail_json(message: str, code: int = 1) -> int:
    sys.stderr.write(json.dumps({"ok": False, "error": message}, ensure_ascii=False) + "\n")
    return code


def cmd_discover(_args: argparse.Namespace) -> int:
    print_json(
        {
            "openers": discover_openers(),
            "bookmarkSources": discover_bookmark_sources(),
        }
    )
    return 0


def cmd_sync(args: argparse.Namespace) -> int:
    warnings: list[str] = []
    browser_bookmarks: list[dict[str, Any]] = []
    external_bookmarks: list[dict[str, Any]] = []

    for spec in args.sqlite or []:
        if ":" not in spec:
            warnings.append(f"Invalid --sqlite specification (expected id:path): {spec}")
            continue
        source_id, _, raw_path = spec.partition(":")
        clean_id = source_id.strip()
        clean_path = raw_path.strip()
        if not clean_id or not clean_path:
            warnings.append(f"Invalid --sqlite specification (expected id:path): {spec}")
            continue
        browser_bookmarks.extend(
            read_sqlite_places(clean_id, Path(clean_path).expanduser(), warnings)
        )

    ext_paths = [Path(p).expanduser() for p in (args.external or [])]
    for ext_path, source_id in assign_external_source_ids(ext_paths):
        external_bookmarks.extend(parse_external_file(ext_path, source_id, warnings))

    print_json(
        {
            "browserBookmarks": browser_bookmarks,
            "externalBookmarks": external_bookmarks,
            "warnings": warnings,
        }
    )
    return 0


def cmd_write_json(args: argparse.Namespace) -> int:
    raw_stdin = sys.stdin.read()
    if not raw_stdin.strip():
        return fail_json("Empty JSON input on stdin.")
    try:
        parsed = json.loads(raw_stdin)
    except json.JSONDecodeError as exc:
        return fail_json(f"Invalid JSON input: {exc}")

    dest_path = Path(args.path).expanduser()
    try:
        atomic_write_json(dest_path, parsed)
    except OSError as exc:
        return fail_json(f"Failed to write {dest_path}: {exc}")

    print_json({"ok": True, "path": str(dest_path)})
    return 0


def brave_container_exists(name: str) -> bool:
    """Require an existing persistent container in the explicit Default profile."""
    preferences = (
        get_xdg_config_home() / "BraveSoftware" / "Brave-Browser" / "Default" / "Preferences"
    )
    try:
        containers = json.loads(preferences.read_text(encoding="utf-8"))["brave"]["containers"]
        entries = containers["list"]
        return (
            containers.get("enabled") is True
            and isinstance(entries, list)
            and sum(
                isinstance(item, dict)
                and item.get("name") == name
                and not item.get("temporary", False)
                for item in entries
            )
            == 1
        )
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return False


def container_failure(message: str) -> int:
    # Detached QML calls cannot display stderr. Never include account data in notifications.
    if shutil.which("notify-send"):
        try:
            subprocess.run(
                ["notify-send", "Browse", message],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=2,
            )
        except (OSError, subprocess.SubprocessError):
            pass
    return fail_json(message)


def cmd_launch(args: argparse.Namespace) -> int:
    url = args.url.strip() if isinstance(args.url, str) else ""
    if not is_safe_http_url(url):
        return fail_json(
            "Refusing to launch disallowed or malformed URL; only http:// and https:// are permitted."
        )

    browser_id = (args.browser or "system").strip() or "system"
    if browser_id == "default":
        browser_id = resolve_default_browser_from_config(resolve_browse_config_dir(args.config_dir))

    container = getattr(args, "container", None)
    if container is not None and (
        browser_id != "brave"
        or args.private
        or not valid_container(container)
        or not brave_container_exists(container.strip())
    ):
        return container_failure("Named Brave container unavailable; no browser opened.")

    if browser_id == "system":
        argv = ["omarchy-launch-browser"]
        if args.private:
            argv.append("--private")
        argv.append(url)
        try:
            subprocess.Popen(
                argv,
                start_new_session=True,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError as exc:
            return fail_json(f"Failed to launch system browser: {exc}")
        print_json(
            {
                "ok": True,
                "browser": "system",
                "url": url,
                "private": bool(args.private),
                "command": argv,
            }
        )
        return 0

    openers = {item["id"]: item for item in discover_openers()}
    opener = openers.get(browser_id)
    if opener is None:
        return fail_json(f"Unknown or unavailable browser opener: {browser_id}")

    exec_cmd = opener["exec"]
    private_flag = opener.get("privateFlag", "")
    browser_argv = [exec_cmd]
    if container is not None:
        if os.path.basename(exec_cmd) not in ("brave", "brave-browser", "brave-browser-stable"):
            return container_failure("Brave executable unavailable; no browser opened.")
        browser_argv.extend(["--profile-directory=Default", "--container=" + container.strip()])
    if args.private and private_flag:
        browser_argv.append(private_flag)
    browser_argv.append(url)

    launch_argv = ["uwsm-app", "--", *browser_argv] if shutil.which("uwsm-app") else browser_argv
    try:
        subprocess.Popen(
            launch_argv,
            start_new_session=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError as exc:
        return fail_json(f"Failed to launch {browser_id}: {exc}")

    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("omarchy-hyprland-focus-app"):
        bin_base = os.path.basename(exec_cmd)
        if bin_base.endswith("-stable"):
            bin_base = bin_base[: -len("-stable")]
        focus_pattern = f"^{re.escape(bin_base)}.*$"
        try:
            subprocess.run(
                ["omarchy-hyprland-focus-app", focus_pattern],
                check=False,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=2,
            )
        except (OSError, subprocess.SubprocessError):
            pass

    print_json(
        {
            "ok": True,
            "browser": browser_id,
            "url": url,
            "private": bool(args.private),
            "command": launch_argv,
        }
    )
    return 0


def cmd_cli_list(args: argparse.Namespace) -> int:
    config_dir = resolve_browse_config_dir(args.config_dir)
    bookmarks_path = config_dir / "bookmarks.json"
    bookmarks, err = load_bookmarks_file(bookmarks_path)
    if err is not None:
        return fail_json(err)
    print_json({"version": SCHEMA_VERSION, "bookmarks": bookmarks})
    return 0


def cmd_cli_add(args: argparse.Namespace) -> int:
    raw_tags = [t.strip() for t in (args.tags or "").split(",") if t.strip()]
    candidate = {
        "title": args.title,
        "url": args.url,
        "prompt": args.prompt or "",
        "browser": args.browser or "default",
        "alias": args.alias or "",
        "tags": raw_tags,
    }
    entry, err = validate_global_bookmark(candidate)
    if err is not None or entry is None:
        return fail_json(err or "Invalid bookmark.")

    config_dir = resolve_browse_config_dir(args.config_dir)
    bookmarks_path = config_dir / "bookmarks.json"
    bookmarks, load_err = load_bookmarks_file(bookmarks_path)
    if load_err is not None:
        return fail_json(load_err)

    bookmarks.append(entry)
    try:
        atomic_write_json(bookmarks_path, {"version": SCHEMA_VERSION, "bookmarks": bookmarks})
    except OSError as exc:
        return fail_json(f"Failed to write {bookmarks_path}: {exc}")

    print_json(
        {"ok": True, "path": str(bookmarks_path), "bookmark": entry, "count": len(bookmarks)}
    )
    return 0


def _default_cache_dir() -> Path:
    xdg = os.environ.get("XDG_CACHE_HOME", "").strip()
    base = Path(xdg) if xdg else Path.home() / ".cache"
    return base / "omarchy" / "browse"


SUGGEST_TIMEOUT_SEC = 4.0
SUGGEST_MAX_BYTES = 512 * 1024
CATALOG_TIMEOUT_SEC = 8.0
CATALOG_MAX_BYTES = 24 * 1024 * 1024
CATALOG_TTL_SEC = 6 * 3600
SUGGEST_USER_AGENT = "browse.omarchy/0.1 (+https://github.com/lalitmee/browse.omarchy)"


def _http_get_json(
    url: str, timeout: float = SUGGEST_TIMEOUT_SEC, max_bytes: int = SUGGEST_MAX_BYTES
) -> Any:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": SUGGEST_USER_AGENT,
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read(max_bytes + 1)
    if len(data) > max_bytes:
        raise ValueError("Response exceeded size cap")
    return json.loads(data.decode("utf-8", errors="replace"))


def _expand_template_for_suggest(template_url: str, query: str) -> str:
    encoded = urllib.parse.quote(query, safe="")
    return re.sub(r"\{input\}|%s", lambda _m: encoded, template_url)


def _detect_suggest_provider(template_url: str) -> str:
    try:
        parsed = urllib.parse.urlsplit(template_url)
    except ValueError:
        return ""
    host = (parsed.hostname or "").lower()
    path = (parsed.path or "").lower()
    qs = urllib.parse.parse_qs(parsed.query)

    if host in ("www.google.com", "google.com") and path.startswith("/search"):
        return "google"
    if host in ("www.youtube.com", "youtube.com") and path.startswith("/results"):
        return "youtube"
    if host == "github.com" and path.startswith("/omacom/omarchy/issues"):
        return "omarchy-issues"
    if host == "github.com" and path.startswith("/search"):
        search_type = (qs.get("type") or ["repositories"])[0].lower()
        if search_type == "repositories":
            return "github-repos"
        return ""
    if host in ("www.npmjs.com", "npmjs.com") and path.startswith("/search"):
        return "npm"
    if host == "crates.io" and path.startswith("/search"):
        return "crates"
    if host == "pypi.org" and path.startswith("/search"):
        return "pypi"
    if host == "plugins.omarchy.org":
        return "omarchy-plugins"
    return ""


def _make_suggest_item(
    title: str,
    subtitle: str,
    url: str,
    badge: str,
    query: str = "",
) -> dict[str, str] | None:
    clean_title = str(title or "").strip()
    clean_url = str(url or "").strip()
    if not clean_title or not is_safe_http_url(clean_url):
        return None
    return {
        "title": clean_title[:180],
        "subtitle": str(subtitle or clean_url).strip()[:220],
        "url": clean_url,
        "badge": str(badge or "").strip()[:32],
        "query": str(query or "").strip()[:180],
    }


def _suggest_google_or_youtube(
    template_url: str, query: str, youtube: bool
) -> list[dict[str, str]]:
    ds = "&ds=yt" if youtube else ""
    api_url = f"https://suggestqueries.google.com/complete/search?client=firefox{ds}&q={urllib.parse.quote(query, safe='')}"
    payload = _http_get_json(api_url)
    suggestions = (
        payload[1]
        if isinstance(payload, list) and len(payload) > 1 and isinstance(payload[1], list)
        else []
    )
    badge = "YouTube" if youtube else "Google"
    items: list[dict[str, str]] = []
    for entry in suggestions[:8]:
        if not isinstance(entry, str) or not entry.strip():
            continue
        q_text = entry.strip()
        target_url = _expand_template_for_suggest(template_url, q_text)
        item = _make_suggest_item(q_text, target_url, target_url, badge, query=q_text)
        if item:
            items.append(item)
    return items


def _suggest_github_repos(query: str) -> list[dict[str, str]]:
    api_url = f"https://api.github.com/search/repositories?q={urllib.parse.quote(query, safe='')}&per_page=8"
    payload = _http_get_json(api_url)
    raw_items = payload.get("items", []) if isinstance(payload, dict) else []
    items: list[dict[str, str]] = []
    for repo in raw_items[:8]:
        if not isinstance(repo, dict):
            continue
        full_name = str(repo.get("full_name") or "").strip()
        html_url = str(repo.get("html_url") or "").strip()
        stars = repo.get("stargazers_count")
        desc = str(repo.get("description") or "").strip()
        star_str = f"★ {stars}" if isinstance(stars, int) else "GitHub"
        item = _make_suggest_item(full_name, desc or html_url, html_url, star_str)
        if item:
            items.append(item)
    return items


def _suggest_omarchy_issues(query: str) -> list[dict[str, str]]:
    q_expr = urllib.parse.quote(f"repo:omacom/omarchy {query}", safe="")
    api_url = f"https://api.github.com/search/issues?q={q_expr}&per_page=8"
    payload = _http_get_json(api_url)
    raw_items = payload.get("items", []) if isinstance(payload, dict) else []
    items: list[dict[str, str]] = []
    for issue in raw_items[:8]:
        if not isinstance(issue, dict):
            continue
        num = issue.get("number")
        title = str(issue.get("title") or "").strip()
        state = str(issue.get("state") or "open").strip()
        html_url = str(issue.get("html_url") or "").strip()
        display_title = f"#{num} {title}" if isinstance(num, int) else title
        item = _make_suggest_item(display_title, html_url, html_url, state)
        if item:
            items.append(item)
    return items


def _suggest_npm(query: str) -> list[dict[str, str]]:
    api_url = (
        f"https://registry.npmjs.org/-/v1/search?text={urllib.parse.quote(query, safe='')}&size=8"
    )
    payload = _http_get_json(api_url)
    objects = payload.get("objects", []) if isinstance(payload, dict) else []
    items: list[dict[str, str]] = []
    for obj in objects[:8]:
        pkg = obj.get("package") if isinstance(obj, dict) else None
        if not isinstance(pkg, dict):
            continue
        name = str(pkg.get("name") or "").strip()
        version = str(pkg.get("version") or "").strip()
        desc = str(pkg.get("description") or "").strip()
        links = pkg.get("links") if isinstance(pkg.get("links"), dict) else {}
        url = str(links.get("npm") or (f"https://www.npmjs.com/package/{name}" if name else ""))
        badge = f"v{version}" if version else "npm"
        item = _make_suggest_item(name, desc or url, url, badge)
        if item:
            items.append(item)
    return items


def _suggest_crates(query: str) -> list[dict[str, str]]:
    api_url = f"https://crates.io/api/v1/crates?q={urllib.parse.quote(query, safe='')}&per_page=8"
    payload = _http_get_json(api_url)
    crates = payload.get("crates", []) if isinstance(payload, dict) else []
    items: list[dict[str, str]] = []
    for crate in crates[:8]:
        if not isinstance(crate, dict):
            continue
        name = str(crate.get("name") or "").strip()
        version = str(crate.get("max_version") or "").strip()
        desc = str(crate.get("description") or "").strip()
        url = f"https://crates.io/crates/{urllib.parse.quote(name, safe='')}" if name else ""
        badge = f"v{version}" if version else "crate"
        item = _make_suggest_item(name, desc or url, url, badge)
        if item:
            items.append(item)
    return items


def _suggest_pypi(query: str) -> list[dict[str, str]]:
    token = query.strip()
    if not token or any(ch.isspace() for ch in token):
        return []
    api_url = f"https://pypi.org/pypi/{urllib.parse.quote(token, safe='')}/json"
    try:
        payload = _http_get_json(api_url)
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return []
        raise
    info = payload.get("info") if isinstance(payload, dict) else None
    if not isinstance(info, dict):
        return []
    name = str(info.get("name") or token).strip()
    version = str(info.get("version") or "").strip()
    summary = str(info.get("summary") or "").strip()
    url = str(
        info.get("package_url") or f"https://pypi.org/project/{urllib.parse.quote(name, safe='')}/"
    )
    badge = f"v{version}" if version else "PyPI"
    item = _make_suggest_item(name, summary or url, url, badge)
    return [item] if item else []


def _load_omarchy_plugin_catalog(cache_dir: Path) -> list[dict[str, Any]]:
    cache_path = cache_dir / "plugins-catalog.json"
    now = time.time()
    if cache_path.is_file():
        try:
            age = now - cache_path.stat().st_mtime
            if age >= 0 and age < CATALOG_TTL_SEC:
                cached = json.loads(cache_path.read_text(encoding="utf-8"))
                if isinstance(cached, dict) and isinstance(cached.get("plugins"), list):
                    return cached["plugins"]
        except Exception:
            pass

    payload = _http_get_json(
        "https://plugins.omarchy.org/catalog.json",
        timeout=CATALOG_TIMEOUT_SEC,
        max_bytes=CATALOG_MAX_BYTES,
    )
    plugins = payload.get("plugins") if isinstance(payload, dict) else None
    if not isinstance(plugins, list):
        return []

    compact = []
    for p in plugins:
        if not isinstance(p, dict):
            continue
        pid = str(p.get("id") or "").strip()
        if not pid:
            continue
        repo = p.get("repositoryUrl") or p.get("sourceUrl") or p.get("source")
        if not repo and isinstance(p.get("repository"), str):
            repo = p.get("repository")
        elif not repo and isinstance(p.get("repository"), dict):
            repo = p.get("repository", {}).get("url")
        compact.append(
            {
                "id": pid[:128],
                "name": str(p.get("name") or pid)[:128],
                "author": str(p.get("author") or "")[:128],
                "description": str(p.get("description") or "")[:300],
                "url": str(
                    repo
                    or f"https://plugins.omarchy.org/?q={urllib.parse.quote(pid, safe='')}#catalog"
                )[:512],
            }
        )

    try:
        atomic_write_json(cache_path, {"plugins": compact})
    except Exception:
        pass
    return compact


def _suggest_omarchy_plugins(query: str, cache_dir: Path) -> list[dict[str, str]]:
    plugins = _load_omarchy_plugin_catalog(cache_dir)
    tokens = [tok.lower().lstrip("@") for tok in query.split() if tok.strip()]
    if not tokens:
        return []
    scored: list[tuple[int, dict[str, Any]]] = []
    for p in plugins:
        name = str(p.get("name") or "")
        pid = str(p.get("id") or "")
        author = str(p.get("author") or "")
        desc = str(p.get("description") or "")
        hay = f"{name} {pid} {author} {desc}".lower()
        if not all(tok in hay for tok in tokens):
            continue
        score = 0
        nl = name.lower()
        il = pid.lower()
        if nl.startswith(tokens[0]) or il.startswith(tokens[0]):
            score += 3
        elif tokens[0] in nl or tokens[0] in il:
            score += 2
        else:
            score += 1
        scored.append((score, p))

    scored.sort(key=lambda pair: (-pair[0], str(pair[1].get("name") or "").lower()))
    items: list[dict[str, str]] = []
    for _score, p in scored[:8]:
        name = str(p.get("name") or p.get("id") or "")
        author = str(p.get("author") or "plugin")
        desc = str(p.get("description") or "")
        url = str(p.get("url") or "")
        item = _make_suggest_item(name, desc or url, url, author)
        if item:
            items.append(item)
    return items


def cmd_suggest(args: argparse.Namespace) -> int:
    template_url = str(args.url or "").strip()
    query = str(args.query or "").strip()
    cache_dir = Path(args.cache_dir) if args.cache_dir else _default_cache_dir()
    provider = _detect_suggest_provider(template_url)

    if not provider or len(query) < 2:
        print(json.dumps({"ok": True, "provider": provider, "items": []}))
        return 0

    try:
        if provider == "google":
            items = _suggest_google_or_youtube(template_url, query, youtube=False)
        elif provider == "youtube":
            items = _suggest_google_or_youtube(template_url, query, youtube=True)
        elif provider == "github-repos":
            items = _suggest_github_repos(query)
        elif provider == "omarchy-issues":
            items = _suggest_omarchy_issues(query)
        elif provider == "npm":
            items = _suggest_npm(query)
        elif provider == "crates":
            items = _suggest_crates(query)
        elif provider == "pypi":
            items = _suggest_pypi(query)
        elif provider == "omarchy-plugins":
            items = _suggest_omarchy_plugins(query, cache_dir)
        else:
            items = []
        print(json.dumps({"ok": True, "provider": provider, "items": items}))
    except Exception as exc:
        print(json.dumps({"ok": False, "provider": provider, "items": [], "error": str(exc)}))
    return 0


def _pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False


def _send_tab_host_cmd(pid: int, payload: dict[str, Any]) -> dict[str, Any]:
    try:
        sock_path = tabs_runtime_dir() / f"{pid}.sock"
        require_private_entry(sock_path, sock_path.lstat(), stat.S_ISSOCK)
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(2.0)
            client.connect(str(sock_path))
            credentials = client.getsockopt(
                socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("iII")
            )
            _, peer_uid, _ = struct.unpack("iII", credentials)
            if peer_uid != os.getuid():
                raise PermissionError(
                    f"Tab host socket peer is not owned by the current user: {sock_path}"
                )
            client.sendall((json.dumps(payload) + "\n").encode("utf-8"))
            resp = client.recv(4096).decode("utf-8", errors="replace").strip()
            if resp:
                return json.loads(resp)
            return {"ok": True}
    except FileNotFoundError:
        return {"ok": False, "error": f"Tab host socket not found for PID {pid}"}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _focus_hyprland_browser(browser_id: str, tab_title: str = "") -> bool:
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return False
    hyprctl = shutil.which("hyprctl")
    if not hyprctl:
        return False

    class_map = {
        "brave": ("brave-browser", "brave"),
        "vivaldi": ("vivaldi-stable", "vivaldi"),
        "chrome": ("google-chrome", "chrome"),
        "chromium": ("chromium",),
    }
    wanted = class_map.get(browser_id.lower(), (browser_id.lower(),))

    try:
        raw = subprocess.check_output([hyprctl, "clients", "-j"], text=True, timeout=2.0)
        clients = json.loads(raw)
    except Exception:
        return False

    if not isinstance(clients, list):
        return False

    candidates = [
        c
        for c in clients
        if isinstance(c, dict)
        and any(w in str(c.get("class") or "").lower() for w in wanted)
        and str(c.get("address") or "") != ""
    ]
    if not candidates:
        return False

    title_needle = tab_title.strip().lower()
    chosen = None
    if title_needle:
        for c in candidates:
            if title_needle in str(c.get("title") or "").lower():
                chosen = c
                break
    if chosen is None:
        candidates.sort(key=lambda c: int(c.get("focusHistoryID", 9999)))
        chosen = candidates[0]

    addr = str(chosen.get("address") or "")
    if not addr:
        return False
    try:
        subprocess.run(
            [hyprctl, "dispatch", "focuswindow", f"address:{addr}"],
            check=False,
            timeout=2.0,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return True
    except Exception:
        return False


def cmd_list_tabs(args: argparse.Namespace) -> int:
    try:
        runtime_dir = tabs_runtime_dir(override=args.runtime_dir)
    except FileNotFoundError:
        runtime_dir = None
    except OSError as exc:
        print(json.dumps({"ok": False, "error": str(exc), "connectedBrowsers": [], "tabs": []}))
        return 1
    tabs: list[dict[str, Any]] = []
    browsers: dict[str, dict[str, Any]] = {}

    if runtime_dir is not None:
        for snap_path in sorted(runtime_dir.glob("*.json")):
            if snap_path.name.startswith("."):
                continue
            try:
                require_private_entry(snap_path, snap_path.lstat(), stat.S_ISREG)
                pid_str = snap_path.stem
                pid = int(pid_str) if pid_str.isdigit() else 0
                if pid > 0 and not _pid_alive(pid):
                    snap_path.unlink(missing_ok=True)
                    stale_socket = runtime_dir / f"{pid}.sock"
                    require_private_entry(stale_socket, stale_socket.lstat(), stat.S_ISSOCK)
                    stale_socket.unlink(missing_ok=True)
                    continue
                fd = os.open(snap_path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
                with os.fdopen(fd, "r", encoding="utf-8") as fh:
                    require_private_entry(snap_path, os.fstat(fh.fileno()), stat.S_ISREG)
                    data = json.load(fh)
                if not isinstance(data, dict):
                    continue
                bid = str(data.get("browserId") or "browser")
                bname = str(data.get("browserName") or bid.title())
                host_pid = int(data.get("pid") or pid or 0)
                raw_tabs = data.get("tabs") if isinstance(data.get("tabs"), list) else []
                browsers[f"{bid}:{host_pid}"] = {
                    "browserId": bid,
                    "browserName": bname,
                    "pid": host_pid,
                    "tabCount": len(raw_tabs),
                }
                for t in raw_tabs:
                    if not isinstance(t, dict):
                        continue
                    url = str(t.get("url") or "")
                    title = str(t.get("title") or url or "Untitled Tab")
                    tabs.append(
                        {
                            "kind": "tab",
                            "pid": host_pid,
                            "tabId": int(t.get("tabId") or 0),
                            "windowId": int(t.get("windowId") or 0),
                            "index": int(t.get("index") or 0),
                            "browserId": bid,
                            "browserName": bname,
                            "title": title,
                            "url": url,
                            "active": bool(t.get("active")),
                            "pinned": bool(t.get("pinned")),
                            "incognito": bool(t.get("incognito")),
                            "audible": bool(t.get("audible")),
                            "windowFocused": bool(t.get("windowFocused")),
                            "favIconUrl": str(t.get("favIconUrl") or ""),
                            "lastAccessed": float(t.get("lastAccessed") or 0),
                        }
                    )
            except Exception:
                continue

    tabs.sort(
        key=lambda t: (
            0 if t.get("windowFocused") else 1,
            0 if t.get("active") else 1,
            -float(t.get("lastAccessed") or 0),
            str(t.get("browserName") or "").lower(),
            int(t.get("windowId") or 0),
            int(t.get("index") or 0),
        )
    )

    print(
        json.dumps(
            {
                "ok": True,
                "connectedBrowsers": list(browsers.values()),
                "tabs": tabs,
            }
        )
    )
    return 0


def cmd_focus_tab(args: argparse.Namespace) -> int:
    res = _send_tab_host_cmd(
        args.pid,
        {
            "cmd": "focus",
            "windowId": args.window_id,
            "tabId": args.tab_id,
        },
    )
    hypr_focused = False
    if res.get("ok") and args.browser:
        hypr_focused = _focus_hyprland_browser(args.browser, args.title or "")
    res["hyprlandFocused"] = hypr_focused
    print(json.dumps(res))
    return 0 if res.get("ok") else 1


def cmd_close_tab(args: argparse.Namespace) -> int:
    res = _send_tab_host_cmd(
        args.pid,
        {
            "cmd": "close",
            "tabId": args.tab_id,
        },
    )
    print(json.dumps(res))
    return 0 if res.get("ok") else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="browse.omarchy Python stdlib helper")
    subparsers = parser.add_subparsers(dest="subcommand", required=True)

    p_discover = subparsers.add_parser(
        "discover", help="Discover browser openers and bookmark sources"
    )
    p_discover.set_defaults(func=cmd_discover)

    p_sync = subparsers.add_parser("sync", help="Sync SQLite browser and external bookmark files")
    p_sync.add_argument("--sqlite", action="append", default=[], metavar="ID:PATH")
    p_sync.add_argument("--external", action="append", default=[], metavar="PATH")
    p_sync.set_defaults(func=cmd_sync)

    p_write = subparsers.add_parser("write-json", help="Validate stdin JSON and write atomically")
    p_write.add_argument("--path", required=True, help="Destination JSON file path")
    p_write.set_defaults(func=cmd_write_json)

    p_launch = subparsers.add_parser("launch", help="Validate http(s) URL and launch browser")
    p_launch.add_argument("--browser", default="system", help="Opener ID or 'system'")
    p_launch.add_argument("--private", action="store_true", help="Open in incognito/private window")
    p_launch.add_argument("--container", default=None, help="Existing named Brave container")
    p_launch.add_argument("--url", required=True, help="Target http:// or https:// URL")
    p_launch.add_argument("--config-dir", default=None, help="Optional config directory override")
    p_launch.set_defaults(func=cmd_launch)

    p_list = subparsers.add_parser("cli-list", help="List global bookmarks as JSON")
    p_list.add_argument("--config-dir", default=None, help="Optional config directory override")
    p_list.set_defaults(func=cmd_cli_list)

    p_add = subparsers.add_parser("cli-add", help="Add a global bookmark atomically")
    p_add.add_argument("--title", required=True)
    p_add.add_argument("--url", required=True)
    p_add.add_argument("--prompt", default="")
    p_add.add_argument("--browser", default="default")
    p_add.add_argument("--alias", default="")
    p_add.add_argument("--tags", default="")
    p_add.add_argument("--config-dir", default=None, help="Optional config directory override")
    p_add.set_defaults(func=cmd_cli_add)

    p_suggest = subparsers.add_parser(
        "suggest", help="Fetch live suggestions for supported {input} templates"
    )
    p_suggest.add_argument("--url", required=True, help="Template URL")
    p_suggest.add_argument("--query", required=True, help="User input query")
    p_suggest.add_argument("--cache-dir", default=None, help="Optional cache directory override")
    p_suggest.set_defaults(func=cmd_suggest)

    p_list_tabs = subparsers.add_parser(
        "list-tabs", help="List open browser tabs from native messaging hosts"
    )
    p_list_tabs.add_argument(
        "--runtime-dir", default=None, help="Optional runtime directory override"
    )
    p_list_tabs.set_defaults(func=cmd_list_tabs)

    p_focus_tab = subparsers.add_parser(
        "focus-tab", help="Activate a browser tab and focus its window"
    )
    p_focus_tab.add_argument("--pid", type=int, required=True)
    p_focus_tab.add_argument("--window-id", type=int, required=True)
    p_focus_tab.add_argument("--tab-id", type=int, required=True)
    p_focus_tab.add_argument("--browser", default="")
    p_focus_tab.add_argument("--title", default="")
    p_focus_tab.set_defaults(func=cmd_focus_tab)

    p_close_tab = subparsers.add_parser(
        "close-tab", help="Close a browser tab via native messaging host"
    )
    p_close_tab.add_argument("--pid", type=int, required=True)
    p_close_tab.add_argument("--tab-id", type=int, required=True)
    p_close_tab.set_defaults(func=cmd_close_tab)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
