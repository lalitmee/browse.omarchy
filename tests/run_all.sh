#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/6] Validating Omarchy plugin manifest and defaults..."
omarchy plugin validate .
bash tests/manifest.test.sh

echo "==> [2/6] Running JavaScript unit and UI guard tests..."
node --test tests/*.test.js

echo "==> [3/6] Running Python helper unit tests..."
python3 -m unittest discover -s tests -v

echo "==> [4/6] Running CLI wrapper tests..."
bash tests/cli.test.sh

echo "==> [5/6] Running QML services checks..."
bash tests/qml_services_check.sh

echo "==> [6/6] Checking QML syntax with qmllint..."
QMLLINT_BIN=""
if [[ -x /usr/lib/qt6/bin/qmllint ]]; then
  QMLLINT_BIN="/usr/lib/qt6/bin/qmllint"
elif command -v qmllint >/dev/null 2>&1; then
  QMLLINT_BIN="$(command -v qmllint)"
fi

if [[ -n "$QMLLINT_BIN" ]]; then
  qmllint_args=()
  if [[ -d /usr/share/omarchy/shell ]]; then
    qmllint_args+=(-I /usr/share/omarchy/shell)
  fi
  "$QMLLINT_BIN" "${qmllint_args[@]}" Launcher.qml ui/*.qml services/*.qml
  echo "PASS: qmllint succeeded"
else
  echo "SKIP: qmllint not found"
fi

echo "ALL_TESTS_PASSED"
