#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BROWSE_BIN="$ROOT_DIR/bin/browse"

TMP_ROOT="$(mktemp -d)"
cleanup() {
  rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT

STUB_BIN="$TMP_ROOT/bin"
LOG_FILE="$TMP_ROOT/stub.log"
mkdir -p "$STUB_BIN"

cat > "$STUB_BIN/omarchy-shell" <<'EOF'
#!/usr/bin/env bash
{
  printf 'CMD:omarchy-shell\n'
  for arg in "$@"; do
    printf 'ARG:%s\n' "$arg"
  done
  printf 'END\n'
} >> "$STUB_LOG_FILE"

if [[ "${STUB_FAIL_BROWSE_TOGGLE:-0}" == "1" && "${1:-}" == "browse" && "${2:-}" == "toggle" ]]; then
  exit 1
fi
EOF
chmod +x "$STUB_BIN/omarchy-shell"

cat > "$STUB_BIN/omarchy-launch-editor" <<'EOF'
#!/usr/bin/env bash
{
  printf 'CMD:omarchy-launch-editor\n'
  for arg in "$@"; do
    printf 'ARG:%s\n' "$arg"
  done
  printf 'END\n'
} >> "$STUB_LOG_FILE"
EOF
chmod +x "$STUB_BIN/omarchy-launch-editor"

export PATH="$STUB_BIN:$PATH"
export STUB_LOG_FILE="$LOG_FILE"

fail() {
  echo "FAIL: $*" >&2
  if [[ -f "$LOG_FILE" ]]; then
    echo "--- stub log ---" >&2
    cat "$LOG_FILE" >&2
    echo "----------------" >&2
  fi
  exit 1
}

reset_log() {
  : > "$LOG_FILE"
}

assert_log_equals() {
  local expected="$1"
  local actual
  actual="$(cat "$LOG_FILE")"
  if [[ "$actual" != "$expected" ]]; then
    echo "Expected log:" >&2
    printf '%s\n' "$expected" >&2
    echo "Actual log:" >&2
    printf '%s\n' "$actual" >&2
    fail "stub invocation mismatch"
  fi
}

# 1. `bin/browse` (no args) calls `omarchy-shell browse toggle`
reset_log
"$BROWSE_BIN"
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:toggle\nEND'

# 2. `bin/browse toggle` calls `omarchy-shell browse toggle`
reset_log
"$BROWSE_BIN" toggle
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:toggle\nEND'

# 3. Fallback: if `omarchy-shell browse toggle` fails, falls back to `omarchy-shell shell toggle lalitmee.browse '{}'`
reset_log
STUB_FAIL_BROWSE_TOGGLE=1 "$BROWSE_BIN"
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:toggle\nEND\nCMD:omarchy-shell\nARG:shell\nARG:toggle\nARG:lalitmee.browse\nARG:{}\nEND'

# 4. `bin/browse search "hyprland"` calls `omarchy-shell browse search hyprland`
reset_log
"$BROWSE_BIN" search "hyprland"
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:search\nARG:hyprland\nEND'

# 5. Quoted multi-word query preserves a single query argument
reset_log
"$BROWSE_BIN" search "hello world"
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:search\nARG:hello world\nEND'

# 6. `show`, `hide`, `settings`, `reload` map to expected IPC methods
reset_log
"$BROWSE_BIN" show
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:show\nEND'

reset_log
"$BROWSE_BIN" hide
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:hide\nEND'

reset_log
"$BROWSE_BIN" settings
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:openSettings\nEND'

reset_log
"$BROWSE_BIN" reload
assert_log_equals $'CMD:omarchy-shell\nARG:browse\nARG:reload\nEND'

# 7. `bin/browse add` writes to $XDG_CONFIG_HOME/omarchy/browse/bookmarks.json (never ~/.config/browse/)
#    and `bin/browse list` outputs it
TEST_HOME="$TMP_ROOT/home"
TEST_XDG="$TMP_ROOT/xdg_config"
mkdir -p "$TEST_HOME"
export HOME="$TEST_HOME"
export XDG_CONFIG_HOME="$TEST_XDG"

reset_log
add_out="$("$BROWSE_BIN" add "Docs" "https://omarchy.org/")"
[[ -f "$TEST_XDG/omarchy/browse/bookmarks.json" ]] || fail "bookmarks.json not created in XDG_CONFIG_HOME/omarchy/browse/"
[[ ! -e "$TEST_HOME/.config/browse" ]] || fail "legacy ~/.config/browse must not be created"

"$BROWSE_BIN" add "GitHub Search" "https://github.com/search?q={input}" "Repo query" >/dev/null

list_out="$("$BROWSE_BIN" list)"
echo "$list_out" | jq -e '
  .version == 1
  and (.bookmarks | length == 2)
  and (.bookmarks[0].title == "Docs" and .bookmarks[0].url == "https://omarchy.org/")
  and (.bookmarks[1].title == "GitHub Search" and .bookmarks[1].url == "https://github.com/search?q={input}" and .bookmarks[1].prompt == "Repo query")
' >/dev/null || fail "bin/browse list output mismatch: $list_out"

# 8. `bin/browse edit` calls `omarchy-launch-editor` with $XDG_CONFIG_HOME/omarchy/browse/bookmarks.json
reset_log
"$BROWSE_BIN" edit
assert_log_equals "CMD:omarchy-launch-editor"$'\n'"ARG:$TEST_XDG/omarchy/browse/bookmarks.json"$'\n'"END"

# 9. When XDG_CONFIG_HOME is unset, `bin/browse edit` uses $HOME/.config/omarchy/browse/bookmarks.json
reset_log
env -u XDG_CONFIG_HOME HOME="$TEST_HOME" PATH="$PATH" STUB_LOG_FILE="$LOG_FILE" "$BROWSE_BIN" edit
assert_log_equals "CMD:omarchy-launch-editor"$'\n'"ARG:$TEST_HOME/.config/omarchy/browse/bookmarks.json"$'\n'"END"

# 10. Symlink invocation resolves SCRIPT_DIR cleanly via readlink -f
SYMLINK_DIR="$TMP_ROOT/symlinks"
mkdir -p "$SYMLINK_DIR"
ln -s "$BROWSE_BIN" "$SYMLINK_DIR/browse"
symlink_list="$("$SYMLINK_DIR/browse" list)"
echo "$symlink_list" | jq -e '.bookmarks | length == 2' >/dev/null || fail "symlinked browse list failed"

# 11. `--help` and `-h` succeed and print usage; invalid usage exits non-zero
help_out="$("$BROWSE_BIN" --help)"
[[ "$help_out" == *"Usage:"* ]] || fail "--help missing Usage"
short_help_out="$("$BROWSE_BIN" -h)"
[[ "$short_help_out" == *"Usage:"* ]] || fail "-h missing Usage"

if "$BROWSE_BIN" unknown-command >/dev/null 2>&1; then
  fail "unknown command should exit non-zero"
fi

if "$BROWSE_BIN" add "OnlyTitle" >/dev/null 2>&1; then
  fail "add without URL should exit non-zero"
fi

echo "PASS: bin/browse CLI wrapper tests passed"
