"""Shared private runtime paths for the native tab bridge."""

import os
import stat
from collections.abc import Callable
from pathlib import Path

TEMP_DIR = Path("/tmp")


def require_private_entry(
    path: Path, info: os.stat_result, is_expected_type: Callable[[int], bool]
) -> None:
    if not is_expected_type(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise PermissionError(f"Unsafe tab bridge entry: {path}")


def _require_trusted_parents(path: Path) -> None:
    uid = os.getuid()
    for parent in reversed(path.parents):
        info = parent.lstat()
        # A root-owned sticky directory such as /tmp protects its owned children
        # from being renamed or removed by other users.
        writable_by_others = info.st_mode & 0o022
        root_owned_sticky = info.st_uid == 0 and info.st_mode & stat.S_ISVTX
        if (
            not stat.S_ISDIR(info.st_mode)
            or info.st_uid not in (0, uid)
            or (writable_by_others and not root_owned_sticky)
        ):
            raise PermissionError(f"Unsafe tab bridge parent directory: {parent}")


def tabs_runtime_dir(*, create: bool = False, override: str | None = None) -> Path:
    xdg_runtime = None
    if override is not None:
        path = Path(override).absolute()
    elif runtime := os.environ.get("XDG_RUNTIME_DIR"):
        xdg_runtime = Path(runtime)
        path = xdg_runtime / "browse-omarchy-tabs"
    else:
        path = TEMP_DIR / f"browse-omarchy-tabs-{os.getuid()}"

    if not path.is_absolute() or ".." in path.parts:
        raise PermissionError(f"Invalid tab bridge directory path: {path}")

    _require_trusted_parents(path)
    if xdg_runtime is not None:
        require_private_entry(xdg_runtime, xdg_runtime.lstat(), stat.S_ISDIR)
    if create:
        path.mkdir(mode=0o700, exist_ok=True)
    require_private_entry(path, path.lstat(), stat.S_ISDIR)
    return path
