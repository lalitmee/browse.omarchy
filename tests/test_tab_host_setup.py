"""Regression tests for the actual Tab Bridge setup CLI, isolated from real profiles."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BROWSE = ROOT / "bin/browse"
NAME = "com.lalitmee.browse.json"
DEFAULT_ID = "mjamhggmckmeiglcdplfgpaaecggbjdf"
DIRS = {
    "chrome": "google-chrome",
    "brave": "BraveSoftware/Brave-Browser",
    "vivaldi": "vivaldi",
    "chromium": "chromium",
}


class TabHostSetupTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name) / "home"
        self.home.mkdir()

    def target(self, browser):
        return self.home / ".config" / DIRS[browser] / "NativeMessagingHosts" / NAME

    def setup_cli(self, *args):
        return subprocess.run(
            [str(BROWSE), "tabs", "setup", *args],
            env={**os.environ, "HOME": str(self.home)},
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )

    def test_only_selected_brave_registered(self):
        result = self.setup_cli("--browser", "brave")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([x["browser"] for x in json.loads(result.stdout)["installed"]], ["brave"])
        target = self.target("brave")
        self.assertEqual(
            json.loads(target.read_text())["allowed_origins"], [f"chrome-extension://{DEFAULT_ID}/"]
        )
        self.assertEqual(target.stat().st_mode & 0o777, 0o600)
        for browser in ("chrome", "vivaldi", "chromium"):
            self.assertFalse(self.target(browser).parent.exists())

    def test_multiple_selections_deduplicated(self):
        result = self.setup_cli(
            "--browser", "chrome", "--browser", "vivaldi", "--browser", "chrome"
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            [x["browser"] for x in json.loads(result.stdout)["installed"]], ["chrome", "vivaldi"]
        )
        self.assertTrue(self.target("chrome").is_file())
        self.assertTrue(self.target("vivaldi").is_file())
        self.assertFalse(self.target("brave").parent.exists())

    def test_missing_or_invalid_selection_fails_without_writes(self):
        for args in ((), ("--browser", "firefox"), ("--browser", "brave", "--browser", "../other")):
            with self.subTest(args=args):
                self.assertNotEqual(self.setup_cli(*args).returncode, 0)
                self.assertFalse((self.home / ".config").exists())

    def test_unrelated_registration_is_not_overwritten(self):
        target = self.target("brave")
        target.parent.mkdir(parents=True)
        previous = b'{"name":"com.lalitmee.browse","path":"/other/host"}\n'
        target.write_bytes(previous)
        result = self.setup_cli("--browser", "brave")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(target.read_bytes(), previous)

    def test_target_symlink_does_not_touch_destination(self):
        target = self.target("brave")
        target.parent.mkdir(parents=True)
        victim = self.home / "unrelated"
        victim.write_text("keep this")
        target.symlink_to(victim)
        result = self.setup_cli("--browser", "brave")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(target.is_symlink())
        self.assertEqual(victim.read_text(), "keep this")

    def test_symlinked_parent_directory_is_refused(self):
        target = self.target("brave")
        target.parent.parent.mkdir(parents=True)
        elsewhere = self.home / "elsewhere"
        elsewhere.mkdir()
        target.parent.symlink_to(elsewhere, target_is_directory=True)
        self.assertNotEqual(self.setup_cli("--browser", "brave").returncode, 0)
        self.assertEqual(list(elsewhere.iterdir()), [])

    def test_broken_symlink_is_not_followed(self):
        target = self.target("brave")
        target.parent.mkdir(parents=True)
        victim = self.home / "missing"
        target.symlink_to(victim)
        self.assertNotEqual(self.setup_cli("--browser", "brave").returncode, 0)
        self.assertTrue(target.is_symlink())
        self.assertFalse(victim.exists())

    def test_identical_manifest_is_idempotent(self):
        first = self.setup_cli("--browser", "brave")
        self.assertEqual(first.returncode, 0, first.stderr)
        target = self.target("brave")
        before = target.stat()
        second = self.setup_cli("--browser", "brave")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(target.stat().st_ino, before.st_ino)
        self.assertEqual(target.stat().st_mtime_ns, before.st_mtime_ns)

    def test_conflict_in_second_browser_does_not_overwrite_first(self):
        target = self.target("vivaldi")
        target.parent.mkdir(parents=True)
        target.write_text("unrelated manifest")
        result = self.setup_cli("--browser", "brave", "--browser", "vivaldi")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(target.read_text(), "unrelated manifest")
        self.assertFalse(self.target("brave").exists())

    def test_extension_id_validation_before_writes(self):
        result = self.setup_cli("--browser", "brave", "--extension-id", "not-a-chrome-id")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.home / ".config").exists())

    def test_unselected_existing_registration_is_untouched(self):
        unrelated = self.target("chrome")
        unrelated.parent.mkdir(parents=True)
        unrelated.write_text("unrelated")
        before = unrelated.stat()
        result = self.setup_cli("--browser", "brave")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(unrelated.read_text(), "unrelated")
        self.assertEqual(unrelated.stat().st_mtime_ns, before.st_mtime_ns)

    def test_symlinked_config_ancestor_is_refused(self):
        elsewhere = self.home / "elsewhere"
        elsewhere.mkdir()
        (self.home / ".config").symlink_to(elsewhere, target_is_directory=True)
        self.assertNotEqual(self.setup_cli("--browser", "brave").returncode, 0)
        self.assertEqual(list(elsewhere.iterdir()), [])

    def test_hardlinked_manifest_is_refused(self):
        target = self.target("brave")
        target.parent.mkdir(parents=True)
        other = self.home / "other"
        other.write_text("keep")
        os.link(other, target)
        self.assertNotEqual(self.setup_cli("--browser", "brave").returncode, 0)
        self.assertEqual(other.read_text(), "keep")

    def test_custom_extension_ids_are_explicit_and_deduplicated(self):
        custom = "a" * 32
        result = self.setup_cli(
            "--browser", "chrome", "--extension-id", custom, "--extension-id", custom
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            json.loads(self.target("chrome").read_text())["allowed_origins"],
            [f"chrome-extension://{custom}/"],
        )

    def test_world_writable_host_directory_is_refused(self):
        target = self.target("brave")
        target.parent.mkdir(parents=True)
        target.parent.chmod(0o777)
        self.assertNotEqual(self.setup_cli("--browser", "brave").returncode, 0)
        self.assertFalse(target.exists())
