# browse.omarchy

<p align="left">
  <img src="assets/logo.png" alt="browse.omarchy logo" width="64" height="64" />
</p>

Global bookmark manager, parameterized web search launcher, and live browser tab switcher for Omarchy (`lalitmee.browse`).

`browse.omarchy` summons an instant, keyboard-first floating overlay inside `omarchy-shell` (`WlrLayershell.namespace: "omarchy-menu"`) with native Omarchy theme colors, fonts, borders, glassy transparency, reduced motion, and translation catalog support.

## Features

- **Unified bookmark & quicklink search:** Fuzzy + alias + frecency ranking across:
  - Global bookmarks & `{input}` / `%s` search templates (`~/.config/omarchy/browse/bookmarks.json`)
  - Live-synced bookmarks from installed browsers (`Brave`, `Vivaldi`, `Google Chrome`, `Chromium`, `Firefox`, `Zen`)
  - External `browse.nvim` bookmark files (`.json`, `.yaml`, `.toml`, `.txt`)
- **Omnibox inline `{input}` prompt:** Activating a parameterized bookmark morphs the top search bar into a query prompt with live URL-encoded preview (`encodeURIComponent`), target browser indicator, and private/incognito launch (`⇧↵`).
- **Inline bookmark management:** Create (`^N`), edit or pin browser copies (`^E`), delete with confirmation (`^X`), copy URLs (`^Y`), open raw JSON in `omarchy-launch-editor` (`^O`), and configure sync sources (`^,`).
- **First-run onboarding:** Automatically prompts on first launch to choose your default browser, select detected browser bookmark sources, and optionally seed 30 starter templates (web/dev search, Gmail search operators, and Omarchy links).

## Screenshots

### Unified Bookmark & Quicklink Search
Fuzzy + alias + frecency ranking across global templates, synced browser bookmarks, and external bookmark files, with `Alt+1`–`Alt+9` quick-launch shortcuts.

![Unified bookmark and quicklink search](assets/screenshot-search.png)

### Parameterized `{input}` Search Prompt
Selecting a `{input}` or `%s` template morphs the search bar into an inline query prompt with live URL-encoded preview, target browser indicator, and private/incognito launch (`⇧↵`).

![Parameterized inline search prompt](assets/screenshot-prompt.png)

### Live Browser Tabs Switcher (`^T`)
Switch to open tabs across Brave, Vivaldi, Google Chrome, and Chromium and jump straight to the selected window and tab.

![Live browser tabs switcher](assets/screenshot-tabs.png)

### Inline Bookmark Creation & Editing (`^N` / `^E`)
Create or edit global bookmarks, insert `{input}` placeholders, pick per-bookmark target browsers, and assign aliases or tags without leaving the overlay.

![New bookmark form](assets/screenshot-form.png)

### Settings (`^,`)
Configure default browser, synced browser bookmark sources, deduplication, live `{input}` suggestions, `Window Size`, and `Font Size` presets.

![Settings view](assets/screenshot-settings.png)

## Installation

Install and enable the plugin using the Omarchy CLI:

```bash
omarchy plugin add https://github.com/lalitmee/browse.omarchy --enable
```

### Hyprland Keybinding

Add a binding in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + B", "Browse Bookmarks", hl.dsp.global("browse:toggle"))
```

Reload Hyprland config (or summon directly with `omarchy-shell browse toggle` / `bin/browse`).

## Keyboard Shortcuts

### Search View

| Shortcut | Action |
|---|---|
| `↑` / `↓` or `^P` / `^J` | Move selection (`PgUp` / `PgDn` to jump) |
| `↵` | Open URL or enter `{input}` prompt |
| `⇧↵` | Open URL or enter `{input}` prompt in Incognito/Private |
| `⇥` (`Tab`) | Enter `{input}` prompt on selected parameterized entry |
| `Alt+1` .. `Alt+9` | Quick-open or prompt the Nth visible result |
| `^S` | Cycle source filter (`All` → `Global` → enabled browsers) |
| `^B` | Cycle target browser for the current session (resets on next open) |
| `^K` | Toggle contextual Action Panel |
| `^N` | Create a new global bookmark |
| `^E` | Edit selected global bookmark (or pin copy of browser/external bookmark) |
| `^X` | Delete selected global bookmark (inline confirmation) |
| `^Y` | Copy selected URL / template via `wl-copy` |
| `^O` | Hide overlay and open `bookmarks.json` in `omarchy-launch-editor` |
| `^,` | Open Settings |
| `^R` | Refresh browser & external bookmark sync |
| `^U` | Clear search query |
| `Esc` | Unwind active overlay (`ActionPanel` → `ConfirmBar` → `Search` → `Hide`) |

### `{input}` Prompt Mode

| Shortcut | Action |
|---|---|
| `↵` / `⇧↵` | URL-encode non-empty query and launch (or launch private/incognito) |
| `^B` | Switch target browser mid-prompt |
| `^Y` | Copy expanded URL (or template if empty) via `wl-copy` |
| `^O` | Hide overlay and open `bookmarks.json` in `omarchy-launch-editor` |
| `^U` | Clear prompt input |
| `Esc` | Return to Search View |

### Forms, Onboarding & Settings

| Shortcut | Action |
|---|---|
| `Tab` / `⇧Tab` | Move between controls |
| `^↵` | Save bookmark (`QuicklinkForm`) or finish setup (`Onboarding`) |
| `^O` | Hide overlay and open `bookmarks.json` (in Form) or `config.json` (in Settings) |
| `^R` | Refresh browser sync (in Settings) |
| `Esc` | Cancel / go back (or skip startup onboarding) |

## CLI & IPC

The bundled `bin/browse` script wraps both shell IPC and non-GUI helper actions:

```bash
# Overlay IPC (via omarchy-shell)
bin/browse                  # Toggle overlay
bin/browse toggle           # Toggle overlay
bin/browse new-bookmark     # Toggle New Bookmark form
bin/browse tabs             # Toggle Browser Tabs mode
bin/browse show             # Show overlay
bin/browse hide             # Hide overlay
bin/browse search "github"  # Open pre-filled with query
bin/browse settings         # Open Settings view
bin/browse reload           # Reload files and refresh sync

# Terminal bookmark & tab commands
bin/browse add "Omarchy Docs" "https://omarchy.org/manual/"
bin/browse add "GitHub Code" "https://github.com/search?q={input}&type=code" "Code keywords" --alias ghc --tags dev,search
bin/browse list             # Print global bookmarks JSON
bin/browse tabs list        # Print open browser tabs JSON
bin/browse tabs setup       # Install Chromium/Brave/Vivaldi native messaging host
bin/browse edit             # Open bookmarks.json in omarchy-launch-editor
```

IPC target `browse` also exposes `toggle()`, `newBookmark()`, `tabs()`, `show()`, `hide()`, `search(query)`, `openSettings()`, `reload()`, and `ping()` via `omarchy-shell browse <method>`, plus `GlobalShortcut` names `toggle`, `new-bookmark`, and `tabs` under app ID `browse`.

## Browser Tabs Mode

Switch between **Bookmarks** and **Tabs** inside the launcher with `^T` (or bind `browse:tabs` directly, e.g. `SUPER + ALT + T` in `~/.config/hypr/bindings.lua`).

Live tabs in Brave, Vivaldi, Google Chrome, and Chromium require the optional companion extension. While Chrome Web Store review is pending, you can load the extension unpacked from its [pinned source](https://github.com/lalitmee/browse.omarchy/tree/c813350528be2fe6e400d98cf8ac9b1c5d964e79/extension).

1. Run this in Bash to download the pinned GitHub source archive, check its SHA-256 digest, and extract the extension into a new directory. The last line prints the directory to select in your browser.

   ```bash
   (
     set -e
     revision=c813350528be2fe6e400d98cf8ac9b1c5d964e79
     digest=71688aec4727f67c2d8252c209ee322162f482a0e7d04958a50a6b790417ec0b
     archive=$(mktemp)
     trap 'rm -- "$archive"' EXIT
     curl -fsSL "https://codeload.github.com/lalitmee/browse.omarchy/tar.gz/$revision" -o "$archive"
     printf '%s  %s\n' "$digest" "$archive" | sha256sum --check

     extension_dir="${XDG_DATA_HOME:-$HOME/.local/share}/browse.omarchy/tab-bridge/$revision"
     mkdir -p -- "$(dirname -- "$extension_dir")"
     mkdir -- "$extension_dir"
     tar -xzf "$archive" -C "$extension_dir" --strip-components=2 "browse.omarchy-$revision/extension"
     printf '%s\n' "$extension_dir"
   )
   ```

2. Install the native messaging host manifests from the installed plugin:

   ```bash
   "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/lalitmee.browse/bin/browse" tabs setup
   ```

3. Open `brave://extensions`, `vivaldi://extensions`, or `chrome://extensions` in the browser you want to connect. Enable **Developer mode**, click **Load unpacked**, and select the directory printed in step 1. The extension's public key gives it the ID `oaioheaiemcjmndoefminonblmnnbghn`, which matches the native host allowlist.

## Configuration & Storage

All files follow XDG directories (legacy `~/.config/browse/` is never read or modified):

- **Config:** `${XDG_CONFIG_HOME:-~/.config}/omarchy/browse/config.json`
- **Global Bookmarks:** `${XDG_CONFIG_HOME:-~/.config}/omarchy/browse/bookmarks.json`
- **Frecency State:** `${XDG_STATE_HOME:-~/.local/state}/omarchy/browse/state.json`

### `config.json`

```json
{
  "version": 1,
  "onboardingCompleted": true,
  "defaultBrowser": "system",
  "syncBrowsers": {
    "brave": false,
    "vivaldi": false,
    "google-chrome": false,
    "chromium": false,
    "firefox": false,
    "zen": false
  },
  "deduplicateUrls": true,
  "windowSize": "standard",
  "fontSize": "standard",
  "liveInputSuggestions": true,
  "externalBookmarkFiles": [],
  "maxResults": 100
}
```

- `defaultBrowser`: `"system"` delegates to `omarchy-launch-browser`, or specify an installed browser ID (e.g., `"brave"`, `"firefox"`, `"vivaldi"`). Launch precedence: session `^B` override > bookmark `browser` > `config.defaultBrowser`.
- `deduplicateUrls`: When `true`, duplicate URLs resolve with priority `Global > External > Synced Browsers`.
- `windowSize`: Overlay card preset — `"compact"` (`760×520`), `"standard"` (`920×620`), or `"large"` (`1080×720`).
- `fontSize`: Plugin-local typography scale preset — `"compact"` (`0.9×`), `"standard"` (`1.0×`), `"large"` (`1.15×`), or `"xlarge"` (`1.3×`).

### `bookmarks.json`

```json
{
  "version": 1,
  "bookmarks": [
    {
      "title": "Gmail: From sender",
      "url": "https://mail.google.com/mail/u/0/#search/from%3A{input}",
      "prompt": "Sender email address or domain",
      "browser": "default",
      "alias": "gf",
      "tags": ["mail", "search"]
    }
  ]
}
```

- Only `http://` and `https://` URLs are accepted for bookmarks, launching, and clipboard copy.
- Both `{input}` and `%s` placeholders are supported and URL-encoded via `encodeURIComponent` when launching.

## Testing

Run the full validation and test suite:

```bash
bash tests/run_all.sh
```
