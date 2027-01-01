# browse.omarchy — agent guidance

`browse.omarchy` is an Omarchy 4.0 overlay plugin (QML + JS + Python + Bash) with zero runtime npm/pip dependencies.

## Deterministic checks

Run these before finishing any code change:

1. **Full local test & contract suite:**
   ```bash
   bash tests/run_all.sh
   ```
   Runs `omarchy plugin validate .`, `tests/manifest.test.sh`, `node --test tests/*.test.js` (including UI static guards), `python3 -m unittest discover -s tests -v`, `tests/cli.test.sh`, `tests/qml_services_check.sh`, and `qmllint`.

2. **Linters & formatters (pre-commit):**
   ```bash
   pre-commit run --all-files
   ```
   Enforces Biome (JS/JSON), Ruff (Python), ShellCheck (Bash), `qmllint` (QML), and standard hygiene checks.

## Maintainability & QML constraints

- **`core/*.js` runs inside the QML JS engine:** keep it free of Node-only globals at top level (use dependency injection as tested in `tests/bookmarks_ranker.test.js`).
- **UI safety guards (`tests/ui_guards.test.js`):**
  - Use `PlainText` (or `Text { textFormat: Text.PlainText }`) — never bare `Text`.
  - Use `Style.duration(...)` for animations — never bare numeric durations.
  - Qualify `Commons.Color` via `import qs.Commons as Commons`.
  - Bind `font.pixelSize` to `fontTokens.*`, not `Style.font.*`.
- **Service safety guards (`tests/qml_services_check.sh`):**
  - Never invoke `sh -c` / `bash -c` / `zsh -c`.
  - Resolve `../bin/browse-helper.py` via `Qt.resolvedUrl(...)`.
  - Never reference legacy `~/.config/browse`.
- **CI:** `.github/workflows/ci.yml` enforces Biome, Ruff, ShellCheck, and portable JS/Python/Bash/QML-static tests on every push and PR to `main`.
