import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../core/Schema.js" as Schema
import "../core/Bookmarks.js" as Bookmarks
import "../core/Frecency.js" as Frecency
import "../core/Ranker.js" as Ranker
import "../core/ViewState.js" as ViewState

PanelWindow {
  id: window

  property var store: null
  property var sync: null
  property bool shown: false

  signal dismissRequested()

  property bool mapped: false
  property var pinnedScreen: null
  readonly property bool usingHyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")

  function focusedScreen() {
    var monitor = window.usingHyprland ? Hyprland.focusedMonitor : null
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) {
      if (monitor && screens[i].name === monitor.name) {
        return screens[i]
      }
    }
    var pinnedValid = window.pinnedScreen && screens.indexOf(window.pinnedScreen) >= 0
    return (pinnedValid ? window.pinnedScreen : null) || (screens.length ? screens[0] : null)
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      var pinnedMissing = !!window.pinnedScreen && Quickshell.screens.indexOf(window.pinnedScreen) < 0
      if (!window.shown && window.mapped && (!window.pinnedScreen || pinnedMissing)) {
        window.mapped = false
        window.pinnedScreen = null
      } else if (window.shown && pinnedMissing) {
        window.mapped = false
        window.pinnedScreen = null
        Qt.callLater(function() {
          if (window.shown) {
            window.pinnedScreen = window.focusedScreen()
            window.mapped = true
          }
        })
      } else if (pinnedMissing) {
        window.pinnedScreen = null
      }
    }
  }

  readonly property var targetMonitor: {
    if (!window.usingHyprland) return null
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      if (window.screen && monitors[i].name === window.screen.name) {
        return monitors[i]
      }
    }
    return null
  }

  readonly property bool contentReady: window.shown
    && !!window.screen
    && (!window.usingHyprland || !!window.targetMonitor)
    && window.width === window.screen.width
    && window.height === window.screen.height
    && (!window.usingHyprland
        || Math.round(window.devicePixelRatio * 120) === Math.round(Math.max(1, window.targetMonitor.scale) * 120))
  property bool contentRevealed: false

  onContentReadyChanged: {
    window.contentRevealed = false
    if (window.contentReady) {
      Qt.callLater(function() {
        if (window.contentReady) {
          window.contentRevealed = true
        }
      })
    }
  }

  onDevicePixelRatioChanged: {
    if (window.shown && window.usingHyprland) {
      Hyprland.refreshMonitors()
    }
  }

  visible: window.mapped
  screen: window.pinnedScreen
  mask: window.shown ? null : noInput
  Region { id: noInput }

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: window.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  Binding {
    target: window.contentItem
    property: "opacity"
    value: window.shown ? (window.usingHyprland ? (window.contentRevealed ? 1 : 0) : 1) : 0
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("../i18n")
  }

  readonly property var borderSpec: Border.surfaceSpec(
    "menu",
    "border",
    Commons.Color.menu.border,
    Math.max(1, Style.space(2))
  )

  property bool glassy: false
  readonly property color cardBackground: window.glassy
    ? Qt.rgba(
        Commons.Color.menu.background.r,
        Commons.Color.menu.background.g,
        Commons.Color.menu.background.b,
        Math.min(Commons.Color.menu.background.a, 0.65)
      )
    : Commons.Color.menu.background

  FileView {
    id: glassToggle
    path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/toggles/hypr/window-glassy.lua"
    blockLoading: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: window.glassy = true
    onLoadFailed: window.glassy = false
  }

  readonly property string windowSizeSetting: String(window.currentConfig.windowSize || "standard")
  readonly property int targetWidthPx: window.windowSizeSetting === "compact" ? 760 : (window.windowSizeSetting === "large" ? 1080 : 920)
  readonly property int targetHeightPx: window.windowSizeSetting === "compact" ? 520 : (window.windowSizeSetting === "large" ? 720 : 620)
  readonly property int cardWidth: Math.min(Style.space(window.targetWidthPx), Math.max(Style.space(320), window.width - Style.space(48)))
  readonly property int cardHeight: Math.min(Style.space(window.targetHeightPx), Math.max(Style.space(280), window.height - Style.gapsOut * 2))
  readonly property string fontSizeSetting: String(window.currentConfig.fontSize || "standard")
  readonly property real fontScale: window.fontSizeSetting === "compact"
    ? 0.9
    : (window.fontSizeSetting === "large" ? 1.15 : (window.fontSizeSetting === "xlarge" ? 1.3 : 1.0))
  readonly property var fontTokens: ({
    caption: Math.max(8, Math.round(Style.font.caption * window.fontScale)),
    body: Math.max(8, Math.round(Style.font.body * window.fontScale)),
    subtitle: Math.max(8, Math.round(Style.font.subtitle * window.fontScale)),
    title: Math.max(8, Math.round(Style.font.title * window.fontScale)),
    heading: Math.max(8, Math.round(Style.font.heading * window.fontScale))
  })

  property var viewState: ViewState.createState()
  readonly property string activeView: window.viewState.view
  readonly property bool actionPanelOpen: window.viewState.actionPanelOpen
  readonly property bool confirmDeleteOpen: window.viewState.confirmDeleteOpen
  readonly property var confirmTarget: window.viewState.confirmTarget
  readonly property var promptEntry: window.viewState.promptEntry
  readonly property bool promptPrivate: window.viewState.promptPrivate
  readonly property string sessionBrowserOverride: window.viewState.sessionBrowserOverride
  readonly property string sourceFilter: window.viewState.sourceFilter

  property var mergedEntries: []
  property var sourceOptionsList: [
    { id: "all", label: "All", count: 0 },
    { id: "global", label: "Global", count: 0 }
  ]
  property var displayRows: []
  property int totalMatched: 0
  property int selectedRowIndex: -1
  property var promptDisplayRows: []
  property int promptSelectedRowIndex: -1
  readonly property var selectedPromptRow: (
    window.promptSelectedRowIndex >= 0
    && window.promptSelectedRowIndex < window.promptDisplayRows.length
    && window.promptDisplayRows[window.promptSelectedRowIndex]
    && !window.promptDisplayRows[window.promptSelectedRowIndex].isSection
      ? window.promptDisplayRows[window.promptSelectedRowIndex]
      : null
  )
  readonly property var selectedEntry: (
    window.selectedRowIndex >= 0
    && window.selectedRowIndex < window.displayRows.length
    && window.displayRows[window.selectedRowIndex]
    && !window.displayRows[window.selectedRowIndex].isSection
  ) ? window.displayRows[window.selectedRowIndex].entry : null

  property string statusNotice: ""
  property bool statusNoticeIsError: false
  property bool promptEmptyPulse: false
  property bool pointerMovedRecently: false
  property real _lastPointerX: -1
  property real _lastPointerY: -1
  property bool _syncingInputText: false

  readonly property var currentConfig: (window.store && window.store.config)
    ? window.store.config
    : Schema.normalizeConfig({})

  readonly property var sessionBrowserOptions: ViewState.buildSessionBrowserOptions(
    window.sync ? window.sync.openers : []
  )

  readonly property string activeSourceLabel: {
    if (window.sourceFilter === "all") {
      return strings.t("search.sourceAll", "All")
    }
    if (window.sourceFilter === "global") {
      return strings.t("search.sourceGlobal", "Global")
    }
    var opts = window.sourceOptionsList
    for (var i = 0; i < opts.length; i++) {
      if (opts[i] && opts[i].id === window.sourceFilter) {
        return String(opts[i].label || opts[i].id)
      }
    }
    return window.sourceFilter
  }

  function browserDisplayName(browserId) {
    var bid = String(browserId || "").trim()
    if (bid === "" || bid === "default") {
      return strings.t("search.browserDefault", "Default")
    }
    var list = window.sync && Array.isArray(window.sync.openers) ? window.sync.openers : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === bid) {
        if (bid === "system") {
          return "System"
        }
        return String(list[i].name || bid)
      }
    }
    return bid === "system" ? "System" : bid
  }

  readonly property string activeBrowserLabel: browserDisplayName(window.sessionBrowserOverride)

  readonly property string effectivePromptBrowserId: ViewState.resolveLaunchBrowser(
    window.sessionBrowserOverride,
    window.promptEntry ? window.promptEntry.browser : "default",
    window.currentConfig.defaultBrowser
  )

  readonly property string effectivePromptBrowserLabel: {
    if (window.sessionBrowserOverride !== "default") {
      return window.browserDisplayName(window.sessionBrowserOverride)
    }
    if (window.promptEntry && window.promptEntry.browser && window.promptEntry.browser !== "default") {
      return window.browserDisplayName(window.promptEntry.browser)
    }
    return window.browserDisplayName(window.currentConfig.defaultBrowser)
  }

  readonly property string promptExpandedUrl: {
    if (window.activeView !== "prompt" || !window.promptEntry) {
      return ""
    }
    var expanded = Schema.expandUrlTemplate(window.promptEntry.url, window.viewState.promptQuery)
    return expanded || ""
  }

  readonly property string errorBannerText: {
    if (!window.store) return ""
    var parts = []
    if (typeof window.store.configError === "string" && window.store.configError !== "") {
      parts.push(window.store.configError)
    }
    if (typeof window.store.bookmarksError === "string" && window.store.bookmarksError !== "") {
      parts.push(window.store.bookmarksError)
    }
    if (typeof window.store.writeError === "string" && window.store.writeError !== "") {
      parts.push(window.store.writeError)
    }
    return parts.join(" · ")
  }

  readonly property var currentActions: buildActionsForSelection()

  Timer {
    id: noticeTimer
    interval: 2600
    repeat: false
    onTriggered: {
      window.statusNotice = ""
      window.statusNoticeIsError = false
    }
  }

  Timer {
    id: pulseTimer
    interval: 900
    repeat: false
    onTriggered: window.promptEmptyPulse = false
  }

  Timer {
    id: suggestDebounceTimer
    interval: 250
    repeat: false
    onTriggered: {
      if (window.activeView !== "prompt" || !window.promptEntry || !window.sync) return
      if (window.currentConfig.liveInputSuggestions === false) return
      window.sync.suggest(window.promptEntry.url, window.viewState.promptQuery)
    }
  }

  function showNotice(message, isError) {
    window.statusNotice = String(message || "")
    window.statusNoticeIsError = Boolean(isError)
    if (window.statusNotice !== "") {
      noticeTimer.restart()
    } else {
      noticeTimer.stop()
    }
  }

  function _updateState(nextState) {
    window.viewState = nextState
    window._syncOmniboxFromState()
  }

  function _syncOmniboxFromState() {
    if (!omniboxInput) return
    var targetText = window.activeView === "prompt"
      ? window.viewState.promptQuery
      : window.viewState.query
    if (omniboxInput.text !== targetText) {
      window._syncingInputText = true
      omniboxInput.text = targetText
      omniboxInput.cursorPosition = targetText.length
      window._syncingInputText = false
    }
  }

  function focusSearchInput() {
    Qt.callLater(function() {
      if (!window.shown) return
      if (window.activeView === "search" || window.activeView === "prompt" || window.activeView === "tabs") {
        omniboxInput.forceActiveFocus()
        omniboxInput.cursorPosition = omniboxInput.text.length
      } else if (window.activeView === "editor") {
        quicklinkForm.focusDefault()
      } else if (window.activeView === "settings") {
        settingsView.focusDefault()
      } else if (window.activeView === "onboarding") {
        onboardingView.focusDefault()
      }
    })
  }

  function isCreatingBookmark() {
    return window.activeView === "editor" && window.viewState.editorMode === "create"
  }

  function openCreateBookmark() {
    window.openNewBookmarkForm()
  }

  function isTabsView() {
    return window.activeView === "tabs"
  }

  readonly property bool offerTabSetup: window.activeView === "tabs" && window.sync !== null
    && !window.sync.tabsLoading && window.sync.connectedTabBrowsers.length === 0 && window.displayRows.length === 0

  readonly property bool hasConnectedTabBrowser: !!window.sync && window.sync.connectedTabBrowsers.length > 0

  function openTabSetup() {
    if (window.activeView !== "tabs" || !(window.offerTabSetup || window.hasConnectedTabBrowser)) return
    var next = ViewState.cloneState(window.viewState)
    next.view = "tabSetup"
    window._updateState(next)
    tabSetup.open()
  }

  function openTabsView() {
    window._updateState(ViewState.openTabs(window.viewState))
    if (window.sync) window.sync.fetchTabs()
    window.rebuildTabRows(false)
    window.focusSearchInput()
  }

  function toggleTabsMode() {
    var next = ViewState.toggleTabs(window.viewState)
    window._updateState(next)
    if (next.view === "tabs") {
      if (window.sync) window.sync.fetchTabs()
      window.rebuildTabRows(false)
    } else {
      window.rebuildEntries(false)
    }
    window.focusSearchInput()
  }

  function prepareOpen(payload) {
    var p = (payload && typeof payload === "object") ? payload : ({})
    var needsOnb = Boolean(window.store && window.store.needsOnboarding)
    var next = ViewState.onShow(window.viewState, {
      needsOnboarding: needsOnb,
      query: typeof p.query === "string" ? p.query : "",
      initialView: typeof p.view === "string" ? p.view : ""
    })
    window.statusNotice = ""
    window.statusNoticeIsError = false
    window.promptEmptyPulse = false
    window._updateState(next)
    window.rebuildEntries(false)

    if (next.view === "onboarding") {
      onboardingView.open(
        window.sync ? window.sync.openers : [],
        window.sync ? window.sync.bookmarkSources : []
      )
    } else if (next.view === "editor") {
      quicklinkForm.loadForCreate()
    } else if (next.view === "tabs") {
      if (window.sync) window.sync.fetchTabs()
      window.rebuildTabRows(false)
    }
    window.focusSearchInput()
  }

  function prepareClose() {
    suggestDebounceTimer.stop()
    if (window.sync) window.sync.clearSuggestions()
    window._updateState(ViewState.onHide(window.viewState))
    window.promptDisplayRows = []
    window.promptSelectedRowIndex = -1
    window.statusNotice = ""
    window.promptEmptyPulse = false
    actionPanel.reset()
  }

  onShownChanged: {
    if (window.shown) {
      var target = window.focusedScreen()
      if (window.mapped && !window.backingWindowVisible) {
        window.mapped = false
      }
      if (target !== window.pinnedScreen) {
        window.pinnedScreen = target
      }
      window.mapped = true
      if (window.usingHyprland) {
        Hyprland.refreshMonitors()
      }
      glassToggle.reload()
      window.focusSearchInput()
    } else {
      window.prepareClose()
    }
  }

  Connections {
    target: window.store
    function onStoreChanged() {
      if (window.store && window.store.needsOnboarding && window.shown && window.activeView === "search" && window.viewState.query === "") {
        var next = ViewState.onShow(window.viewState, { needsOnboarding: true })
        window._updateState(next)
        onboardingView.open(
          window.sync ? window.sync.openers : [],
          window.sync ? window.sync.bookmarkSources : []
        )
      }
      window.rebuildEntries(true)
    }
  }

  Connections {
    target: window.sync
    function onBrowserBookmarksChanged() { window.rebuildEntries(true) }
    function onExternalBookmarksChanged() { window.rebuildEntries(true) }
    function onOpenTabsChanged() {
      if (window.activeView === "tabs") {
        window.rebuildTabRows(true)
      }
    }
    function onSuggestResultsChanged() {
      if (window.activeView === "prompt") {
        window.rebuildPromptRows(true)
      }
    }
    function onSuggestingChanged() {
      if (window.activeView === "prompt") {
        window.rebuildPromptRows(true)
      }
    }
    function onLaunchBlocked(_url, reason) {
      window.showNotice(reason || strings.t("notice.invalidUrl", "Blocked invalid or unsupported URL scheme"), true)
    }
  }

  function rebuildEntries(preserveSelection) {
    var cfg = window.currentConfig
    var globals = (window.store && Array.isArray(window.store.globalBookmarks))
      ? window.store.globalBookmarks
      : []
    var ext = (window.sync && Array.isArray(window.sync.externalBookmarks))
      ? window.sync.externalBookmarks
      : []
    var browsers = (window.sync && Array.isArray(window.sync.browserBookmarks))
      ? window.sync.browserBookmarks
      : []

    var merged = Bookmarks.mergeBookmarks({
      globalBookmarks: globals,
      externalBookmarks: ext,
      browserBookmarks: browsers,
      deduplicateUrls: cfg.deduplicateUrls !== false
    }, { Schema: Schema })

    window.mergedEntries = merged
    var sources = Bookmarks.sourceOptions(merged)
    window.sourceOptionsList = sources

    var validFilter = false
    for (var s = 0; s < sources.length; s++) {
      if (sources[s] && sources[s].id === window.sourceFilter) {
        validFilter = true
        break
      }
    }
    if (!validFilter && window.sourceFilter !== "all") {
      var resetFilterState = ViewState.cloneState(window.viewState)
      resetFilterState.sourceFilter = "all"
      window.viewState = resetFilterState
    }

    var frecencyMap = (window.store && window.store.frecencyState && window.store.frecencyState.frecency)
      ? window.store.frecencyState.frecency
      : ({})
    var ranked = Ranker.rankBookmarks({
      entries: merged,
      query: window.viewState.query,
      sourceFilter: window.viewState.sourceFilter,
      frecencyMap: frecencyMap,
      nowMs: Date.now(),
      maxResults: cfg.maxResults
    }, { Frecency: Frecency })

    window.totalMatched = ranked.totalMatched

    var keepId = (preserveSelection && window.selectedEntry) ? window.selectedEntry.id : ""
    var rows = []
    var queryTrimmed = window.viewState.query.trim()

    if (queryTrimmed === "" && ranked.items.length > 0) {
      var templateItems = []
      var staticItems = []
      var browserGroupOrder = []
      var browserGroups = ({})

      for (var i = 0; i < ranked.items.length; i++) {
        var item = ranked.items[i]
        if (item.sourceKind === "global" && item.parameterized) {
          templateItems.push(item)
        } else if (item.sourceKind === "browser" && window.sourceFilter === "all") {
          var sid = item.sourceId || "browser"
          if (!browserGroups[sid]) {
            browserGroups[sid] = {
              label: item.sourceLabel || sid,
              items: []
            }
            browserGroupOrder.push(sid)
          }
          browserGroups[sid].items.push(item)
        } else {
          staticItems.push(item)
        }
      }

      if (templateItems.length > 0) {
        rows.push({
          isSection: true,
          title: strings.t("search.sectionTemplates", "Global Templates"),
          entry: null,
          shortcutNumber: 0
        })
        for (var t = 0; t < templateItems.length; t++) {
          rows.push({ isSection: false, title: templateItems[t].title, entry: templateItems[t], shortcutNumber: 0 })
        }
      }

      if (staticItems.length > 0) {
        rows.push({
          isSection: true,
          title: strings.t("search.sectionBookmarks", "Bookmarks"),
          entry: null,
          shortcutNumber: 0
        })
        for (var b = 0; b < staticItems.length; b++) {
          rows.push({ isSection: false, title: staticItems[b].title, entry: staticItems[b], shortcutNumber: 0 })
        }
      }

      for (var g = 0; g < browserGroupOrder.length; g++) {
        var group = browserGroups[browserGroupOrder[g]]
        rows.push({
          isSection: true,
          title: group.label,
          entry: null,
          shortcutNumber: 0
        })
        for (var k = 0; k < group.items.length; k++) {
          rows.push({ isSection: false, title: group.items[k].title, entry: group.items[k], shortcutNumber: 0 })
        }
      }
    } else {
      for (var r = 0; r < ranked.items.length; r++) {
        rows.push({ isSection: false, title: ranked.items[r].title, entry: ranked.items[r], shortcutNumber: 0 })
      }
    }

    var shortcut = 1
    var keepRowIdx = -1
    var firstSelectable = -1
    for (var rowIdx = 0; rowIdx < rows.length; rowIdx++) {
      if (rows[rowIdx].isSection) continue
      if (firstSelectable < 0) firstSelectable = rowIdx
      if (keepId !== "" && rows[rowIdx].entry && rows[rowIdx].entry.id === keepId) {
        keepRowIdx = rowIdx
      }
      if (shortcut <= 9) {
        rows[rowIdx].shortcutNumber = shortcut
        shortcut += 1
      }
    }

    window.pointerMovedRecently = false
    window.displayRows = rows
    window.selectedRowIndex = keepRowIdx >= 0 ? keepRowIdx : firstSelectable
    if (window.selectedRowIndex >= 0) {
      if (window.selectedRowIndex === firstSelectable) {
        resultsList.positionViewAtBeginning()
      } else {
        resultsList.positionViewAtIndex(window.selectedRowIndex, ListView.Contain)
      }
    }
  }

  function rebuildTabRows(preserveSelection) {
    var tabs = (window.sync && Array.isArray(window.sync.openTabs)) ? window.sync.openTabs : []
    var rawQuery = String(window.viewState.query || "").trim().toLowerCase()
    var tokens = rawQuery === "" ? [] : rawQuery.split(/\s+/)

    var keepId = (preserveSelection && window.selectedEntry) ? String(window.selectedEntry.id || "") : ""
    var matched = []
    for (var i = 0; i < tabs.length; i++) {
      var t = tabs[i]
      if (!t) continue
      var title = String(t.title || t.url || "Untitled Tab")
      var url = String(t.url || "")
      var bname = String(t.browserName || t.browserId || "Browser")
      if (tokens.length > 0) {
        var hay = (title + " " + url + " " + bname).toLowerCase()
        var ok = true
        for (var k = 0; k < tokens.length; k++) {
          if (hay.indexOf(tokens[k]) === -1) {
            ok = false
            break
          }
        }
        if (!ok) continue
      }
      var badgeParts = [bname]
      if (t.active) badgeParts.push("Active")
      if (t.incognito) badgeParts.push("Private")
      matched.push({
        id: "tab:" + String(t.pid || 0) + ":" + String(t.windowId || 0) + ":" + String(t.tabId || 0),
        kind: "tab",
        pid: Number(t.pid || 0),
        tabId: Number(t.tabId || 0),
        windowId: Number(t.windowId || 0),
        browserId: String(t.browserId || ""),
        browserName: bname,
        title: title,
        url: url,
        active: Boolean(t.active),
        windowFocused: Boolean(t.windowFocused),
        incognito: Boolean(t.incognito),
        favIconUrl: String(t.favIconUrl || ""),
        sourceKind: "tab",
        sourceLabel: badgeParts.join(" · "),
        parameterized: false,
        alias: ""
      })
    }

    window.totalMatched = matched.length
    var rows = []
    var keepRowIdx = -1
    var firstSelectable = matched.length > 0 ? 0 : -1
    for (var r = 0; r < matched.length; r++) {
      if (keepId !== "" && matched[r].id === keepId) {
        keepRowIdx = r
      }
      rows.push({
        isSection: false,
        title: matched[r].title,
        entry: matched[r],
        shortcutNumber: r < 9 ? (r + 1) : 0
      })
    }

    window.pointerMovedRecently = false
    window.displayRows = rows
    window.selectedRowIndex = keepRowIdx >= 0 ? keepRowIdx : firstSelectable
    if (window.selectedRowIndex >= 0) {
      if (window.selectedRowIndex === firstSelectable) {
        resultsList.positionViewAtBeginning()
      } else {
        resultsList.positionViewAtIndex(window.selectedRowIndex, ListView.Contain)
      }
    }
  }

  function nextSelectableIndex(fromIndex, delta) {
    var rows = window.displayRows
    if (!rows || rows.length === 0) return -1
    var step = delta < 0 ? -1 : 1
    var total = rows.length
    var start = fromIndex
    if (start < 0 || start >= total) {
      start = step > 0 ? -1 : total
    }
    for (var offset = 1; offset <= total; offset++) {
      var idx = (start + step * offset + total * 2) % total
      if (rows[idx] && !rows[idx].isSection) {
        return idx
      }
    }
    return -1
  }

  function moveSelection(delta) {
    window.pointerMovedRecently = false
    var steps = Math.abs(delta)
    var dir = delta < 0 ? -1 : 1
    var target = window.selectedRowIndex
    for (var i = 0; i < steps; i++) {
      var next = window.nextSelectableIndex(target, dir)
      if (next < 0) break
      target = next
    }
    if (target >= 0) {
      window.selectedRowIndex = target
      if (target === window.nthSelectableIndex(1)) {
        resultsList.positionViewAtBeginning()
      } else {
        resultsList.positionViewAtIndex(target, ListView.Contain)
      }
    }
  }

  function nthSelectableIndex(n) {
    if (n < 1) return -1
    var seen = 0
    for (var i = 0; i < window.displayRows.length; i++) {
      var r = window.displayRows[i]
      if (!r || r.isSection) continue
      seen += 1
      if (seen === n) return i
    }
    return -1
  }

  function cycleSourceFilter(delta) {
    var nextId = ViewState.cycleOption(window.sourceFilter, window.sourceOptionsList, delta)
    var nextState = ViewState.cloneState(window.viewState)
    nextState.sourceFilter = nextId || "all"
    window.viewState = nextState
    window.rebuildEntries(false)
  }

  function cycleSessionBrowser(delta) {
    var nextId = ViewState.cycleOption(window.sessionBrowserOverride, window.sessionBrowserOptions, delta)
    var nextState = ViewState.cloneState(window.viewState)
    nextState.sessionBrowserOverride = nextId || "default"
    window.viewState = nextState
  }

  function rebuildPromptRows(preserveSelection) {
    var entry = window.promptEntry
    if (!entry) {
      window.promptDisplayRows = []
      window.promptSelectedRowIndex = -1
      return
    }

    var keepKey = ""
    if (preserveSelection && window.selectedPromptRow && window.selectedPromptRow.entry) {
      keepKey = String(window.selectedPromptRow.entry.id || "")
    }

    var q = String(window.viewState.promptQuery || "").trim()
    var rows = []
    var primaryUrl = q !== "" ? Schema.expandUrlTemplate(entry.url, q) : ""
    rows.push({
      isSection: false,
      title: q !== ""
        ? (String(entry.title || "Search") + " \u2014 \"" + q + "\"")
        : String(entry.title || ""),
      entry: {
        id: "__prompt_primary__",
        title: q !== ""
          ? (String(entry.title || "Search") + " \u2014 \"" + q + "\"")
          : String(entry.title || ""),
        url: primaryUrl || String(entry.url || ""),
        sourceLabel: strings.t("prompt.searchBadge", "Search"),
        sourceKind: "global",
        parameterized: q === "",
        alias: "",
        directUrl: primaryUrl || "",
        queryInput: q
      },
      shortcutNumber: 0
    })

    // Live debounced results from provider API
    var suggestions = (window.sync && Array.isArray(window.sync.suggestResults))
      ? window.sync.suggestResults
      : []
    var isFetching = Boolean(window.sync && window.sync.suggesting)
    if (suggestions.length > 0 || isFetching) {
      rows.push({
        isSection: true,
        title: isFetching && suggestions.length === 0
          ? strings.t("prompt.fetching", "Fetching live results\u2026")
          : strings.t("prompt.liveResults", "Live Results"),
        entry: null,
        shortcutNumber: 0
      })
      for (var s = 0; s < suggestions.length; s++) {
        var item = suggestions[s]
        if (!item || !item.url) continue
        rows.push({
          isSection: false,
          title: String(item.title || ""),
          entry: {
            id: "__suggest__" + s + "__" + String(item.url),
            title: String(item.title || ""),
            url: String(item.subtitle || item.url),
            sourceLabel: String(item.badge || "Live"),
            sourceKind: "external",
            parameterized: false,
            alias: "",
            directUrl: String(item.url),
            queryInput: String(item.query || q)
          },
          shortcutNumber: 0
        })
      }
    }

    // Recent query history for this template
    var historyMap = (window.store && window.store.frecencyState && window.store.frecencyState.promptHistory)
      ? window.store.frecencyState.promptHistory
      : ({})
    var rawHist = Array.isArray(historyMap[entry.url]) ? historyMap[entry.url] : []
    var qLower = q.toLowerCase()
    var matchedHist = []
    for (var h = 0; h < rawHist.length; h++) {
      var hq = String(rawHist[h] || "").trim()
      if (hq === "" || hq === q) continue
      if (qLower === "" || hq.toLowerCase().indexOf(qLower) !== -1) {
        matchedHist.push(hq)
      }
    }
    if (matchedHist.length > 0) {
      rows.push({
        isSection: true,
        title: strings.t("prompt.recentQueries", "Recent Queries"),
        entry: null,
        shortcutNumber: 0
      })
      for (var m = 0; m < matchedHist.length; m++) {
        var histQuery = matchedHist[m]
        var histExpanded = Schema.expandUrlTemplate(entry.url, histQuery)
        if (!histExpanded) continue
        rows.push({
          isSection: false,
          title: histQuery,
          entry: {
            id: "__hist__" + histQuery,
            title: histQuery,
            url: histExpanded,
            sourceLabel: strings.t("prompt.recentBadge", "Recent"),
            sourceKind: "global",
            parameterized: false,
            alias: "",
            directUrl: histExpanded,
            queryInput: histQuery
          },
          shortcutNumber: 0
        })
      }
    }

    var shortcut = 1
    var keepIdx = -1
    var firstIdx = -1
    for (var idx = 0; idx < rows.length; idx++) {
      if (rows[idx].isSection) continue
      if (firstIdx < 0) firstIdx = idx
      if (keepKey !== "" && rows[idx].entry && rows[idx].entry.id === keepKey) {
        keepIdx = idx
      }
      if (shortcut <= 9) {
        rows[idx].shortcutNumber = shortcut
        shortcut += 1
      }
    }

    window.promptDisplayRows = rows
    window.promptSelectedRowIndex = keepIdx >= 0 ? keepIdx : firstIdx
    if (window.promptSelectedRowIndex >= 0) {
      if (window.promptSelectedRowIndex === firstIdx) {
        promptResultsList.positionViewAtBeginning()
      } else {
        promptResultsList.positionViewAtIndex(window.promptSelectedRowIndex, ListView.Contain)
      }
    }
  }

  function nextPromptSelectableIndex(fromIndex, delta) {
    var rows = window.promptDisplayRows
    if (!rows || rows.length === 0) return -1
    var step = delta < 0 ? -1 : 1
    var total = rows.length
    var start = fromIndex
    if (start < 0 || start >= total) start = step > 0 ? -1 : total
    for (var offset = 1; offset <= total; offset++) {
      var idx = (start + step * offset + total * 2) % total
      if (rows[idx] && !rows[idx].isSection) return idx
    }
    return -1
  }

  function movePromptSelection(delta) {
    var steps = Math.abs(delta)
    var dir = delta < 0 ? -1 : 1
    var target = window.promptSelectedRowIndex
    for (var i = 0; i < steps; i++) {
      var next = window.nextPromptSelectableIndex(target, dir)
      if (next < 0) break
      target = next
    }
    if (target >= 0) {
      window.promptSelectedRowIndex = target
      if (target === window.nthPromptSelectableIndex(1)) {
        promptResultsList.positionViewAtBeginning()
      } else {
        promptResultsList.positionViewAtIndex(target, ListView.Contain)
      }
    }
  }

  function nthPromptSelectableIndex(n) {
    if (n < 1) return -1
    var seen = 0
    for (var i = 0; i < window.promptDisplayRows.length; i++) {
      var r = window.promptDisplayRows[i]
      if (!r || r.isSection) continue
      seen += 1
      if (seen === n) return i
    }
    return -1
  }

  function activatePromptRow(rowObj, isPrivate) {
    if (!window.promptEntry) return false
    var pEntry = rowObj && rowObj.entry ? rowObj.entry : null
    if (!pEntry || !pEntry.directUrl) {
      window.promptEmptyPulse = true
      pulseTimer.restart()
      return false
    }
    var targetUrl = String(pEntry.directUrl)
    if (!Schema.isSafeHttpUrl(targetUrl)) {
      window.showNotice(strings.t("notice.invalidUrl", "Blocked invalid or unsupported URL scheme"), true)
      return false
    }
    var targetBrowser = ViewState.resolveLaunchBrowser(
      window.sessionBrowserOverride,
      window.promptEntry.browser,
      window.currentConfig.defaultBrowser
    )
    if (window.promptEntry.container && (isPrivate || targetBrowser !== "brave")) {
      window.showNotice("Container bookmarks must open in Brave without incognito or browser override.", true)
      return false
    }
    if (window.store) {
      window.store.recordLaunch(window.promptEntry.url, String(pEntry.queryInput || window.viewState.promptQuery || ""))
    }
    if (window.sync && window.sync.launchUrl(targetUrl, targetBrowser, Boolean(isPrivate), window.promptEntry.container)) {
      window.dismissRequested()
      return true
    }
    window.showNotice(strings.t("notice.invalidUrl", "Blocked invalid or unsupported URL scheme"), true)
    return false
  }

  function launchEntry(entry, rawInput, isPrivate) {
    if (!entry) return false
    var expanded = Schema.expandUrlTemplate(entry.url, rawInput)
    if (!expanded) {
      if (entry.parameterized) {
        window.promptEmptyPulse = true
        pulseTimer.restart()
        return false
      }
      window.showNotice(strings.t("notice.invalidUrl", "Blocked invalid or unsupported URL scheme"), true)
      return false
    }

    var targetBrowser = ViewState.resolveLaunchBrowser(
      window.sessionBrowserOverride,
      entry.browser,
      window.currentConfig.defaultBrowser
    )

    if (entry.container && (isPrivate || targetBrowser !== "brave")) {
      window.showNotice("Container bookmarks must open in Brave without incognito or browser override.", true)
      return false
    }
    if (window.store) {
      window.store.recordLaunch(entry.url, entry.parameterized ? String(rawInput || "") : "")
    }
    if (window.sync && window.sync.launchUrl(expanded, targetBrowser, Boolean(isPrivate), entry.container)) {
      window.dismissRequested()
      return true
    }
    window.showNotice(strings.t("notice.invalidUrl", "Blocked invalid or unsupported URL scheme"), true)
    return false
  }

  function activateEntry(entry, isPrivate) {
    if (!entry) return
    if (entry.kind === "tab") {
      if (window.sync && window.sync.focusTab(entry)) {
        window.dismissRequested()
      }
      return
    }
    if (entry.parameterized) {
      suggestDebounceTimer.stop()
      if (window.sync) window.sync.clearSuggestions()
      window.promptEmptyPulse = false
      window._updateState(ViewState.enterPrompt(window.viewState, entry, Boolean(isPrivate)))
      window.rebuildPromptRows(false)
      window.focusSearchInput()
      return
    }
    window.launchEntry(entry, "", Boolean(isPrivate))
  }

  function copyEntryUrl(entry, rawInput) {
    if (!entry) return
    var candidateUrl = entry.parameterized && typeof rawInput === "string" && rawInput.trim() !== ""
      ? Schema.expandUrlTemplate(entry.url, rawInput)
      : entry.url
    if (!Schema.isSafeHttpUrl(candidateUrl)) {
      window.showNotice(strings.t("notice.invalidUrl", "Blocked invalid or unsupported URL scheme"), true)
      return
    }
    Quickshell.execDetached(["wl-copy", candidateUrl.trim()])
    window.showNotice(strings.t("notice.copiedUrl", "URL copied to clipboard"), false)
  }

  function openNewBookmarkForm() {
    window._updateState(ViewState.openEditor(window.viewState, "create", -1, null))
    quicklinkForm.loadForCreate()
    window.focusSearchInput()
  }

  function openEditForEntry(entry) {
    if (!entry) return
    if (entry.container) {
      window.showNotice("Edit container bookmarks in their source file.", true)
      return
    }
    if (entry.sourceKind === "global" && entry.globalIndex >= 0) {
      window._updateState(ViewState.openEditor(window.viewState, "edit", entry.globalIndex, entry))
      quicklinkForm.loadForEdit(entry.globalIndex, entry)
    } else {
      window._updateState(ViewState.openEditor(window.viewState, "pin", -1, entry))
      quicklinkForm.loadForPinCopy(entry)
    }
    window.focusSearchInput()
  }

  function requestDeleteEntry(entry) {
    if (!entry || entry.sourceKind !== "global" || entry.globalIndex < 0) {
      return
    }
    window._updateState(ViewState.openConfirmDelete(window.viewState, entry))
    window.focusSearchInput()
  }

  function confirmDeleteSelected() {
    var target = window.confirmTarget
    if (!target || target.globalIndex < 0 || !window.store) {
      window._updateState(ViewState.closeConfirmDelete(window.viewState))
      window.focusSearchInput()
      return
    }
    var res = window.store.deleteGlobalBookmark(target.globalIndex)
    window._updateState(ViewState.closeConfirmDelete(window.viewState))
    if (res && res.ok) {
      window.showNotice(strings.t("notice.deletedBookmark", "Bookmark deleted"), false)
      window.rebuildEntries(false)
    } else if (res && res.error) {
      window.showNotice(res.error, true)
    }
    window.focusSearchInput()
  }

  function openSettingsView() {
    window._updateState(ViewState.openSettings(window.viewState))
    window.focusSearchInput()
  }

  function openRawInEditor(explicitTarget) {
    var res = ViewState.openRawInEditor(window.viewState, explicitTarget, {
      hide: function() { window.dismissRequested() },
      openInEditor: function(target) {
        if (window.store) {
          window.store.openInEditor(target)
        }
      }
    })
    window._updateState(res.state)
  }

  function refreshAllSync() {
    if (window.store) window.store.reloadAll()
    if (window.sync) window.sync.refreshSync()
    window.showNotice(strings.t("notice.refreshedSync", "Browser bookmarks refreshed"), false)
  }

  function handleEscape() {
    if (window.activeView === "tabSetup") {
      window.openTabsView()
      return
    }
    var res = ViewState.unwindEscape(window.viewState)
    if (res.effect === "closeActionPanel") {
      actionPanel.reset()
      window._updateState(res.state)
      window.focusSearchInput()
      return
    }
    if (res.effect === "closeConfirmDelete") {
      window._updateState(res.state)
      window.focusSearchInput()
      return
    }
    if (res.effect === "popPrompt" || res.effect === "popEditor" || res.effect === "popSettings") {
      suggestDebounceTimer.stop()
      if (res.effect === "popPrompt" && window.sync) {
        window.sync.clearSuggestions()
      }
      window.promptEmptyPulse = false
      window._updateState(res.state)
      window.focusSearchInput()
      return
    }
    if (res.effect === "skipOnboarding") {
      if (window.store) {
        window.store.skipOnboarding()
      }
      window._updateState(res.state)
      window.rebuildEntries(false)
      window.focusSearchInput()
      return
    }
    if (res.effect === "popOnboarding") {
      window._updateState(res.state)
      window.focusSearchInput()
      return
    }
    window._updateState(res.state)
    window.dismissRequested()
  }

  function toggleActionPanel() {
    if (window.activeView !== "search") return
    if (window.actionPanelOpen) {
      actionPanel.reset()
      window._updateState(ViewState.closeActionPanel(window.viewState))
    } else {
      actionPanel.reset()
      window._updateState(ViewState.openActionPanel(window.viewState))
    }
  }

  function buildActionsForSelection() {
    var entry = window.selectedEntry
    var list = []

    if (entry) {
      list.push({
        id: "open",
        title: entry.parameterized
          ? strings.t("actions.openPrompt", "Enter Query")
          : strings.t("actions.open", "Open"),
        shortcut: "↵",
        section: "primary",
        icon: "↗",
        enabled: true
      })
      list.push({
        id: "openPrivate",
        title: strings.t("actions.openPrivate", "Open in Incognito"),
        shortcut: "⇧↵",
        section: "primary",
        icon: "◐",
        enabled: true
      })
    }

    list.push({
      id: "switchBrowser",
      title: strings.t("actions.switchBrowser", "Switch Browser…"),
      shortcut: "^B",
      section: "primary",
      icon: "⇄",
      enabled: true
    })

    if (entry) {
      list.push({
        id: "copyUrl",
        title: strings.t("actions.copyUrl", "Copy URL"),
        shortcut: "^Y",
        section: "primary",
        icon: "⎘",
        enabled: true
      })
      var isGlobal = entry.sourceKind === "global" && entry.globalIndex >= 0
      list.push({
        id: isGlobal ? "edit" : "pinCopy",
        title: isGlobal
          ? strings.t("actions.edit", "Edit Bookmark")
          : strings.t("actions.pinCopy", "Pin Copy to Global"),
        shortcut: "^E",
        section: "manage",
        icon: "✎",
        enabled: true
      })
    }

    list.push({
      id: "new",
      title: strings.t("actions.new", "New Bookmark"),
      shortcut: "^N",
      section: "manage",
      icon: "+",
      enabled: true
    })

    list.push({
      id: "editRaw",
      title: strings.t("actions.editRaw", "Edit Raw JSON in Editor"),
      shortcut: "^O",
      section: "manage",
      icon: "{}",
      enabled: true
    })

    list.push({
      id: "settings",
      title: strings.t("actions.settings", "Settings"),
      shortcut: "^,",
      section: "system",
      icon: "⚙",
      enabled: true
    })

    if (entry && entry.sourceKind === "global" && entry.globalIndex >= 0) {
      list.push({
        id: "delete",
        title: strings.t("actions.delete", "Delete Bookmark"),
        shortcut: "^X",
        section: "danger",
        icon: "✕",
        destructive: true,
        enabled: true
      })
    }

    return list
  }

  function triggerAction(actionId) {
    actionPanel.reset()
    window._updateState(ViewState.closeActionPanel(window.viewState))
    var entry = window.selectedEntry

    if (actionId === "open") {
      window.activateEntry(entry, false)
    } else if (actionId === "openPrivate") {
      window.activateEntry(entry, true)
    } else if (actionId === "switchBrowser") {
      window.cycleSessionBrowser(1)
    } else if (actionId === "copyUrl") {
      window.copyEntryUrl(entry, "")
    } else if (actionId === "edit" || actionId === "pinCopy") {
      window.openEditForEntry(entry)
    } else if (actionId === "new") {
      window.openNewBookmarkForm()
    } else if (actionId === "editRaw") {
      window.openRawInEditor("bookmarks")
    } else if (actionId === "settings") {
      window.openSettingsView()
    } else if (actionId === "delete") {
      window.requestDeleteEntry(entry)
    }
    window.focusSearchInput()
  }

  function handleOmniboxKey(event) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var alt = (event.modifiers & Qt.AltModifier) !== 0
    var meta = (event.modifiers & Qt.MetaModifier) !== 0
    var key = event.key
    var enter = key === Qt.Key_Return || key === Qt.Key_Enter

    if (window.actionPanelOpen) {
      return actionPanel.handleKey(event)
    }
    if (window.confirmDeleteOpen) {
      confirmBar.handleKey(event)
      return true
    }
    if (key === Qt.Key_Escape) {
      window.handleEscape()
      return true
    }

    if (window.activeView === "prompt") {
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_B) {
        window.cycleSessionBrowser(1)
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_Y) {
        var copyTarget = (window.selectedPromptRow && window.selectedPromptRow.entry && window.selectedPromptRow.entry.directUrl)
          ? window.selectedPromptRow.entry.directUrl
          : ""
        if (copyTarget !== "") {
          window.copyEntryUrl({ url: copyTarget, parameterized: false }, "")
        } else {
          window.copyEntryUrl(window.promptEntry, window.viewState.promptQuery)
        }
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_O) {
        window.openRawInEditor("bookmarks")
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_U) {
        var clearedPrompt = ViewState.cloneState(window.viewState)
        clearedPrompt.promptQuery = ""
        window._updateState(clearedPrompt)
        suggestDebounceTimer.stop()
        if (window.sync) window.sync.clearSuggestions()
        window.rebuildPromptRows(false)
        return true
      }
      if (key === Qt.Key_Up || (ctrl && !alt && !shift && !meta && key === Qt.Key_P)) {
        window.movePromptSelection(-1)
        return true
      }
      if (key === Qt.Key_Down || (ctrl && !alt && !shift && !meta && key === Qt.Key_J)) {
        window.movePromptSelection(1)
        return true
      }
      if (key === Qt.Key_PageUp) {
        window.movePromptSelection(-6)
        return true
      }
      if (key === Qt.Key_PageDown) {
        window.movePromptSelection(6)
        return true
      }
      if (alt && !ctrl && !meta && key >= Qt.Key_1 && key <= Qt.Key_9) {
        var pNth = window.nthPromptSelectableIndex(key - Qt.Key_0)
        if (pNth >= 0 && window.promptDisplayRows[pNth]) {
          window.promptSelectedRowIndex = pNth
          promptResultsList.positionViewAtIndex(pNth, ListView.Contain)
          window.activatePromptRow(window.promptDisplayRows[pNth], shift || window.promptPrivate)
        }
        return true
      }
      if (enter && !ctrl && !alt && !meta) {
        var usePrivate = shift || window.promptPrivate
        if (window.selectedPromptRow) {
          window.activatePromptRow(window.selectedPromptRow, usePrivate)
        } else {
          window.launchEntry(window.promptEntry, window.viewState.promptQuery, usePrivate)
        }
        return true
      }
      return false
    }

    if (window.activeView === "tabs") {
      if (window.hasConnectedTabBrowser && ctrl && !alt && !shift && !meta && key === Qt.Key_B) {
        window.openTabSetup()
        return true
      }
      if (window.offerTabSetup && enter && event.modifiers === Qt.NoModifier) {
        window.openTabSetup()
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_T) {
        window.toggleTabsMode()
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_R) {
        if (window.sync) window.sync.fetchTabs()
        window.showNotice(strings.t("tabs.refreshed", "Tabs refreshed"), false)
        return true
      }
      if (ctrl && !alt && !shift && !meta && (key === Qt.Key_W || key === Qt.Key_X)) {
        if (window.selectedEntry && window.selectedEntry.kind === "tab" && window.sync) {
          window.sync.closeTab(window.selectedEntry)
          Qt.callLater(function() { if (window.sync) window.sync.fetchTabs() })
        }
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_Y) {
        window.copyEntryUrl(window.selectedEntry, "")
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_U) {
        var clearedTabs = ViewState.cloneState(window.viewState)
        clearedTabs.query = ""
        window._updateState(clearedTabs)
        window.rebuildTabRows(false)
        return true
      }
      if (ctrl && !alt && !shift && !meta && key === Qt.Key_Comma) {
        window.openSettingsView()
        return true
      }
      if (key === Qt.Key_Up || (ctrl && !alt && !shift && !meta && key === Qt.Key_P)) {
        window.moveSelection(-1)
        return true
      }
      if (key === Qt.Key_Down || (ctrl && !alt && !shift && !meta && key === Qt.Key_J)) {
        window.moveSelection(1)
        return true
      }
      if (key === Qt.Key_PageUp) {
        window.moveSelection(-6)
        return true
      }
      if (key === Qt.Key_PageDown) {
        window.moveSelection(6)
        return true
      }
      if (alt && !ctrl && !meta && key >= Qt.Key_1 && key <= Qt.Key_9) {
        var nthTabIdx = window.nthSelectableIndex(key - Qt.Key_0)
        if (nthTabIdx >= 0 && window.displayRows[nthTabIdx] && window.displayRows[nthTabIdx].entry) {
          window.selectedRowIndex = nthTabIdx
          resultsList.positionViewAtIndex(nthTabIdx, ListView.Contain)
          window.activateEntry(window.displayRows[nthTabIdx].entry, false)
        }
        return true
      }
      if (enter && !ctrl && !alt && !meta) {
        window.activateEntry(window.selectedEntry, false)
        return true
      }
      return false
    }

    if (window.activeView !== "search") {
      return false
    }

    if (ctrl && !alt && !shift && !meta && key === Qt.Key_T) {
      window.toggleTabsMode()
      return true
    }

    if (ctrl && !alt && !shift && !meta && key === Qt.Key_K) {
      window.toggleActionPanel()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_S) {
      window.cycleSourceFilter(1)
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_B) {
      window.cycleSessionBrowser(1)
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_N) {
      window.openNewBookmarkForm()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_E) {
      window.openEditForEntry(window.selectedEntry)
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_X) {
      window.requestDeleteEntry(window.selectedEntry)
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_O) {
      window.openRawInEditor("bookmarks")
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_Comma) {
      window.openSettingsView()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_R) {
      window.refreshAllSync()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_Y) {
      window.copyEntryUrl(window.selectedEntry, "")
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_U) {
      var clearedSearch = ViewState.cloneState(window.viewState)
      clearedSearch.query = ""
      window._updateState(clearedSearch)
      window.rebuildEntries(false)
      return true
    }

    if (key === Qt.Key_Up || (ctrl && !alt && !shift && !meta && key === Qt.Key_P)) {
      window.moveSelection(-1)
      return true
    }
    if (key === Qt.Key_Down || (ctrl && !alt && !shift && !meta && key === Qt.Key_J)) {
      window.moveSelection(1)
      return true
    }
    if (key === Qt.Key_PageUp) {
      window.moveSelection(-6)
      return true
    }
    if (key === Qt.Key_PageDown) {
      window.moveSelection(6)
      return true
    }

    if (alt && !ctrl && !meta && key >= Qt.Key_1 && key <= Qt.Key_9) {
      var nthIdx = window.nthSelectableIndex(key - Qt.Key_0)
      if (nthIdx >= 0 && window.displayRows[nthIdx] && window.displayRows[nthIdx].entry) {
        window.selectedRowIndex = nthIdx
        resultsList.positionViewAtIndex(nthIdx, ListView.Contain)
        window.activateEntry(window.displayRows[nthIdx].entry, shift)
      }
      return true
    }

    if (key === Qt.Key_Tab && !ctrl && !alt && !meta) {
      if (window.selectedEntry && window.selectedEntry.parameterized) {
        window.activateEntry(window.selectedEntry, false)
      }
      return true
    }

    if (enter && !ctrl && !alt && !meta) {
      window.activateEntry(window.selectedEntry, shift)
      return true
    }

    return false
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.menu.scrim
  }

  MouseArea {
    anchors.fill: parent
    onClicked: window.dismissRequested()
  }

  BorderSurface {
    id: card
    width: window.cardWidth
    height: window.cardHeight
    radius: Style.cornerRadius
    anchors.centerIn: parent
    color: window.cardBackground
    borderSpec: window.borderSpec
    clip: true

    MouseArea {
      anchors.fill: parent
      onClicked: {
        if (window.actionPanelOpen) {
          actionPanel.reset()
          window._updateState(ViewState.closeActionPanel(window.viewState))
        }
        if (window.activeView === "search" || window.activeView === "prompt") {
          window.focusSearchInput()
        }
      }
    }

    // Search & Stage-2 Prompt View
    Item {
      id: searchContainer
      anchors.fill: parent
      anchors.topMargin: card.borderTop
      anchors.bottomMargin: card.borderBottom
      anchors.leftMargin: card.borderLeft
      anchors.rightMargin: card.borderRight
      visible: window.activeView === "search" || window.activeView === "prompt" || window.activeView === "tabs"

      Item {
        id: headerBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: Style.space(Math.round(54 * Math.max(1, window.fontScale)))

        Row {
          id: headerLeft
          anchors.left: parent.left
          anchors.leftMargin: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Image {
            visible: window.activeView === "search"
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(22)
            height: Style.space(22)
            source: Qt.resolvedUrl("../assets/logo.png")
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
          }

          Rectangle {
            id: tabsModePill
            visible: window.activeView === "tabs"
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(26)
            width: tabsModeLabel.implicitWidth + Style.space(16)
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.accent, 0.18)
            border.width: Math.max(1, Style.space(1))
            border.color: Util.alpha(Commons.Color.accent, 0.5)

            PlainText {
              id: tabsModeLabel
              anchors.centerIn: parent
              text: "Tabs"
              color: Commons.Color.accent
              font.family: Style.font.menuFamily
              font.pixelSize: window.fontTokens.caption
              font.weight: Font.DemiBold
            }
          }

          Rectangle {
            id: promptTitlePill
            visible: window.activeView === "prompt" && Boolean(window.promptEntry)
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(26)
            width: Math.min(Style.space(220), promptTitleLabel.implicitWidth + Style.space(16))
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.accent, 0.18)
            border.width: Math.max(1, Style.space(1))
            border.color: Util.alpha(Commons.Color.accent, 0.5)

            PlainText {
              id: promptTitleLabel
              anchors.centerIn: parent
              width: parent.width - Style.space(12)
              horizontalAlignment: Text.AlignHCenter
              text: window.promptEntry ? String(window.promptEntry.title || "") : ""
              color: Commons.Color.accent
              font.family: Style.font.menuFamily
              font.pixelSize: window.fontTokens.caption
              font.weight: Font.DemiBold
            }
          }
        }

        Row {
          id: headerRightPills
          anchors.right: parent.right
          anchors.rightMargin: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Controls.Button {
            visible: window.activeView === "tabs" && window.hasConnectedTabBrowser
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("tabs.connectAnother", "Connect another browser (Ctrl+B)")
            font.pixelSize: window.fontTokens.caption
            onClicked: window.openTabSetup()
          }

          Rectangle {
            id: sourcePill
            visible: window.activeView === "search"
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(26)
            width: sourcePillLabel.implicitWidth + Style.space(14)
            radius: Style.cornerRadius
            color: window.sourceFilter !== "all"
              ? Util.alpha(Commons.Color.accent, 0.16)
              : Util.alpha(Commons.Color.menu.text, sourcePillMouse.containsMouse ? 0.12 : 0.06)
            border.width: Math.max(1, Style.space(1))
            border.color: window.sourceFilter !== "all"
              ? Util.alpha(Commons.Color.accent, 0.45)
              : Util.alpha(Commons.Color.menu.text, 0.18)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(150)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.easeOut
              }
            }

            PlainText {
              id: sourcePillLabel
              anchors.centerIn: parent
              text: strings.t("search.sourceLabel", "Source: %1").replace("%1", window.activeSourceLabel)
              color: window.sourceFilter !== "all" ? Commons.Color.accent : Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: window.fontTokens.caption
              font.weight: window.sourceFilter !== "all" ? Font.DemiBold : Font.Normal
            }

            MouseArea {
              id: sourcePillMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                window.cycleSourceFilter(1)
                window.focusSearchInput()
              }
            }
          }

          Rectangle {
            id: browserPill
            visible: window.activeView === "search" || window.activeView === "prompt"
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(26)
            width: Math.min(Style.space(180), browserPillLabel.implicitWidth + Style.space(14))
            radius: Style.cornerRadius
            color: (window.sessionBrowserOverride !== "default" || window.activeView === "prompt")
              ? Util.alpha(Commons.Color.accent, 0.16)
              : Util.alpha(Commons.Color.menu.text, browserPillMouse.containsMouse ? 0.12 : 0.06)
            border.width: Math.max(1, Style.space(1))
            border.color: window.sessionBrowserOverride !== "default"
              ? Util.alpha(Commons.Color.accent, 0.55)
              : Util.alpha(Commons.Color.menu.text, 0.18)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(150)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.easeOut
              }
            }

            PlainText {
              id: browserPillLabel
              anchors.centerIn: parent
              width: Math.min(implicitWidth, parent.width - Style.space(10))
              text: window.activeView === "prompt"
                ? strings.t("prompt.browserPill", "in %1").replace("%1", window.effectivePromptBrowserLabel)
                : strings.t("search.browserLabel", "Browser: %1").replace("%1", window.activeBrowserLabel)
              color: window.sessionBrowserOverride !== "default" ? Commons.Color.accent : Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: window.fontTokens.caption
              font.weight: window.sessionBrowserOverride !== "default" ? Font.DemiBold : Font.Normal
            }

            MouseArea {
              id: browserPillMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                window.cycleSessionBrowser(1)
                window.focusSearchInput()
              }
            }
          }

          Rectangle {
            id: promptBackPill
            visible: window.activeView === "prompt"
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(26)
            width: promptBackLabel.implicitWidth + Style.space(14)
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.menu.text, promptBackMouse.containsMouse ? 0.14 : 0.06)
            border.width: Math.max(1, Style.space(1))
            border.color: Util.alpha(Commons.Color.menu.text, 0.2)

            PlainText {
              id: promptBackLabel
              anchors.centerIn: parent
              text: strings.t("prompt.backHint", "Esc Back")
              color: Commons.Color.menu.text
              opacity: 0.8
              font.family: Style.font.menuFamily
              font.pixelSize: window.fontTokens.caption
            }

            MouseArea {
              id: promptBackMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: window.handleEscape()
            }
          }
        }

        Item {
          id: omniboxField
          anchors.left: headerLeft.right
          anchors.leftMargin: Style.space(10)
          anchors.right: headerRightPills.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(34)

          PlainText {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: omniboxInput.text.length === 0
            text: window.activeView === "prompt"
              ? ((window.promptEntry && window.promptEntry.prompt)
                  ? String(window.promptEntry.prompt)
                  : strings.t("prompt.defaultPlaceholder", "Enter query…"))
              : (window.activeView === "tabs"
                  ? strings.t("tabs.placeholder", "Filter open browser tabs…")
                  : strings.t("search.placeholder", "Filter bookmarks or type query…"))
            color: Commons.Color.menu.text
            opacity: 0.45
            font.family: Style.font.menuFamily
            font.pixelSize: window.fontTokens.title
          }

          TextInput {
            id: omniboxInput
            anchors.fill: parent
            verticalAlignment: TextInput.AlignVCenter
            color: Commons.Color.menu.text
            selectionColor: Util.alpha(Commons.Color.accent, 0.35)
            selectedTextColor: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: window.fontTokens.title
            clip: true
            selectByMouse: true
            focus: true
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: function(event) {
              if (window.handleOmniboxKey(event)) {
                event.accepted = true
              }
            }
            onTextChanged: {
              if (window._syncingInputText) return
              if (window.activeView === "prompt") {
                var nextPrompt = ViewState.cloneState(window.viewState)
                nextPrompt.promptQuery = omniboxInput.text
                window.viewState = nextPrompt
                if (window.promptEmptyPulse && omniboxInput.text.trim() !== "") {
                  window.promptEmptyPulse = false
                }
                if (omniboxInput.text.trim().length >= 2 && window.currentConfig.liveInputSuggestions !== false) {
                  suggestDebounceTimer.restart()
                } else {
                  suggestDebounceTimer.stop()
                  if (window.sync) window.sync.clearSuggestions()
                }
                window.rebuildPromptRows(false)
              } else if (window.activeView === "search") {
                var nextSearch = ViewState.cloneState(window.viewState)
                nextSearch.query = omniboxInput.text
                window.viewState = nextSearch
                window.rebuildEntries(false)
              } else if (window.activeView === "tabs") {
                var nextTabs = ViewState.cloneState(window.viewState)
                nextTabs.query = omniboxInput.text
                window.viewState = nextTabs
                window.rebuildTabRows(false)
              }
            }
          }
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: Style.spacing.hairline
          color: Util.alpha(Commons.Color.menu.text, 0.14)
        }
      }

      // Live URL Preview Strip in Stage 2 Prompt Mode
      Rectangle {
        id: promptPreviewStrip
        visible: window.activeView === "prompt"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: headerBar.bottom
        height: visible ? Style.space(36) : 0
        color: window.promptEmptyPulse
          ? Util.alpha(Commons.Color.urgent, 0.14)
          : Util.alpha(Commons.Color.menu.text, 0.04)
        opacity: visible ? 1.0 : 0.0

        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(150)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.easeOut
          }
        }

        Behavior on color {
          ColorAnimation {
            duration: Style.duration(150)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.easeOut
          }
        }

        PlainText {
          id: previewPrefix
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          text: window.promptExpandedUrl !== ""
            ? strings.t("prompt.previewLabel", "Opens:")
            : strings.t("prompt.emptyHint", "Type a query to launch")
          color: window.promptEmptyPulse
            ? Commons.Color.urgent
            : (window.promptExpandedUrl !== "" ? Commons.Color.accent : Commons.Color.menu.text)
          opacity: window.promptExpandedUrl !== "" || window.promptEmptyPulse ? 0.95 : 0.65
          font.family: Style.font.menuFamily
          font.pixelSize: window.fontTokens.caption
          font.weight: Font.DemiBold
        }

        PlainText {
          anchors.left: previewPrefix.right
          anchors.leftMargin: Style.space(8)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          text: window.promptExpandedUrl !== ""
            ? window.promptExpandedUrl
            : (window.promptEntry ? String(window.promptEntry.url || "") : "")
          color: Commons.Color.menu.text
          opacity: window.promptExpandedUrl !== "" ? 0.9 : 0.45
          font.family: Style.font.family
          font.pixelSize: window.fontTokens.caption
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: Style.spacing.hairline
          color: Util.alpha(Commons.Color.menu.text, 0.12)
        }
      }

      // Corrupt Config / Bookmarks / Write Error Strip
      Rectangle {
        id: errorBanner
        visible: window.errorBannerText !== "" && window.activeView === "search"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: headerBar.bottom
        height: visible ? Math.max(Style.space(32), errorBannerTextLabel.implicitHeight + Style.space(10)) : 0
        color: Util.alpha(Commons.Color.urgent, 0.16)

        PlainText {
          id: errorBannerTextLabel
          anchors.left: parent.left
          anchors.leftMargin: Style.space(14)
          anchors.right: errorFixHint.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: window.errorBannerText
          color: Commons.Color.urgent
          font.family: Style.font.menuFamily
          font.pixelSize: window.fontTokens.caption
        }

        PlainText {
          id: errorFixHint
          anchors.right: parent.right
          anchors.rightMargin: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          text: "^O"
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: window.fontTokens.caption
          font.weight: Font.DemiBold
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: Style.spacing.hairline
          color: Util.alpha(Commons.Color.urgent, 0.35)
        }
      }

      // Main Body Area
      Item {
        id: searchBody
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: errorBanner.visible
          ? errorBanner.bottom
          : (promptPreviewStrip.visible ? promptPreviewStrip.bottom : headerBar.bottom)
        anchors.bottom: confirmBar.visible ? confirmBar.top : footerBar.top
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        anchors.bottomMargin: confirmBar.visible ? Style.space(6) : 0

        ListView {
          id: resultsList
          visible: (window.activeView === "search" || window.activeView === "tabs") && window.displayRows.length > 0
          anchors.fill: parent
          anchors.topMargin: Style.space(4)
          anchors.bottomMargin: Style.space(4)
          clip: true
          model: window.displayRows
          boundsBehavior: Flickable.StopAtBounds

          HoverHandler {
            onPointChanged: {
              var p = point.position
              if (Math.abs(p.x - window._lastPointerX) > 1 || Math.abs(p.y - window._lastPointerY) > 1) {
                window._lastPointerX = p.x
                window._lastPointerY = p.y
                window.pointerMovedRecently = true
              }
            }
          }

          delegate: Item {
            id: rowDelegate
            required property var modelData
            required property int index

            width: resultsList.width
            height: resultRow.height

            ResultRow {
              id: resultRow
              width: rowDelegate.width
              fontTokens: window.fontTokens
              fontScale: window.fontScale
              index: rowDelegate.index
              entry: rowDelegate.modelData ? rowDelegate.modelData.entry : null
              title: rowDelegate.modelData
                ? (rowDelegate.modelData.isSection
                    ? String(rowDelegate.modelData.title || "")
                    : (rowDelegate.modelData.entry ? String(rowDelegate.modelData.entry.title || "") : ""))
                : ""
              isSection: Boolean(rowDelegate.modelData && rowDelegate.modelData.isSection)
              selected: !isSection && rowDelegate.index === window.selectedRowIndex
              shortcutNumber: rowDelegate.modelData ? Number(rowDelegate.modelData.shortcutNumber || 0) : 0
              onHovered: function(idx) {
                if (window.actionPanelOpen || window.confirmDeleteOpen) return
                if (!window.pointerMovedRecently) return
                if (idx >= 0 && idx < window.displayRows.length && !window.displayRows[idx].isSection) {
                  window.selectedRowIndex = idx
                }
              }
              onClicked: function(idx) {
                if (window.actionPanelOpen) {
                  actionPanel.reset()
                  window._updateState(ViewState.closeActionPanel(window.viewState))
                  window.focusSearchInput()
                  return
                }
                if (window.confirmDeleteOpen) {
                  window.focusSearchInput()
                  return
                }
                if (idx >= 0 && idx < window.displayRows.length && !window.displayRows[idx].isSection) {
                  window.selectedRowIndex = idx
                  window.activateEntry(window.displayRows[idx].entry, false)
                }
              }
            }
          }
        }

        // Empty Search / Tabs State
        Column {
          visible: (window.activeView === "search" || window.activeView === "tabs") && window.displayRows.length === 0
          anchors.centerIn: parent
          width: Math.min(parent.width - Style.space(40), Style.space(480))
          spacing: Style.space(6)

          PlainText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: window.activeView === "tabs"
              ? (window.offerTabSetup ? strings.t("tabs.disconnected", "No browser connected") : strings.t("tabs.emptyTitle", "No matching open tabs"))
              : strings.t("search.emptyTitle", "No matching bookmarks")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: window.fontTokens.title
            font.weight: Font.Medium
          }

          PlainText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: window.activeView === "tabs"
              ? ((window.sync && Array.isArray(window.sync.connectedTabBrowsers) && window.sync.connectedTabBrowsers.length > 0)
                  ? strings.t("tabs.emptyFiltered", "No open tabs match your filter.")
                  : strings.t("tabs.connectHelp", "Connect a browser to search its open tabs."))
              : strings.t("search.emptySubtitle", "Try another search or press ^N to create a bookmark.")
            color: Commons.Color.menu.text
            opacity: 0.6
            font.family: Style.font.menuFamily
            font.pixelSize: window.fontTokens.body
          }
          Controls.Button {
            visible: window.offerTabSetup
            anchors.horizontalCenter: parent.horizontalCenter
            text: strings.t("tabs.connectAction", "Connect browsers (Enter)")
            font.pixelSize: window.fontTokens.body
            onClicked: window.openTabSetup()
          }
        }

        // Stage 2 Prompt Live Results & Recent Queries
        ListView {
          id: promptResultsList
          visible: window.activeView === "prompt" && Boolean(window.promptEntry)
          anchors.fill: parent
          anchors.margins: Style.space(6)
          clip: true
          spacing: Style.space(2)
          boundsBehavior: Flickable.StopAtBounds
          model: window.promptDisplayRows

          delegate: Item {
            id: promptRowDelegate
            required property var modelData
            required property int index

            width: promptResultsList.width
            height: promptResultRow.height

            ResultRow {
              id: promptResultRow
              width: promptRowDelegate.width
              fontTokens: window.fontTokens
              fontScale: window.fontScale
              index: promptRowDelegate.index
              entry: promptRowDelegate.modelData ? promptRowDelegate.modelData.entry : null
              title: promptRowDelegate.modelData
                ? (promptRowDelegate.modelData.isSection
                    ? String(promptRowDelegate.modelData.title || "")
                    : (promptRowDelegate.modelData.entry ? String(promptRowDelegate.modelData.entry.title || "") : ""))
                : ""
              isSection: Boolean(promptRowDelegate.modelData && promptRowDelegate.modelData.isSection)
              selected: !isSection && promptRowDelegate.index === window.promptSelectedRowIndex
              shortcutNumber: promptRowDelegate.modelData ? Number(promptRowDelegate.modelData.shortcutNumber || 0) : 0
              onHovered: function(idx) {
                if (idx >= 0 && idx < window.promptDisplayRows.length && !window.promptDisplayRows[idx].isSection) {
                  window.promptSelectedRowIndex = idx
                }
              }
              onClicked: function(idx) {
                if (idx >= 0 && idx < window.promptDisplayRows.length && !window.promptDisplayRows[idx].isSection) {
                  window.promptSelectedRowIndex = idx
                  window.activatePromptRow(window.promptDisplayRows[idx], window.promptPrivate)
                }
              }
            }
          }
        }
      }

      // Inline Delete Confirmation (^X)
      ConfirmBar {
        id: confirmBar
        visible: window.confirmDeleteOpen && window.activeView === "search"
        z: 15
        fontTokens: window.fontTokens
        fontScale: window.fontScale
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footerBar.top
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(12)
        anchors.bottomMargin: Style.space(8)
        confirmText: window.confirmTarget
          ? strings.t("confirm.deleteTitle", "Delete \"%1\" from global bookmarks?").replace("%1", String(window.confirmTarget.title || ""))
          : ""
        acceptLabel: strings.t("confirm.deleteConfirm", "↵ Delete")
        cancelLabel: strings.t("confirm.deleteCancel", "Esc Cancel")
        onAccepted: window.confirmDeleteSelected()
        onCancelled: {
          window._updateState(ViewState.closeConfirmDelete(window.viewState))
          window.focusSearchInput()
        }
      }

      // Footer Bar
      Rectangle {
        id: footerBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Style.space(Math.round(38 * Math.max(1, window.fontScale)))
        color: Util.alpha(Commons.Color.menu.text, 0.04)

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: Style.spacing.hairline
          color: Util.alpha(Commons.Color.menu.text, 0.12)
        }

        PlainText {
          id: footerLeftText
          anchors.left: parent.left
          anchors.leftMargin: Style.space(14)
          anchors.right: footerRightHints.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          text: window.statusNotice !== ""
            ? window.statusNotice
            : (window.activeView === "prompt"
                ? (window.promptPrivate ? strings.t("actions.openPrivate", "Open in Incognito") : window.effectivePromptBrowserLabel)
                : (window.activeView === "tabs"
                    ? strings.tn("tabs.count", window.totalMatched, "%1 tabs").replace("%1", String(window.totalMatched))
                    : strings.tn("search.count", window.totalMatched, "%1 bookmarks").replace("%1", String(window.totalMatched))))
          color: window.statusNoticeIsError
            ? Commons.Color.urgent
            : (window.statusNotice !== "" ? Commons.Color.accent : Commons.Color.menu.text)
          opacity: window.statusNotice !== "" ? 0.95 : 0.6
          font.family: Style.font.menuFamily
          font.pixelSize: window.fontTokens.caption
        }

        Row {
          id: footerRightHints
          anchors.right: parent.right
          anchors.rightMargin: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: window.activeView === "prompt"
              ? [
                  strings.t("prompt.hintLaunch", "↵ Open"),
                  strings.t("prompt.hintPrivate", "⇧↵ Private"),
                  strings.t("prompt.hintBrowser", "^B Browser"),
                  strings.t("prompt.backHint", "Esc Back")
                ].join("  ·  ")
              : (window.activeView === "tabs"
                  ? [
                      strings.t("tabs.hintSwitch", "↵ Switch Tab"),
                      strings.t("tabs.hintBookmarks", "^T Bookmarks"),
                      strings.t("tabs.hintRefresh", "^R Refresh"),
                      strings.t("prompt.backHint", "Esc Back")
                    ].join("  ·  ")
                  : [
                      strings.t("search.hintOpen", "↵ Open / Prompt"),
                      strings.t("search.hintTabs", "^T Tabs"),
                      strings.t("search.hintSource", "^S Source"),
                      strings.t("search.hintBrowser", "^B Browser"),
                      strings.t("search.hintActions", "^K Actions"),
                      strings.t("search.hintNew", "^N New")
                    ].join("  ·  "))
            color: Commons.Color.menu.text
            opacity: 0.6
            font.family: Style.font.menuFamily
            font.pixelSize: window.fontTokens.caption
          }
        }
      }

      // ^K Contextual Action Panel
      ActionPanel {
        id: actionPanel
        visible: window.actionPanelOpen && window.activeView === "search"
        z: 20
        fontTokens: window.fontTokens
        fontScale: window.fontScale
        anchors.right: parent.right
        anchors.rightMargin: Style.space(12)
        anchors.bottom: footerBar.top
        anchors.bottomMargin: Style.space(8)
        actions: window.currentActions
        placeholder: strings.t("actions.filterPlaceholder", "Filter actions…")
        onActionTriggered: function(actionId) { window.triggerAction(actionId) }
        onClosed: {
          actionPanel.reset()
          window._updateState(ViewState.closeActionPanel(window.viewState))
          window.focusSearchInput()
        }
      }
    }

    // Pushed View: Quicklink Create / Edit / Pin Form (^N / ^E)
    QuicklinkForm {
      id: quicklinkForm
      visible: window.activeView === "editor"
      anchors.fill: parent
      anchors.topMargin: card.borderTop
      anchors.bottomMargin: card.borderBottom
      anchors.leftMargin: card.borderLeft
      anchors.rightMargin: card.borderRight
      openers: window.sync ? window.sync.openers : []
      translations: strings
      fontTokens: window.fontTokens
      fontScale: window.fontScale

      onSaved: function(index, entry) {
        if (!window.store) return
        var res = window.store.upsertGlobalBookmark(index, entry)
        if (!res || !res.ok) {
          quicklinkForm.setError(res && res.error ? res.error : "Failed to save bookmark.")
          return
        }
        window._updateState(ViewState.unwindEscape(window.viewState).state)
        window.rebuildEntries(false)
        window.showNotice(strings.t("notice.savedBookmark", "Bookmark saved"), false)
        window.focusSearchInput()
      }

      onEditRawRequested: window.openRawInEditor("bookmarks")

      onCancelled: window.handleEscape()
    }

    OnboardingView {
      id: tabSetup
      visible: window.activeView === "tabSetup"
      anchors.fill: onboardingView
      tabsOnly: true
      connectedBrowsers: window.sync ? window.sync.connectedTabBrowsers : []
      openers: window.sync ? window.sync.openers : []
      translations: strings
      fontTokens: window.fontTokens
      onCompleted: if (visible) window.openTabsView()
      onSkipped: window.openTabsView()
    }

    // Pushed View: First-Run Onboarding
    OnboardingView {
      id: onboardingView
      visible: window.activeView === "onboarding"
      anchors.fill: parent
      anchors.topMargin: card.borderTop
      anchors.bottomMargin: card.borderBottom
      anchors.leftMargin: card.borderLeft
      anchors.rightMargin: card.borderRight
      openers: window.sync ? window.sync.openers : []
      bookmarkSources: window.sync ? window.sync.bookmarkSources : []
      translations: strings
      fontTokens: window.fontTokens
      fontScale: window.fontScale

      onCompleted: function(result) {
        if (window.store) {
          window.store.completeOnboarding(result)
        }
        var next = ViewState.onShow(window.viewState, {
          needsOnboarding: false,
          query: ""
        })
        window._updateState(next)
        window.rebuildEntries(false)
        window.focusSearchInput()
      }

      onSkipped: window.handleEscape()
    }

    // Pushed View: Settings (^,)
    SettingsView {
      id: settingsView
      visible: window.activeView === "settings"
      anchors.fill: parent
      anchors.topMargin: card.borderTop
      anchors.bottomMargin: card.borderBottom
      anchors.leftMargin: card.borderLeft
      anchors.rightMargin: card.borderRight
      store: window.store
      sync: window.sync
      translations: strings
      fontTokens: window.fontTokens
      fontScale: window.fontScale

      onBackRequested: window.handleEscape()

      onRerunOnboardingRequested: {
        window._updateState(ViewState.openOnboarding(window.viewState, "settings"))
        onboardingView.open(
          window.sync ? window.sync.openers : [],
          window.sync ? window.sync.bookmarkSources : []
        )
        window.focusSearchInput()
      }

      onRefreshSyncRequested: window.refreshAllSync()

      onEditRawConfigRequested: window.openRawInEditor("config")
    }
  }
}
