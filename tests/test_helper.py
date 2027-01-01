import json
import os
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

REPO_ROOT = Path(__file__).resolve().parent.parent
HELPER_PATH = REPO_ROOT / "bin" / "browse-helper.py"
sys.path.insert(0, str(HELPER_PATH.parent))
import browse_tab_runtime  # noqa: E402


def make_executable(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    mode = path.stat().st_mode
    path.chmod(mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def wait_for_substrings(path: Path, substrings: tuple[str, ...], timeout_s: float = 2.0) -> str:
    deadline = time.monotonic() + timeout_s
    last_text = ""
    while time.monotonic() < deadline:
        if path.exists():
            last_text = path.read_text(encoding="utf-8")
            if all(sub in last_text for sub in substrings):
                return last_text
        time.sleep(0.02)
    return path.read_text(encoding="utf-8") if path.exists() else last_text


class BrowseHelperTests(unittest.TestCase):
    def run_helper(
        self,
        args: list[str],
        *,
        stdin_text: str | None = None,
        env_overrides: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        if not HELPER_PATH.exists():
            raise FileNotFoundError(f"Missing helper script: {HELPER_PATH}")
        env = os.environ.copy()
        if env_overrides:
            env.update(env_overrides)
        return subprocess.run(
            [sys.executable, str(HELPER_PATH), *args],
            input=stdin_text,
            text=True,
            capture_output=True,
            env=env,
            timeout=10,
        )

    def test_discover_openers_excludes_omarchy_router_and_prepends_system(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bin_dir = root / "bin"
            xdg_data_home = root / "xdg_data_home"
            xdg_data_sys = root / "xdg_data_sys"
            apps_home = xdg_data_home / "applications"
            apps_sys = xdg_data_sys / "applications"
            apps_home.mkdir(parents=True)
            apps_sys.mkdir(parents=True)

            # Create real executables for brave and firefox, NOT for ghost
            make_executable(bin_dir / "brave", "#!/bin/sh\nexit 0\n")
            make_executable(bin_dir / "firefox", "#!/bin/sh\nexit 0\n")

            # omarchy-browser.desktop without NoDisplay=true to verify explicit exclusion
            (apps_home / "omarchy-browser.desktop").write_text(
                "[Desktop Entry]\n"
                "Type=Application\n"
                "Name=Browser\n"
                "Exec=omarchy-launch-browser %U\n"
                "MimeType=x-scheme-handler/http;x-scheme-handler/https;\n",
                encoding="utf-8",
            )
            make_executable(bin_dir / "omarchy-launch-browser", "#!/bin/sh\nexit 0\n")

            (apps_sys / "brave-browser.desktop").write_text(
                "[Desktop Entry]\n"
                "Version=1.0\n"
                "Type=Application\n"
                "Name=Brave\n"
                "Exec=brave %U\n"
                "Categories=Network;WebBrowser;\n"
                "MimeType=text/html;x-scheme-handler/https;\n",
                encoding="utf-8",
            )

            (apps_sys / "firefox.desktop").write_text(
                "[Desktop Entry]\n"
                "Type=Application\n"
                "Name=Firefox\n"
                "Exec=firefox %u\n"
                "Categories=Network;WebBrowser;\n",
                encoding="utf-8",
            )

            (apps_sys / "ghost.desktop").write_text(
                "[Desktop Entry]\n"
                "Type=Application\n"
                "Name=Ghost Browser\n"
                "Exec=ghost-browser-missing %U\n"
                "Categories=Network;WebBrowser;\n",
                encoding="utf-8",
            )

            # Duplicate hidden Chrome portal entry should also be skipped
            (apps_sys / "com.brave.Hidden.desktop").write_text(
                "[Desktop Entry]\n"
                "Type=Application\n"
                "Name=Hidden Brave\n"
                "Exec=brave %U\n"
                "Categories=Network;WebBrowser;\n"
                "NoDisplay=true\n",
                encoding="utf-8",
            )

            proc = self.run_helper(
                ["discover"],
                env_overrides={
                    "HOME": str(root / "home"),
                    "XDG_CONFIG_HOME": str(root / "config"),
                    "XDG_DATA_HOME": str(xdg_data_home),
                    "XDG_DATA_DIRS": str(xdg_data_sys),
                    "PATH": str(bin_dir),
                },
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)

            openers = payload["openers"]
            self.assertGreaterEqual(len(openers), 3)
            self.assertEqual(openers[0]["id"], "system")
            self.assertEqual(openers[0]["exec"], "omarchy-launch-browser")
            self.assertEqual(openers[0]["privateFlag"], "--private")

            ids = [o["id"] for o in openers]
            self.assertNotIn("omarchy-browser", ids)
            self.assertNotIn("ghost", ids)
            self.assertNotIn("com.brave.hidden", ids)
            self.assertEqual(
                [o["desktopId"] for o in openers if o["id"] != "system"],
                ["brave-browser.desktop", "firefox.desktop"],
            )

            by_id = {o["id"]: o for o in openers}
            self.assertEqual(by_id["brave"]["privateFlag"], "--incognito")
            self.assertEqual(by_id["brave"]["desktopId"], "brave-browser.desktop")
            self.assertEqual(by_id["firefox"]["privateFlag"], "--private-window")
            self.assertEqual(by_id["firefox"]["desktopId"], "firefox.desktop")

    def test_discover_bookmark_sources_flags_existing_vs_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            home = root / "home"
            config_home = root / "config"
            brave_bookmarks = (
                config_home / "BraveSoftware" / "Brave-Browser" / "Default" / "Bookmarks"
            )
            brave_bookmarks.parent.mkdir(parents=True)
            brave_bookmarks.write_text('{"roots": {}}', encoding="utf-8")

            chrome_account_bookmarks = (
                config_home / "google-chrome" / "Default" / "AccountBookmarks"
            )
            chrome_account_bookmarks.parent.mkdir(parents=True)
            chrome_account_bookmarks.write_text('{"roots": {}}', encoding="utf-8")

            ff_places = home / ".mozilla" / "firefox" / "abcd1234.default-release" / "places.sqlite"
            ff_places.parent.mkdir(parents=True)
            ff_places.write_bytes(b"")

            proc = self.run_helper(
                ["discover"],
                env_overrides={
                    "HOME": str(home),
                    "XDG_CONFIG_HOME": str(config_home),
                    "XDG_DATA_HOME": str(root / "empty_data"),
                    "XDG_DATA_DIRS": "",
                },
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)

            sources = {s["id"]: s for s in payload["bookmarkSources"]}
            self.assertTrue(sources["brave"]["found"])
            self.assertEqual(sources["brave"]["kind"], "chromium-json")
            self.assertEqual(sources["brave"]["path"], str(brave_bookmarks))

            self.assertFalse(sources["vivaldi"]["found"])
            self.assertEqual(sources["vivaldi"]["kind"], "chromium-json")

            self.assertTrue(sources["google-chrome"]["found"])
            self.assertEqual(sources["google-chrome"]["path"], str(chrome_account_bookmarks))
            self.assertFalse(sources["chromium"]["found"])

            self.assertTrue(sources["firefox"]["found"])
            self.assertEqual(sources["firefox"]["kind"], "sqlite")
            self.assertEqual(sources["firefox"]["path"], str(ff_places))

            self.assertFalse(sources["zen"]["found"])
            self.assertEqual(sources["zen"]["kind"], "sqlite")

    def test_sqlite_sync_reads_locked_places_copy(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "places.sqlite"
            conn = sqlite3.connect(str(db_path), timeout=0.1)
            conn.execute("CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT, title TEXT)")
            conn.execute(
                "CREATE TABLE moz_bookmarks ("
                "id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, "
                "position INTEGER, title TEXT, guid TEXT)"
            )
            conn.executemany(
                "INSERT INTO moz_places (id, url, title) VALUES (?, ?, ?)",
                [
                    (1, "https://wiki.hyprland.org/", "Hyprland Wiki"),
                    (2, "https://github.com/search?q={input}&type=code", "GitHub Code"),
                    (3, "javascript:alert(1)", "Evil Bookmarklet"),
                    (4, "place:sort=8&maxResults=10", "Most Visited"),
                ],
            )
            conn.executemany(
                "INSERT INTO moz_bookmarks (id, type, fk, parent, position, title, guid) VALUES (?, ?, ?, ?, ?, ?, ?)",
                [
                    (1, 2, None, 0, 0, "", "root________"),
                    (2, 2, None, 1, 0, "menu", "menu________"),
                    (3, 2, None, 2, 0, "Dev", "dev_________"),
                    (4, 2, None, 3, 0, "Wayland", "wayland_____"),
                    (5, 1, 1, 4, 0, "Hyprland Docs", "bm1_________"),
                    (6, 1, 2, 2, 1, None, "bm2_________"),
                    (7, 1, 3, 2, 2, "XSS", "bm3_________"),
                    (8, 1, 4, 2, 3, "Recent", "bm4_________"),
                    # Tag pseudo-bookmark should be ignored
                    (9, 2, None, 1, 1, "tags", "tags________"),
                    (10, 2, None, 9, 0, "linux", "tag1________"),
                    (11, 1, 1, 10, 0, None, "tagbm_______"),
                ],
            )
            conn.commit()

            # Acquire exclusive write lock to simulate running Firefox/Zen
            conn.isolation_level = None
            conn.execute("BEGIN EXCLUSIVE")
            try:
                proc = self.run_helper(["sync", "--sqlite", f"firefox:{db_path}"])
            finally:
                conn.execute("ROLLBACK")
                conn.close()

            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)
            self.assertEqual(payload["warnings"], [])
            bms = payload["browserBookmarks"]
            self.assertEqual(len(bms), 2)

            by_url = {b["url"]: b for b in bms}
            hypr = by_url["https://wiki.hyprland.org/"]
            self.assertEqual(hypr["title"], "Hyprland Docs")
            self.assertEqual(hypr["folder"], "Dev / Wayland")
            self.assertEqual(hypr["sourceId"], "firefox")
            self.assertEqual(hypr["sourceLabel"], "Firefox")
            self.assertEqual(hypr["sourceKind"], "browser")
            self.assertFalse(hypr["parameterized"])

            gh = by_url["https://github.com/search?q={input}&type=code"]
            self.assertEqual(gh["title"], "GitHub Code")
            self.assertEqual(gh["folder"], "")
            self.assertTrue(gh["parameterized"])
            self.assertEqual(gh["prompt"], "Enter query\u2026")

    def test_external_parsers_json_yaml_toml_txt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)

            json_file = root / "nvim.json"
            json_file.write_text(
                json.dumps(
                    {
                        "github": {
                            "name": "GitHub Group",
                            "Search Code": "https://github.com/search?q=%s&type=code",
                            "Unsafe": "javascript:alert(1)",
                        },
                        "Omarchy": "https://omarchy.org/",
                    }
                ),
                encoding="utf-8",
            )

            yaml_file = root / "work.yaml"
            yaml_file.write_text(
                "# work bookmarks\n"
                'Google: "https://www.google.com/search?q=%s"\n'
                "Dev:\n"
                "  Plugins: https://plugins.omarchy.org/?q={input}#catalog # keep hash\n"
                "  BadLink: javascript:void(0)\n",
                encoding="utf-8",
            )

            toml_file = root / "refs.toml"
            toml_file.write_text(
                'Crates = "https://crates.io/search?q=%s"\n'
                'Bad = "file:///etc/passwd"\n'
                "\n"
                "[Docs.Arch]\n"
                'Wiki = "https://wiki.archlinux.org/"\n',
                encoding="utf-8",
            )

            txt_file = root / "notes.txt"
            txt_file.write_text(
                "# header comment\n"
                "\n"
                "Omarchy: News: https://omarchy.org/news/\n"
                "https://pypi.org/search/?q=%s\n"
                "XSS: javascript:alert(1)\n"
                "Data: data:text/html,hi\n",
                encoding="utf-8",
            )

            proc = self.run_helper(
                [
                    "sync",
                    "--external",
                    str(json_file),
                    "--external",
                    str(yaml_file),
                    "--external",
                    str(toml_file),
                    "--external",
                    str(txt_file),
                ]
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)
            self.assertEqual(payload["warnings"], [])

            ext = payload["externalBookmarks"]
            urls = [e["url"] for e in ext]
            self.assertNotIn("javascript:alert(1)", urls)
            self.assertNotIn("javascript:void(0)", urls)
            self.assertNotIn("file:///etc/passwd", urls)
            self.assertNotIn("data:text/html,hi", urls)

            by_url = {e["url"]: e for e in ext}
            self.assertEqual(len(ext), 8)

            self.assertEqual(
                by_url["https://github.com/search?q=%s&type=code"]["title"], "Search Code"
            )
            self.assertEqual(by_url["https://github.com/search?q=%s&type=code"]["folder"], "github")
            self.assertTrue(by_url["https://github.com/search?q=%s&type=code"]["parameterized"])
            self.assertEqual(by_url["https://omarchy.org/"]["sourceLabel"], "nvim.json")

            self.assertEqual(
                by_url["https://www.google.com/search?q=%s"]["sourceLabel"], "work.yaml"
            )
            self.assertEqual(
                by_url["https://plugins.omarchy.org/?q={input}#catalog"]["folder"],
                "Dev",
            )
            self.assertTrue(
                by_url["https://plugins.omarchy.org/?q={input}#catalog"]["parameterized"]
            )

            self.assertEqual(by_url["https://wiki.archlinux.org/"]["folder"], "Docs / Arch")
            self.assertEqual(by_url["https://crates.io/search?q=%s"]["sourceLabel"], "refs.toml")

            self.assertEqual(by_url["https://omarchy.org/news/"]["title"], "Omarchy: News")
            self.assertEqual(
                by_url["https://pypi.org/search/?q=%s"]["title"], "https://pypi.org/search/?q=%s"
            )
            self.assertTrue(by_url["https://pypi.org/search/?q=%s"]["parameterized"])

            # Also verify YAML list-of-bookmarks and version: 1 JSON format
            yaml_list = root / "list.yaml"
            yaml_list.write_text(
                "bookmarks:\n"
                "  - title: Arch Packages\n"
                "    url: https://archlinux.org/packages/?q={input}\n"
                "    prompt: Package name\n"
                "    tags:\n"
                "      - arch\n"
                "      - pkg\n"
                "  - title: Unsafe\n"
                "    url: javascript:alert(1)\n",
                encoding="utf-8",
            )
            v1_json = root / "v1.json"
            v1_json.write_text(
                json.dumps(
                    {
                        "version": 1,
                        "bookmarks": [
                            {
                                "title": "Omarchy Manual",
                                "url": "https://omarchy.org/manual/",
                                "alias": "om",
                            }
                        ],
                    }
                ),
                encoding="utf-8",
            )
            proc2 = self.run_helper(
                ["sync", "--external", str(yaml_list), "--external", str(v1_json)]
            )
            self.assertEqual(proc2.returncode, 0, msg=proc2.stderr)
            payload2 = json.loads(proc2.stdout)
            self.assertEqual(payload2["warnings"], [])
            self.assertEqual(len(payload2["externalBookmarks"]), 2)
            self.assertEqual(payload2["externalBookmarks"][0]["tags"], ["arch", "pkg"])
            self.assertEqual(payload2["externalBookmarks"][0]["prompt"], "Package name")
            self.assertEqual(payload2["externalBookmarks"][1]["alias"], "om")

    def test_atomic_write_json_rejects_invalid_and_preserves_existing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp) / "bookmarks.json"
            sentinel = (
                '{"version": 1, "bookmarks": [{"title": "Keep", "url": "https://omarchy.org/"}]}\n'
            )
            dest.write_text(sentinel, encoding="utf-8")

            bad_proc = self.run_helper(
                ["write-json", "--path", str(dest)],
                stdin_text="{not valid json",
            )
            self.assertNotEqual(bad_proc.returncode, 0)
            self.assertEqual(dest.read_text(encoding="utf-8"), sentinel)
            self.assertEqual(list(Path(tmp).glob("*.tmp")), [])

            new_obj = {
                "version": 1,
                "bookmarks": [{"title": "Updated", "url": "https://omarchy.org/manual/"}],
            }
            good_proc = self.run_helper(
                ["write-json", "--path", str(dest)],
                stdin_text=json.dumps(new_obj),
            )
            self.assertEqual(good_proc.returncode, 0, msg=good_proc.stderr)
            self.assertEqual(json.loads(dest.read_text(encoding="utf-8")), new_obj)
            self.assertEqual(list(Path(tmp).glob("*.tmp")), [])

    def test_launch_rejects_disallowed_url_scheme(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bin_dir = root / "bin"
            log_file = root / "launch.log"
            make_executable(
                bin_dir / "omarchy-launch-browser",
                f'#!/bin/sh\nprintf "%s\\n" "$@" >> "{log_file}"\n',
            )

            for bad_url in ("javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi"):
                proc = self.run_helper(
                    ["launch", "--browser", "system", "--url", bad_url],
                    env_overrides={"PATH": str(bin_dir)},
                )
                self.assertNotEqual(proc.returncode, 0)
                self.assertFalse(log_file.exists(), msg=f"Browser should not spawn for {bad_url}")

    def test_launch_invokes_system_and_browser_exec_with_private_flag(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bin_dir = root / "bin"
            xdg_data = root / "xdg_data"
            apps_dir = xdg_data / "applications"
            apps_dir.mkdir(parents=True)
            log_file = root / "launch.log"

            make_executable(bin_dir / "brave", "#!/bin/sh\nexit 0\n")
            make_executable(
                bin_dir / "omarchy-launch-browser",
                f'#!/bin/sh\nprintf "SYS:%s\\n" "$*" >> "{log_file}"\n',
            )
            make_executable(
                bin_dir / "uwsm-app",
                f'#!/bin/sh\nprintf "UWSM:%s\\n" "$*" >> "{log_file}"\n',
            )
            make_executable(
                bin_dir / "omarchy-hyprland-focus-app",
                f'#!/bin/sh\nprintf "FOCUS:%s\\n" "$*" >> "{log_file}"\n',
            )
            (apps_dir / "brave-browser.desktop").write_text(
                "[Desktop Entry]\n"
                "Type=Application\n"
                "Name=Brave\n"
                "Exec=brave %U\n"
                "Categories=Network;WebBrowser;\n",
                encoding="utf-8",
            )

            base_env = {
                "PATH": str(bin_dir),
                "XDG_DATA_HOME": str(xdg_data),
                "XDG_DATA_DIRS": "",
                "HYPRLAND_INSTANCE_SIGNATURE": "test-sig",
            }

            sys_proc = self.run_helper(
                ["launch", "--browser", "system", "--private", "--url", "https://omarchy.org/"],
                env_overrides=base_env,
            )
            self.assertEqual(sys_proc.returncode, 0, msg=sys_proc.stderr)
            logged_sys = wait_for_substrings(log_file, ("SYS:--private https://omarchy.org/",))
            self.assertIn("SYS:--private https://omarchy.org/", logged_sys)

            log_file.unlink()
            brave_proc = self.run_helper(
                [
                    "launch",
                    "--browser",
                    "brave",
                    "--private",
                    "--url",
                    "https://omarchy.org/manual/",
                ],
                env_overrides=base_env,
            )
            self.assertEqual(brave_proc.returncode, 0, msg=brave_proc.stderr)
            logged_brave = wait_for_substrings(
                log_file,
                ("UWSM:-- brave --incognito https://omarchy.org/manual/", "FOCUS:^brave.*$"),
            )
            self.assertIn("UWSM:-- brave --incognito https://omarchy.org/manual/", logged_brave)
            self.assertIn("FOCUS:^brave.*$", logged_brave)

            unknown_proc = self.run_helper(
                ["launch", "--browser", "does-not-exist", "--url", "https://omarchy.org/"],
                env_overrides=base_env,
            )
            self.assertNotEqual(unknown_proc.returncode, 0)

            # Verify --browser default resolves defaultBrowser from config.json
            cfg_dir = root / "browse_cfg"
            cfg_dir.mkdir(parents=True)
            (cfg_dir / "config.json").write_text('{"defaultBrowser": "brave"}', encoding="utf-8")
            log_file.unlink()
            default_proc = self.run_helper(
                [
                    "launch",
                    "--browser",
                    "default",
                    "--config-dir",
                    str(cfg_dir),
                    "--url",
                    "https://omarchy.org/news/",
                ],
                env_overrides=base_env,
            )
            self.assertEqual(default_proc.returncode, 0, msg=default_proc.stderr)
            logged_default = wait_for_substrings(
                log_file, ("UWSM:-- brave https://omarchy.org/news/",)
            )
            self.assertIn("UWSM:-- brave https://omarchy.org/news/", logged_default)

    def test_cli_list_and_cli_add_use_omarchy_config_dir_and_validate(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            xdg_cfg = root / "xdg_config"
            legacy_dir = root / "home" / ".config" / "browse"
            env = {
                "HOME": str(root / "home"),
                "XDG_CONFIG_HOME": str(xdg_cfg),
            }

            empty_list = self.run_helper(["cli-list"], env_overrides=env)
            self.assertEqual(empty_list.returncode, 0, msg=empty_list.stderr)
            self.assertEqual(json.loads(empty_list.stdout), {"version": 1, "bookmarks": []})

            add_proc = self.run_helper(
                [
                    "cli-add",
                    "--title",
                    "Search GitHub",
                    "--url",
                    "https://github.com/search?q={input}",
                    "--browser",
                    "brave",
                ],
                env_overrides=env,
            )
            self.assertEqual(add_proc.returncode, 0, msg=add_proc.stderr)

            expected_file = xdg_cfg / "omarchy" / "browse" / "bookmarks.json"
            self.assertTrue(expected_file.exists())
            self.assertFalse(legacy_dir.exists())

            listed = self.run_helper(["cli-list"], env_overrides=env)
            self.assertEqual(listed.returncode, 0, msg=listed.stderr)
            data = json.loads(listed.stdout)
            self.assertEqual(data["version"], 1)
            self.assertEqual(len(data["bookmarks"]), 1)
            self.assertEqual(
                data["bookmarks"][0],
                {
                    "title": "Search GitHub",
                    "url": "https://github.com/search?q={input}",
                    "prompt": "Enter query\u2026",
                    "browser": "brave",
                    "alias": "",
                    "tags": [],
                },
            )

            bad_add = self.run_helper(
                ["cli-add", "--title", "Evil", "--url", "javascript:alert(1)"],
                env_overrides=env,
            )
            self.assertNotEqual(bad_add.returncode, 0)
            self.assertEqual(
                len(json.loads(expected_file.read_text(encoding="utf-8"))["bookmarks"]), 1
            )

            # Corrupt bookmarks.json must not be overwritten
            expected_file.write_text("{corrupt", encoding="utf-8")
            corrupt_add = self.run_helper(
                ["cli-add", "--title", "Another", "--url", "https://omarchy.org/"],
                env_overrides=env,
            )
            self.assertNotEqual(corrupt_add.returncode, 0)
            self.assertEqual(expected_file.read_text(encoding="utf-8"), "{corrupt")

    def test_sync_reports_warnings_for_missing_and_corrupt_sources(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bad_json = root / "broken.json"
            bad_json.write_text("{broken", encoding="utf-8")

            proc = self.run_helper(
                [
                    "sync",
                    "--sqlite",
                    f"firefox:{root / 'missing.sqlite'}",
                    "--external",
                    str(root / "missing.yaml"),
                    "--external",
                    str(bad_json),
                ]
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)
            self.assertEqual(payload["browserBookmarks"], [])
            self.assertEqual(payload["externalBookmarks"], [])
            self.assertGreaterEqual(len(payload["warnings"]), 3)

    def test_suggest_providers_cache_and_safety(self) -> None:
        import importlib.util
        import io
        from unittest.mock import patch

        spec = importlib.util.spec_from_file_location("browse_helper", str(HELPER_PATH))
        mod = importlib.util.module_from_spec(spec)
        assert spec.loader is not None
        spec.loader.exec_module(mod)

        class FakeResp:
            def __init__(self, body: bytes) -> None:
                self._buf = io.BytesIO(body)

            def read(self, n: int = -1) -> bytes:
                return self._buf.read(n)

            def __enter__(self) -> "FakeResp":
                return self

            def __exit__(self, *_args: object) -> None:
                return None

        def run_suggest(url: str, query: str, cache_dir: Path) -> dict:
            buf = io.StringIO()
            with patch("sys.stdout", buf):
                rc = mod.main(
                    ["suggest", f"--url={url}", f"--query={query}", f"--cache-dir={cache_dir}"]
                )
            self.assertEqual(rc, 0)
            return json.loads(buf.getvalue())

        with tempfile.TemporaryDirectory() as tmp:
            cache_dir = Path(tmp) / "cache"

            # 1. GitHub repos (also filters unsafe URLs)
            gh_payload = json.dumps(
                {
                    "items": [
                        {
                            "full_name": "lalitmee/dotfiles",
                            "html_url": "https://github.com/lalitmee/dotfiles",
                            "stargazers_count": 42,
                            "description": "My dotfiles",
                        },
                        {
                            "full_name": "bad/repo",
                            "html_url": "javascript:alert(1)",
                            "stargazers_count": 1,
                        },
                    ]
                }
            ).encode("utf-8")
            with patch.object(mod.urllib.request, "urlopen", return_value=FakeResp(gh_payload)):
                res = run_suggest(
                    "https://github.com/search?q={input}&type=repositories", "lalitmee", cache_dir
                )
            self.assertTrue(res["ok"])
            self.assertEqual(res["provider"], "github-repos")
            self.assertEqual(len(res["items"]), 1)
            self.assertEqual(res["items"][0]["title"], "lalitmee/dotfiles")
            self.assertEqual(res["items"][0]["badge"], "★ 42")

            # 2. Google autocomplete
            goog_payload = json.dumps(["omarchy", ["omarchy linux", "omarchy plugins"]]).encode(
                "utf-8"
            )
            with patch.object(mod.urllib.request, "urlopen", return_value=FakeResp(goog_payload)):
                res = run_suggest("https://www.google.com/search?q={input}", "omarchy", cache_dir)
            self.assertEqual(res["provider"], "google")
            self.assertEqual(res["items"][0]["title"], "omarchy linux")
            self.assertEqual(
                res["items"][0]["url"], "https://www.google.com/search?q=omarchy%20linux"
            )

            # 3. Omarchy plugins catalog fetches once then reads cache
            cat_payload = json.dumps(
                {
                    "plugins": [
                        {
                            "id": "typecraft.omacast",
                            "name": "omacast",
                            "author": "typecraft",
                            "description": "Launcher",
                            "repositoryUrl": "https://github.com/typecraft/omacast",
                        },
                        {
                            "id": "lalitmee.browse",
                            "name": "browse.omarchy",
                            "author": "lalitmee",
                            "description": "Bookmarks",
                            "repositoryUrl": "https://github.com/lalitmee/browse.omarchy",
                        },
                    ]
                }
            ).encode("utf-8")
            with patch.object(
                mod.urllib.request, "urlopen", return_value=FakeResp(cat_payload)
            ) as mock_open:
                res1 = run_suggest(
                    "https://plugins.omarchy.org/?q={input}#catalog", "browse", cache_dir
                )
                self.assertEqual(mock_open.call_count, 1)
            self.assertEqual(len(res1["items"]), 1)
            self.assertEqual(res1["items"][0]["title"], "browse.omarchy")

            with patch.object(
                mod.urllib.request, "urlopen", side_effect=RuntimeError("should use cache")
            ):
                res2 = run_suggest(
                    "https://plugins.omarchy.org/?q={input}#catalog", "omacast", cache_dir
                )
            self.assertEqual(len(res2["items"]), 1)
            self.assertEqual(res2["items"][0]["title"], "omacast")

            # 4. Network error degrades cleanly with ok=False and exit 0
            with patch.object(mod.urllib.request, "urlopen", side_effect=OSError("offline")):
                res_err = run_suggest("https://www.npmjs.com/search?q={input}", "vite", cache_dir)
            self.assertFalse(res_err["ok"])
            self.assertEqual(res_err["items"], [])

    def test_tab_runtime_fallback_is_private_and_shared(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, {"XDG_RUNTIME_DIR": ""}):
            with patch.object(browse_tab_runtime, "TEMP_DIR", Path(tmp)):
                expected = Path(tmp) / f"browse-omarchy-tabs-{os.getuid()}"
                with self.assertRaises(FileNotFoundError):
                    browse_tab_runtime.tabs_runtime_dir()
                self.assertEqual(browse_tab_runtime.tabs_runtime_dir(create=True), expected)
                self.assertEqual(browse_tab_runtime.tabs_runtime_dir(), expected)
                self.assertEqual(stat.S_IMODE(expected.stat().st_mode), 0o700)

    def test_tab_runtime_rejects_unsafe_directories(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            private = root / "private"
            private.mkdir(mode=0o700)
            alias = root / "alias"
            alias.symlink_to(private, target_is_directory=True)
            public = root / "public"
            public.mkdir(mode=0o700)
            public.chmod(0o777)
            for path in (alias, public, alias / "tabs", public / "tabs"):
                with self.subTest(path=path), self.assertRaises(PermissionError):
                    browse_tab_runtime.tabs_runtime_dir(override=str(path), create=True)
            proc = self.run_helper(["list-tabs", "--runtime-dir", str(public)])
            self.assertEqual(proc.returncode, 1, msg=proc.stderr)
            self.assertEqual(json.loads(proc.stdout)["tabs"], [])

    def test_list_and_focus_tabs_via_runtime_socket(self) -> None:
        import socket
        import threading

        with tempfile.TemporaryDirectory() as tmp:
            runtime_dir = Path(tmp) / "browse-omarchy-tabs"
            runtime_dir.mkdir(mode=0o700)

            # Stale PID should be ignored and cleaned up
            stale_snap = runtime_dir / "99999999.json"
            stale_snap.write_text(json.dumps({"pid": 99999999, "tabs": []}), encoding="utf-8")
            stale_snap.chmod(0o600)

            pid = os.getpid()
            snap_file = runtime_dir / f"{pid}.json"
            snap_file.write_text(
                json.dumps(
                    {
                        "pid": pid,
                        "browserId": "brave",
                        "browserName": "Brave",
                        "tabs": [
                            {
                                "tabId": 10,
                                "windowId": 2,
                                "index": 1,
                                "title": "Docs",
                                "url": "https://docs.example.com/",
                                "active": False,
                                "windowFocused": False,
                                "lastAccessed": 100,
                            },
                            {
                                "tabId": 11,
                                "windowId": 2,
                                "index": 0,
                                "title": "GitHub",
                                "url": "https://github.com/lalitmee",
                                "active": True,
                                "windowFocused": True,
                                "lastAccessed": 200,
                            },
                        ],
                    }
                ),
                encoding="utf-8",
            )
            snap_file.chmod(0o600)
            public_snapshot = runtime_dir / "public.json"
            public_snapshot.write_bytes(snap_file.read_bytes())
            public_snapshot.chmod(0o644)
            (runtime_dir / "alias.json").symlink_to(snap_file)

            proc = self.run_helper(["list-tabs"], env_overrides={"XDG_RUNTIME_DIR": tmp})
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)
            self.assertTrue(payload["ok"])
            self.assertFalse(stale_snap.exists())
            self.assertEqual(len(payload["tabs"]), 2)
            self.assertEqual(payload["tabs"][0]["title"], "GitHub")
            self.assertEqual(payload["tabs"][0]["browserId"], "brave")

            sock_path = runtime_dir / f"{pid}.sock"
            received: list[dict] = []
            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.bind(str(sock_path))
            sock_path.chmod(0o600)
            server.listen(1)

            def serve_one() -> None:
                conn, _ = server.accept()
                with conn:
                    data = conn.recv(4096).decode("utf-8").strip()
                    received.append(json.loads(data))
                    conn.sendall(b'{"ok":true}\n')

            t = threading.Thread(target=serve_one, daemon=True)
            t.start()
            try:
                focus_proc = self.run_helper(
                    [
                        "focus-tab",
                        "--pid",
                        str(pid),
                        "--window-id",
                        "2",
                        "--tab-id",
                        "10",
                        "--browser",
                        "brave",
                    ],
                    env_overrides={"XDG_RUNTIME_DIR": tmp, "HYPRLAND_INSTANCE_SIGNATURE": ""},
                )
                self.assertEqual(focus_proc.returncode, 0, msg=focus_proc.stderr)
                self.assertEqual(received, [{"cmd": "focus", "windowId": 2, "tabId": 10}])
            finally:
                server.close()


if __name__ == "__main__":
    unittest.main()
