import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

PATH = Path(__file__).resolve().parents[1] / "bin/browse-helper.py"
SPEC = importlib.util.spec_from_file_location("browse_container_helper", PATH)
HELPER = importlib.util.module_from_spec(SPEC)

sys.path.insert(0, str(PATH.parent))
SPEC.loader.exec_module(HELPER)


class ContainerTests(unittest.TestCase):
    def test_external_and_launch(self):
        import argparse

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            file = root / "bookmarks.json"
            entry = {
                "title": "Fixture A",
                "url": "https://example.com/",
                "browser": "brave",
                "container": "Fixture A",
            }
            file.write_text(json.dumps({"version": 1, "bookmarks": [entry]}))
            with patch.dict(
                os.environ, {"XDG_CONFIG_HOME": str(root), "HYPRLAND_INSTANCE_SIGNATURE": ""}
            ):
                normalized = HELPER.validate_global_bookmark(entry)[0]
                self.assertEqual(normalized["container"], "Fixture A")
                self.assertIsNone(HELPER.validate_global_bookmark(dict(entry, browser="system"))[0])
                synced = HELPER._flatten_mapping_tree(entry, [], "fixture", "Fixture")
                self.assertEqual(synced[0]["container"], "Fixture A")
                prefs = root / "BraveSoftware/Brave-Browser/Default/Preferences"
                prefs.parent.mkdir(parents=True)
                prefs.write_text(
                    json.dumps(
                        {
                            "brave": {
                                "containers": {"enabled": True, "list": [{"name": "Fixture A"}]}
                            }
                        }
                    )
                )
                args = argparse.Namespace(
                    url=entry["url"],
                    browser="brave",
                    container="Fixture A",
                    private=False,
                    config_dir=None,
                )
                with (
                    patch.object(
                        HELPER,
                        "discover_openers",
                        return_value=[
                            {"id": "brave", "exec": "brave", "privateFlag": "--incognito"}
                        ],
                    ),
                    patch.object(HELPER.subprocess, "Popen") as launch,
                    patch.object(HELPER.shutil, "which", return_value=None),
                ):
                    self.assertEqual(HELPER.cmd_launch(args), 0)
                    self.assertEqual(
                        launch.call_args.args[0],
                        [
                            "brave",
                            "--profile-directory=Default",
                            "--container=Fixture A",
                            entry["url"],
                        ],
                    )
                    launch.reset_mock()
                    args.container = "Missing"
                    self.assertNotEqual(HELPER.cmd_launch(args), 0)
                    launch.assert_not_called()
                    args.container = "Fixture A"
                    args.private = True
                    self.assertNotEqual(HELPER.cmd_launch(args), 0)
                    launch.assert_not_called()
                    args.private = False
                    args.browser = "system"
                    self.assertNotEqual(HELPER.cmd_launch(args), 0)
                    launch.assert_not_called()


if __name__ == "__main__":
    unittest.main()
