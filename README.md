# browse.omarchy

<p align="left">
  <img src="assets/logo.png" alt="browse.omarchy logo" width="64" height="64" />
</p>

Global bookmark manager, parameterized web search launcher, and live browser tab switcher for Omarchy (`lalitmee.browse`).

`browse.omarchy` summons an instant, keyboard-first floating overlay inside `omarchy-shell` (`WlrLayershell.namespace: "omarchy-menu"`) with native Omarchy theme colors, fonts, borders, glassy transparency, reduced motion, and translation catalog support.

**Search your open tabs with Ctrl+T.** Install the [browse.omarchy Tab Bridge from the Chrome Web Store](https://chromewebstore.google.com/detail/browseomarchy-tab-bridge/mjamhggmckmeiglcdplfgpaaecggbjdf) and [connect it to the launcher](#browser-tabs-mode). Bookmark search and quicklinks work on their own.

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
bin/browse tabs setup --browser brave  # Register the Chrome Web Store extension in Brave
bin/browse edit             # Open bookmarks.json in omarchy-launch-editor
```

IPC target `browse` also exposes `toggle()`, `newBookmark()`, `tabs()`, `show()`, `hide()`, `search(query)`, `openSettings()`, `reload()`, and `ping()` via `omarchy-shell browse <method>`, plus `GlobalShortcut` names `toggle`, `new-bookmark`, and `tabs` under app ID `browse`.

## Browser Tabs Mode

Switch between **Bookmarks** and **Tabs** inside the launcher with `^T` (or bind `browse:tabs` directly, e.g. `SUPER + ALT + T` in `~/.config/hypr/bindings.lua`).

During first-run setup, choose the browsers you want under **Search your open tabs**, then select **Finish and open store pages**. Browse registers the local host and opens the extension listing in each selected browser. Approve installation in each profile you want to connect. Leave all browsers unchecked to skip tab setup.

To connect later, open **Tabs** with **Ctrl+T**. When no browser is connected, choose **Connect browsers** (or press **Enter**) to open the same browser picker. Once a browser is connected, choose **Connect another browser** (or press **Ctrl+B** in Tabs) to select additional browsers.

To connect Brave, Vivaldi, Google Chrome, or Chromium manually:

1. Register the local native messaging host for the published extension. Run this once after installing the Omarchy plugin:

   ```bash
   "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/lalitmee.browse/bin/browse" tabs setup --browser brave
   ```

   Use `--browser chrome`, `--browser brave`, `--browser vivaldi`, or `--browser chromium`; repeat the flag to select multiple browsers. Setup leaves identical manifests alone, refuses conflicting registrations, symlinked paths, or unsafe ownership and write permissions on the manifest or any parent directory, and does not touch unselected browsers. Inspect and back up a conflicting registration yourself before retrying.

2. Install [browse.omarchy Tab Bridge from the Chrome Web Store](https://chromewebstore.google.com/detail/browseomarchy-tab-bridge/mjamhggmckmeiglcdplfgpaaecggbjdf) in each browser profile whose tabs you want to search.
3. Open the launcher, press **Ctrl+T**, search by tab title or URL, and press **Enter** to switch to the selected tab.

The extension shares open-tab metadata with the launcher locally. [Privacy policy](PRIVACY.md)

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
- `deduplicateUrls`: When `true`, duplicate URLs resolve with priority `Global > External > Synced Browsers`. Named Brave containers are distinct destinations even for the same URL.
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

### Brave container bookmarks

Enable Containers in Brave, then create a persistent named container in its Default
profile. Add an entry like the following to an external bookmark file registered
in `externalBookmarkFiles`:

```json
{
  "title": "Example: Work",
  "url": "https://example.com/",
  "browser": "brave",
  "container": "Work",
  "alias": "example-work"
}
```

The launcher opens the URL in the exact named Brave container. The container must
exist, be unique, and be enabled in the Default browser profile. The launcher
refuses other browser or private-window overrides for named containers rather than
opening in an unintended session. Different containers may use the same URL;
edit the source bookmark file to change a container bookmark. Reload the launcher
after editing the external file. Containers isolate site sessions, not network
identity. Keep private account labels in a local, private bookmark source.

## Testing

Run the full validation and test suite:

```bash
bash tests/run_all.sh
```
