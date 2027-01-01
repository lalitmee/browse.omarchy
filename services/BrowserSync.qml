import QtQuick
import Quickshell
import Quickshell.Io
import "../core/Schema.js" as Schema
import "../core/Bookmarks.js" as Bookmarks

Item {
  id: sync
  visible: false

  readonly property string helperPath: decodeURIComponent(
    Qt.resolvedUrl("../bin/browse-helper.py").toString().replace(/^file:\/\//, "")
  )

  property var config: null

  property var openers: [{
    id: "system",
    name: "System Default (Omarchy)",
    desktopId: "",
    exec: "omarchy-launch-browser",
    privateFlag: "--private"
  }]
  property var bookmarkSources: []
  property var browserBookmarks: []
  property var externalBookmarks: []
  readonly property bool syncing: _discoverRunning || _syncRunning
  property var warnings: []
  property bool suggesting: false
  property var suggestResults: []
  property string suggestProvider: ""
  property string suggestError: ""
  property var openTabs: []
  property var connectedTabBrowsers: []
  property bool tabsLoading: false
  property bool _tabsRunning: false
  property bool _tabsExitedHandled: false
  property bool _pendingTabsFetch: false

  property int _suggestSeq: 0
  property int _inFlightSuggestSeq: 0
  property bool _suggestRunning: false
  property bool _suggestExitedHandled: false
  property var _pendingSuggest: null

  property var _enabledChromiumSources: []
  property var _sqliteBookmarks: []
  property var _discoverWarnings: []
  property var _syncWarnings: []
  property bool _discoverDone: false
  property bool _discoverRunning: false
  property bool _discoverExitedHandled: false
  property bool _pendingDiscover: false
  property bool _syncRunning: false
  property bool _syncExitedHandled: false
  property bool _pendingSync: false
  property string _lastConfigSyncKey: ""

  signal discovered()
  signal synced()
  signal launchBlocked(string url, string reason)

  onConfigChanged: {
    var nextKey = _configSyncSignature()
    if (nextKey === _lastConfigSyncKey) {
      return
    }
    _lastConfigSyncKey = nextKey
    _updateEnabledChromiumSources()
    _rebuildBrowserBookmarks(null)
    if (_discoverDone) {
      refreshSync()
    }
  }

  function _syncBrowsersMap() {
    if (sync.config && typeof sync.config === "object" && sync.config.syncBrowsers && typeof sync.config.syncBrowsers === "object") {
      return sync.config.syncBrowsers
    }
    return ({})
  }

  function _isSourceEnabled(sourceId) {
    var map = _syncBrowsersMap()
    return map[sourceId] === true
  }

  function _externalFilePaths() {
    if (sync.config && typeof sync.config === "object" && Array.isArray(sync.config.externalBookmarkFiles)) {
      var result = []
      for (var i = 0; i < sync.config.externalBookmarkFiles.length; i++) {
        var entry = sync.config.externalBookmarkFiles[i]
        if (typeof entry === "string" && entry.trim() !== "") {
          result.push(entry.trim())
        }
      }
      return result
    }
    return []
  }

  function _configSyncSignature() {
    var map = _syncBrowsersMap()
    var keys = Object.keys(map).sort()
    var enabled = {}
    for (var i = 0; i < keys.length; i++) {
      if (map[keys[i]] === true) {
        enabled[keys[i]] = true
      }
    }
    return JSON.stringify({
      syncBrowsers: enabled,
      externalBookmarkFiles: _externalFilePaths()
    })
  }

  function _updateEnabledChromiumSources() {
    var next = []
    var sources = Array.isArray(sync.bookmarkSources) ? sync.bookmarkSources : []
    for (var i = 0; i < sources.length; i++) {
      var src = sources[i]
      if (!src || src.kind !== "chromium-json") continue
      if (!_isSourceEnabled(src.id)) continue
      if (typeof src.path !== "string" || src.path.trim() === "") continue
      next.push({
        id: String(src.id),
        label: String(src.label || src.id),
        path: String(src.path)
      })
    }
    if (JSON.stringify(next) !== JSON.stringify(sync._enabledChromiumSources)) {
      sync._enabledChromiumSources = next
    }
  }

  function _rebuildBrowserBookmarks(excludedObj) {
    var combined = []
    var chromiumWarnings = []
    for (var i = 0; i < chromiumInstantiator.count; i++) {
      var item = chromiumInstantiator.objectAt(i)
      if (!item || item === excludedObj) continue
      if (Array.isArray(item.entries) && item.entries.length > 0) {
        combined = combined.concat(item.entries)
      }
      if (typeof item.parseWarning === "string" && item.parseWarning !== "") {
        chromiumWarnings.push(item.parseWarning)
      }
    }

    var sqliteList = Array.isArray(sync._sqliteBookmarks) ? sync._sqliteBookmarks : []
    for (var j = 0; j < sqliteList.length; j++) {
      var entry = sqliteList[j]
      if (entry && _isSourceEnabled(entry.sourceId)) {
        combined.push(entry)
      }
    }

    sync.browserBookmarks = combined
    sync.warnings = sync._discoverWarnings.concat(chromiumWarnings, sync._syncWarnings)
  }

  Instantiator {
    id: chromiumInstantiator
    model: sync._enabledChromiumSources

    delegate: Item {
      id: chromiumSource
      visible: false
      required property var modelData

      property string sourceId: modelData.id || ""
      property string sourceLabel: modelData.label || sourceId
      property string sourcePath: modelData.path || ""
      property var entries: []
      property string parseWarning: ""

      FileView {
        id: chromiumFile
        path: chromiumSource.sourcePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: chromiumSource.ingest(text())
        onLoadFailed: function(error) {
          chromiumSource.entries = []
          if (error === FileViewError.FileNotFound) {
            chromiumSource.parseWarning = ""
          } else {
            chromiumSource.parseWarning = "Cannot read " + chromiumSource.sourceLabel + " bookmarks (" + chromiumSource.sourcePath + "): " + FileViewError.toString(error)
          }
          sync._rebuildBrowserBookmarks(null)
        }
      }

      function reload() {
        chromiumFile.reload()
      }

      function ingest(rawText) {
        var trimmed = String(rawText || "").trim()
        if (trimmed === "") {
          chromiumSource.entries = []
          chromiumSource.parseWarning = ""
          sync._rebuildBrowserBookmarks(null)
          return
        }
        try {
          var parsed = JSON.parse(trimmed)
          chromiumSource.entries = Bookmarks.flattenChromiumBookmarks(
            parsed,
            chromiumSource.sourceId,
            chromiumSource.sourceLabel,
            { Schema: Schema }
          )
          chromiumSource.parseWarning = ""
        } catch (e) {
          chromiumSource.entries = []
          chromiumSource.parseWarning = "Failed to parse " + chromiumSource.sourceLabel + " bookmarks (" + chromiumSource.sourcePath + "): " + e
        }
        sync._rebuildBrowserBookmarks(null)
      }
    }

    onObjectAdded: function(_index, _obj) {
      sync._rebuildBrowserBookmarks(null)
    }
    onObjectRemoved: function(_index, obj) {
      sync._rebuildBrowserBookmarks(obj)
    }
  }

  Process {
    id: discoverProcess
    running: false
    stdout: StdioCollector { id: discoverOut; waitForEnd: true }
    stderr: StdioCollector { id: discoverErr; waitForEnd: true }

    onExited: function(exitCode) {
      sync._finishDiscover(exitCode)
    }

    onRunningChanged: {
      if (!running && sync._discoverRunning && !sync._discoverExitedHandled) {
        sync._finishDiscover(-1)
      }
    }
  }

  Process {
    id: syncProcess
    running: false
    stdout: StdioCollector { id: syncOut; waitForEnd: true }
    stderr: StdioCollector { id: syncErr; waitForEnd: true }

    onExited: function(exitCode) {
      sync._finishSync(exitCode)
    }

    onRunningChanged: {
      if (!running && sync._syncRunning && !sync._syncExitedHandled) {
        sync._finishSync(-1)
      }
    }
  }

  Process {
    id: suggestProcess
    running: false
    stdout: StdioCollector { id: suggestOut; waitForEnd: true }
    stderr: StdioCollector { id: suggestErr; waitForEnd: true }

    onExited: function(exitCode) {
      sync._finishSuggest(exitCode)
    }

    onRunningChanged: {
      if (!running && sync._suggestRunning && !sync._suggestExitedHandled) {
        sync._finishSuggest(-1)
      }
    }
  }

  Process {
    id: tabsProcess
    running: false
    stdout: StdioCollector { id: tabsOut; waitForEnd: true }
    stderr: StdioCollector { id: tabsErr; waitForEnd: true }

    onExited: function(exitCode) {
      sync._finishFetchTabs(exitCode)
    }

    onRunningChanged: {
      if (!running && sync._tabsRunning && !sync._tabsExitedHandled) {
        sync._finishFetchTabs(-1)
      }
    }
  }

  function _finishFetchTabs(exitCode) {
    if (sync._tabsExitedHandled) return
    sync._tabsExitedHandled = true
    sync._tabsRunning = false
    sync.tabsLoading = false

    var rawStdout = String(tabsOut.text || "").trim()
    if (exitCode === 0 && rawStdout !== "") {
      try {
        var parsed = JSON.parse(rawStdout)
        sync.connectedTabBrowsers = (parsed && Array.isArray(parsed.connectedBrowsers)) ? parsed.connectedBrowsers : []
        sync.openTabs = (parsed && Array.isArray(parsed.tabs)) ? parsed.tabs : []
      } catch (_e) {
        sync.connectedTabBrowsers = []
        sync.openTabs = []
      }
    } else {
      sync.connectedTabBrowsers = []
      sync.openTabs = []
    }

    if (sync._pendingTabsFetch) {
      sync._pendingTabsFetch = false
      sync.fetchTabs()
    }
  }

  function fetchTabs() {
    if (sync._tabsRunning) {
      sync._pendingTabsFetch = true
      return
    }
    sync._tabsExitedHandled = false
    sync._tabsRunning = true
    sync.tabsLoading = true
    tabsProcess.command = ["python3", sync.helperPath, "list-tabs"]
    tabsProcess.running = true
  }

  function focusTab(tab) {
    if (!tab || typeof tab !== "object") return false
    var pid = Number(tab.pid || 0)
    var wid = Number(tab.windowId || 0)
    var tid = Number(tab.tabId || 0)
    if (!isFinite(pid) || pid <= 0 || !isFinite(tid) || tid <= 0) return false
    Quickshell.execDetached([
      "python3",
      sync.helperPath,
      "focus-tab",
      "--pid", String(Math.floor(pid)),
      "--window-id", String(Math.floor(wid)),
      "--tab-id", String(Math.floor(tid)),
      "--browser", String(tab.browserId || ""),
      "--title", String(tab.title || "")
    ])
    return true
  }

  function closeTab(tab) {
    if (!tab || typeof tab !== "object") return false
    var pid = Number(tab.pid || 0)
    var tid = Number(tab.tabId || 0)
    if (!isFinite(pid) || pid <= 0 || !isFinite(tid) || tid <= 0) return false
    Quickshell.execDetached([
      "python3",
      sync.helperPath,
      "close-tab",
      "--pid", String(Math.floor(pid)),
      "--tab-id", String(Math.floor(tid))
    ])
    return true
  }

  function _finishSuggest(exitCode) {
    if (sync._suggestExitedHandled) return
    sync._suggestExitedHandled = true
    sync._suggestRunning = false

    var seq = sync._inFlightSuggestSeq
    var pending = sync._pendingSuggest
    sync._pendingSuggest = null

    if (seq === sync._suggestSeq) {
      sync.suggesting = false
      var rawStdout = String(suggestOut.text || "").trim()
      if (exitCode === 0 && rawStdout !== "") {
        try {
          var parsed = JSON.parse(rawStdout)
          sync.suggestProvider = (parsed && typeof parsed.provider === "string") ? parsed.provider : ""
          sync.suggestResults = (parsed && Array.isArray(parsed.items)) ? parsed.items : []
          sync.suggestError = (parsed && typeof parsed.error === "string") ? parsed.error : ""
        } catch (e) {
          sync.suggestResults = []
          sync.suggestError = "Failed to parse suggest output"
        }
      } else {
        sync.suggestResults = []
      }
    }

    if (pending) {
      sync._startSuggest(pending.seq, pending.url, pending.query)
    }
  }

  function _startSuggest(seq, templateUrl, query) {
    if (seq !== sync._suggestSeq) return
    sync._inFlightSuggestSeq = seq
    sync._suggestExitedHandled = false
    sync._suggestRunning = true
    sync.suggesting = true
    suggestProcess.command = [
      "python3",
      sync.helperPath,
      "suggest",
      "--url=" + String(templateUrl || ""),
      "--query=" + String(query || "")
    ]
    suggestProcess.running = true
  }

  function clearSuggestions() {
    sync._suggestSeq += 1
    sync._pendingSuggest = null
    sync.suggesting = false
    sync.suggestResults = []
    sync.suggestProvider = ""
    sync.suggestError = ""
  }

  function suggest(templateUrl, query) {
    var cleanUrl = String(templateUrl || "").trim()
    var cleanQuery = String(query || "").trim()
    if (cleanUrl === "" || cleanQuery.length < 2) {
      sync.clearSuggestions()
      return
    }
    sync._suggestSeq += 1
    var seq = sync._suggestSeq
    if (sync._suggestRunning) {
      sync._pendingSuggest = { seq: seq, url: cleanUrl, query: cleanQuery }
      sync.suggesting = true
      return
    }
    sync._startSuggest(seq, cleanUrl, cleanQuery)
  }

  function _finishDiscover(exitCode) {
    if (sync._discoverExitedHandled) return
    sync._discoverExitedHandled = true
    sync._discoverRunning = false

    var rawStdout = String(discoverOut.text || "").trim()
    var rawStderr = String(discoverErr.text || "").trim()
    var nextWarnings = []

    if (exitCode === 0 && rawStdout !== "") {
      try {
        var parsed = JSON.parse(rawStdout)
        if (parsed && Array.isArray(parsed.openers) && parsed.openers.length > 0) {
          sync.openers = parsed.openers
        }
        if (parsed && Array.isArray(parsed.bookmarkSources)) {
          sync.bookmarkSources = parsed.bookmarkSources
        }
      } catch (e) {
        nextWarnings.push("Failed to parse discover output: " + e)
      }
    } else {
      var errMsg = rawStderr !== "" ? rawStderr : ("discover failed with exit code " + exitCode)
      nextWarnings.push(errMsg)
    }

    sync._discoverWarnings = nextWarnings
    sync._discoverDone = true
    sync._updateEnabledChromiumSources()
    sync._rebuildBrowserBookmarks(null)
    sync.discovered()

    if (sync._pendingDiscover) {
      sync._pendingDiscover = false
      sync.discover()
      return
    }

    if (sync._pendingSync) {
      sync._pendingSync = false
      sync.refreshSync()
    } else {
      sync.refreshSync()
    }
  }

  function _finishSync(exitCode) {
    if (sync._syncExitedHandled) return
    sync._syncExitedHandled = true
    sync._syncRunning = false

    var rawStdout = String(syncOut.text || "").trim()
    var rawStderr = String(syncErr.text || "").trim()
    var nextWarnings = []

    if (exitCode === 0 && rawStdout !== "") {
      try {
        var parsed = JSON.parse(rawStdout)
        sync._sqliteBookmarks = (parsed && Array.isArray(parsed.browserBookmarks)) ? parsed.browserBookmarks : []
        sync.externalBookmarks = (parsed && Array.isArray(parsed.externalBookmarks)) ? parsed.externalBookmarks : []
        if (parsed && Array.isArray(parsed.warnings)) {
          for (var i = 0; i < parsed.warnings.length; i++) {
            nextWarnings.push(String(parsed.warnings[i]))
          }
        }
      } catch (e) {
        nextWarnings.push("Failed to parse sync output: " + e)
      }
    } else {
      var errMsg = rawStderr !== "" ? rawStderr : ("sync failed with exit code " + exitCode)
      nextWarnings.push(errMsg)
    }

    sync._syncWarnings = nextWarnings
    sync._rebuildBrowserBookmarks(null)
    sync.synced()

    if (sync._pendingSync) {
      sync._pendingSync = false
      sync.refreshSync()
    }
  }

  function discover() {
    if (sync._discoverRunning) {
      sync._pendingDiscover = true
      return
    }
    sync._discoverExitedHandled = false
    sync._discoverRunning = true
    discoverProcess.command = ["python3", sync.helperPath, "discover"]
    discoverProcess.running = true
  }

  function refreshSync() {
    sync._updateEnabledChromiumSources()
    for (var i = 0; i < chromiumInstantiator.count; i++) {
      var item = chromiumInstantiator.objectAt(i)
      if (item) item.reload()
    }

    if (!sync._discoverDone) {
      sync._pendingSync = true
      if (!sync._discoverRunning) {
        sync.discover()
      }
      return
    }

    var args = ["python3", sync.helperPath, "sync"]
    var hasSyncTargets = false
    var sources = Array.isArray(sync.bookmarkSources) ? sync.bookmarkSources : []
    for (var s = 0; s < sources.length; s++) {
      var src = sources[s]
      if (!src || src.kind !== "sqlite") continue
      if (!sync._isSourceEnabled(src.id)) continue
      if (!src.found || typeof src.path !== "string" || src.path.trim() === "") continue
      args.push("--sqlite")
      args.push(String(src.id) + ":" + String(src.path))
      hasSyncTargets = true
    }

    var externalFiles = sync._externalFilePaths()
    for (var e = 0; e < externalFiles.length; e++) {
      args.push("--external")
      args.push(externalFiles[e])
      hasSyncTargets = true
    }

    if (!hasSyncTargets) {
      if (sync._syncRunning) {
        sync._pendingSync = true
        return
      }
      sync._sqliteBookmarks = []
      sync.externalBookmarks = []
      sync._syncWarnings = []
      sync._rebuildBrowserBookmarks(null)
      sync.synced()
      return
    }

    if (sync._syncRunning) {
      sync._pendingSync = true
      return
    }

    sync._syncExitedHandled = false
    sync._syncRunning = true
    syncProcess.command = args
    syncProcess.running = true
  }

  function launchUrl(url, browserId, isPrivate, container) {
    if (!Schema.isSafeHttpUrl(url)) {
      var msg = "Blocked unsafe or invalid URL: " + String(url || "")
      sync.launchBlocked(String(url || ""), msg)
      return false
    }

    var cleanUrl = url.trim()
    var targetBrowser = (typeof browserId === "string" && browserId.trim() !== "")
      ? browserId.trim()
      : "default"

    if (targetBrowser === "default" && sync.config && typeof sync.config.defaultBrowser === "string" && sync.config.defaultBrowser.trim() !== "") {
      targetBrowser = sync.config.defaultBrowser.trim()
    }

    var cmd = ["python3", sync.helperPath, "launch", "--browser", targetBrowser]
    if (isPrivate === true) {
      cmd.push("--private")
    }
    if (typeof container === "string" && container !== "") cmd.push("--container", container)
    cmd.push("--url", cleanUrl)

    Quickshell.execDetached(cmd)
    return true
  }
}
