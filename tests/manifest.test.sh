#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# 1. Validate manifest and plugin structure using Omarchy CLI
test -f manifest.json || fail "manifest.json: No such file or directory"
omarchy plugin validate . || fail "omarchy plugin validate . failed"

jq -e '
  .schemaVersion == 1
  and .id == "lalitmee.browse"
  and .name == "browse.omarchy"
  and (.version | type == "string" and length > 0)
  and .kinds == ["overlay"]
  and .keepLoaded == true
  and .entryPoints == { "overlay": "Launcher.qml" }
' manifest.json >/dev/null || fail "manifest.json contract check failed"

# 2. Validate defaults/bookmarks.json schema and all 30 starter entries
test -f defaults/bookmarks.json || fail "defaults/bookmarks.json: No such file or directory"
jq -e '
  .version == 1
  and (.bookmarks | type == "array" and length == 30)
  and all(.bookmarks[]; (.title | type == "string" and length > 0) and (.url | type == "string" and (startswith("https://") or startswith("http://"))))
  and all(.bookmarks[] | select(.url | contains("{input}")); (.prompt | type == "string" and length > 0))
' defaults/bookmarks.json >/dev/null || fail "defaults/bookmarks.json schema check failed"

expected_urls=(
  # Web & Developer Search (7)
  "https://www.google.com/search?q={input}"
  "https://www.youtube.com/results?search_query={input}"
  "https://github.com/search?q={input}&type=repositories"
  "https://github.com/search?q={input}&type=code"
  "https://www.npmjs.com/search?q={input}"
  "https://pypi.org/search/?q={input}"
  "https://crates.io/search?q={input}"
  # Gmail Operators & Views (13)
  "https://mail.google.com/mail/u/0/#search/{input}"
  "https://mail.google.com/mail/u/0/#search/from%3A{input}"
  "https://mail.google.com/mail/u/0/#search/to%3A{input}"
  "https://mail.google.com/mail/u/0/#search/subject%3A%28{input}%29"
  "https://mail.google.com/mail/u/0/#search/has%3Aattachment%20{input}"
  "https://mail.google.com/mail/u/0/#search/newer_than%3A30d%20{input}"
  "https://mail.google.com/mail/u/0/#search/label%3A{input}"
  "https://mail.google.com/mail/u/0/#search/category%3A{input}"
  "https://mail.google.com/mail/u/0/#search/in%3Ainbox%20is%3Aunread"
  "https://mail.google.com/mail/u/0/#search/is%3Astarred"
  "https://mail.google.com/mail/u/0/#search/is%3Aimportant%20is%3Aunread"
  "https://mail.google.com/mail/u/0/#search/category%3Apurchases"
  "https://mail.google.com/mail/u/0/#search/category%3Areservations"
  # Official Omarchy Resources (10)
  "https://omarchy.org/"
  "https://omarchy.org/manual/"
  "https://omarchy.org/news/"
  "https://github.com/omacom/omarchy/releases"
  "https://github.com/omacom/omarchy"
  "https://github.com/omacom/omarchy/issues?q={input}"
  "https://github.com/omacom/omarchy/discussions"
  "https://plugins.omarchy.org/"
  "https://plugins.omarchy.org/?q={input}#catalog"
  "https://omarchy.org/discord"
)

for url in "${expected_urls[@]}"; do
  jq -e --arg u "$url" 'any(.bookmarks[]; .url == $u)' defaults/bookmarks.json >/dev/null \
    || fail "defaults/bookmarks.json missing expected URL: $url"
done

# 3. Validate i18n/en.json flat catalog
test -f i18n/en.json || fail "i18n/en.json: No such file or directory"
jq -e '
  type == "object"
  and (keys | length) > 15
  and all(.[]; (type == "string" and length > 0) or (type == "object" and has("other")))
' i18n/en.json >/dev/null || fail "i18n/en.json schema check failed"

echo "PASS: manifest, 30 starter bookmarks, and i18n/en.json validated"
