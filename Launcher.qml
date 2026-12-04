import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "services" as Services
import "ui" as Ui

Item {
  id: root
  visible: false

  // Injected by omarchy-shell when the plugin is loaded.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  readonly property string pluginId: (root.manifest && root.manifest.id) || "lalitmee.browse"

  property bool opened: false

  Services.BrowseStore {
    id: browseStore
  }

  Services.BrowserSync {
    id: browserSync
    config: browseStore.config
  }

  Component.onCompleted: {
    browserSync.discover()
  }

  function _parsePayload(payloadJson) {
    if (payloadJson && typeof payloadJson === "object") {
      return payloadJson
    }
    var raw = String(payloadJson || "").trim()
    if (raw === "") {
      return ({})
    }
    try {
      let parsed = JSON.parse(raw)
      return (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
    } catch (_e) {
      return ({})
    }
  }

  function open(payloadJson) {
    var payload = root._parsePayload(payloadJson)
    launcherWindow.prepareOpen(payload)
    root.opened = true
  }

  function close() {
    if (!root.opened) return
    root.opened = false
    launcherWindow.prepareClose()
  }

  function showWithPayload(payloadJson) {
    var payload = payloadJson || "{}"
    if (root.shell && root.shell.summon(root.pluginId, payload)) return
    root.open(payload)
  }

  function show() {
    if (root.opened) return
    root.showWithPayload("{}")
  }

  function hide() {
    if (!root.opened) return
    if (root.shell && root.shell.hide(root.pluginId)) {
      root.close()
      return
    }
    root.close()
  }

  function toggle() {
    if (root.opened) root.hide()
    else root.show()
  }

  function toggleNewBookmark() {
    if (root.opened) {
      if (launcherWindow.isCreatingBookmark()) root.hide()
      else launcherWindow.openCreateBookmark()
      return
    }
    root.showWithPayload(JSON.stringify({ view: "editor" }))
  }

  function toggleTabs() {
    if (root.opened) {
      if (launcherWindow.isTabsView()) root.hide()
      else launcherWindow.openTabsView()
      return
    }
    root.showWithPayload(JSON.stringify({ view: "tabs" }))
  }

  Ui.LauncherWindow {
    id: launcherWindow
    shown: root.opened
    store: browseStore
    sync: browserSync
    onDismissRequested: root.hide()
  }

  GlobalShortcut {
    appid: "browse"
    name: "toggle"
    description: "Toggle browse.omarchy"
    onPressed: root.toggle()
  }

  GlobalShortcut {
    appid: "browse"
    name: "new-bookmark"
    description: "Toggle New Bookmark in browse.omarchy"
    onPressed: root.toggleNewBookmark()
  }

  GlobalShortcut {
    appid: "browse"
    name: "tabs"
    description: "Toggle Browser Tabs in browse.omarchy"
    onPressed: root.toggleTabs()
  }

  IpcHandler {
    target: "browse"

    function toggle(): string {
      root.toggle()
      return root.opened ? "shown" : "hidden"
    }

    function newBookmark(): string {
      root.toggleNewBookmark()
      return root.opened ? "shown" : "hidden"
    }

    function tabs(): string {
      root.toggleTabs()
      return root.opened ? "shown" : "hidden"
    }

    function show(): string {
      root.show()
      return "shown"
    }

    function hide(): string {
      root.hide()
      return "hidden"
    }

    function search(query: string): string {
      var payload = JSON.stringify({ query: String(query || "") })
      root.showWithPayload(payload)
      return "shown"
    }

    function openSettings(): string {
      var payload = JSON.stringify({ view: "settings" })
      root.showWithPayload(payload)
      return "shown"
    }

    function reload(): string {
      browseStore.reloadAll()
      browserSync.discover()
      browserSync.refreshSync()
      return "ok"
    }

    function ping(): string {
      return "ok"
    }
  }
}
