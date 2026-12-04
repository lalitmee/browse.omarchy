import QtQuick
import Quickshell
import Quickshell.Io
import "../core/Schema.js" as Schema
import "../core/Frecency.js" as Frecency

Item {
  id: store
  visible: false

  function _resolveEnvDir(name, fallback) {
    var raw = Quickshell.env(name)
    if (typeof raw === "string") {
      var trimmed = raw.trim()
      if (trimmed !== "") {
        var stripped = trimmed.replace(/\/+$/, "")
        return stripped === "" ? "/" : stripped
      }
    }
    return fallback
  }

  readonly property string _homeDir: _resolveEnvDir("HOME", "")
  readonly property string configDir: _resolveEnvDir("XDG_CONFIG_HOME", _homeDir + "/.config") + "/omarchy/browse"
  readonly property string stateDir: _resolveEnvDir("XDG_STATE_HOME", _homeDir + "/.local/state") + "/omarchy/browse"
  readonly property string configPath: configDir + "/config.json"
  readonly property string bookmarksPath: configDir + "/bookmarks.json"
  readonly property string statePath: stateDir + "/state.json"

  readonly property string helperPath: decodeURIComponent(
    Qt.resolvedUrl("../bin/browse-helper.py").toString().replace(/^file:\/\//, "")
  )
  readonly property string defaultsBookmarksPath: decodeURIComponent(
    Qt.resolvedUrl("../defaults/bookmarks.json").toString().replace(/^file:\/\//, "")
  )

  property var config: Schema.normalizeConfig({})
  property var globalBookmarks: []
  property var frecencyState: Schema.normalizeState({})
  readonly property bool needsOnboarding: _configLoaded && configError === "" && (_configMissing || config.onboardingCompleted !== true)
  property string configError: ""
  property string bookmarksError: ""
  property string stateError: ""
  property string writeError: ""
  readonly property bool loaded: _configLoaded && _bookmarksLoaded && _stateLoaded && _defaultsLoaded
  readonly property bool writing: _writeRunning || _writeQueue.length > 0

  property bool _configLoaded: false
  property bool _bookmarksLoaded: false
  property bool _stateLoaded: false
  property bool _defaultsLoaded: false
  property bool _configMissing: true
  property bool _bookmarksMissing: true
  property bool _stateMissing: true
  property var _starterBookmarks: []

  property var _writeQueue: []
  property bool _writeRunning: false
  property bool _writeExitedHandled: false
  property var _activeWriteJob: null
  property string _pendingEditorTarget: ""

  signal storeChanged()
  signal writeCompleted(string target, bool ok, string error)

  FileView {
    id: configFile
    path: store.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: store._ingestConfig(text())
    onLoadFailed: function(error) { store._handleConfigLoadError(error) }
  }

  FileView {
    id: bookmarksFile
    path: store.bookmarksPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: store._ingestBookmarks(text())
    onLoadFailed: function(error) { store._handleBookmarksLoadError(error) }
  }

  FileView {
    id: stateFile
    path: store.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: store._ingestState(text())
    onLoadFailed: function(error) { store._handleStateLoadError(error) }
  }

  FileView {
    id: defaultsBookmarksFile
    path: store.defaultsBookmarksPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: store._ingestDefaults(text())
    onLoadFailed: function(_error) {
      store._starterBookmarks = []
      store._defaultsLoaded = true
    }
  }

  Process {
    id: writeProcess
    running: false
    stdinEnabled: false
    stdout: StdioCollector { id: writeOut; waitForEnd: true }
    stderr: StdioCollector { id: writeErr; waitForEnd: true }

    onStarted: {
      if (!store._activeWriteJob) return
      writeProcess.write(store._activeWriteJob.payloadText)
      writeProcess.stdinEnabled = false
    }

    onExited: function(exitCode) {
      store._finishWriteJob(exitCode)
    }

    onRunningChanged: {
      if (!running && store._writeRunning && !store._writeExitedHandled) {
        store._finishWriteJob(-1)
      }
    }
  }

  Process {
    id: mkdirProcess
    running: false
    onExited: function(_exitCode) {
      var target = store._pendingEditorTarget
      store._pendingEditorTarget = ""
      if (target !== "") {
        Quickshell.execDetached(["omarchy-launch-editor", target])
      }
    }
    onRunningChanged: {
      if (!running && store._pendingEditorTarget !== "") {
        var target = store._pendingEditorTarget
        store._pendingEditorTarget = ""
        Quickshell.execDetached(["omarchy-launch-editor", target])
      }
    }
  }

  function _hasPendingWriteFor(targetKey) {
    if (store._activeWriteJob && store._activeWriteJob.targetKey === targetKey) {
      return true
    }
    for (var i = 0; i < store._writeQueue.length; i++) {
      if (store._writeQueue[i].targetKey === targetKey) {
        return true
      }
    }
    return false
  }

  function _enqueueWrite(destPath, dataObj, targetKey) {
    var payloadText = JSON.stringify(dataObj, null, 2) + "\n"
    var nextQueue = []
    for (var i = 0; i < store._writeQueue.length; i++) {
      if (store._writeQueue[i].path !== destPath) {
        nextQueue.push(store._writeQueue[i])
      }
    }
    nextQueue.push({
      path: destPath,
      payloadText: payloadText,
      targetKey: targetKey
    })
    store._writeQueue = nextQueue
    store._pumpWriteQueue()
  }

  function _pumpWriteQueue() {
    if (store._writeRunning || store._writeQueue.length === 0) {
      return
    }
    var job = store._writeQueue[0]
    store._writeQueue = store._writeQueue.slice(1)
    store._activeWriteJob = job
    store._writeExitedHandled = false
    store._writeRunning = true
    writeProcess.command = ["python3", store.helperPath, "write-json", "--path", job.path]
    writeProcess.stdinEnabled = true
    writeProcess.running = true
  }

  function _finishWriteJob(exitCode) {
    if (store._writeExitedHandled) return
    store._writeExitedHandled = true
    store._writeRunning = false

    var job = store._activeWriteJob
    store._activeWriteJob = null
    var errText = String(writeErr.text || "").trim()

    if (job) {
      if (exitCode === 0) {
        store.writeError = ""
        if (!store._hasPendingWriteFor(job.targetKey)) {
          if (job.targetKey === "config") configFile.reload()
          else if (job.targetKey === "bookmarks") bookmarksFile.reload()
          else if (job.targetKey === "state") stateFile.reload()
        }
        store.writeCompleted(job.targetKey, true, "")
      } else {
        var msg = errText !== "" ? errText : ("Failed to write " + job.path + " (exit " + exitCode + ")")
        store.writeError = msg
        store.writeCompleted(job.targetKey, false, msg)
      }
    }

    store._pumpWriteQueue()
  }

  function _parseJsonPayload(rawText, filePath) {
    var trimmed = String(rawText || "").trim()
    if (trimmed === "") {
      return { ok: false, error: "Invalid JSON in " + filePath + ": file is empty." }
    }
    try {
      return { ok: true, value: JSON.parse(trimmed) }
    } catch (e) {
      return { ok: false, error: "Invalid JSON in " + filePath + ": " + e }
    }
  }

  function _ingestConfig(rawText) {
    if (store._hasPendingWriteFor("config")) {
      store._configLoaded = true
      return
    }
    var parsedRes = store._parseJsonPayload(rawText, store.configPath)
    store._configMissing = false
    if (!parsedRes.ok) {
      store.configError = parsedRes.error
    } else if (!parsedRes.value || typeof parsedRes.value !== "object" || Array.isArray(parsedRes.value)) {
      store.configError = "Invalid config format in " + store.configPath + ": expected a JSON object."
    } else {
      store.config = Schema.normalizeConfig(parsedRes.value)
      store.configError = ""
    }
    store._configLoaded = true
    store.storeChanged()
  }

  function _handleConfigLoadError(error) {
    if (store._hasPendingWriteFor("config")) {
      store._configLoaded = true
      return
    }
    if (error === FileViewError.FileNotFound) {
      store._configMissing = true
      store.configError = ""
      store.config = Schema.normalizeConfig({})
    } else {
      store._configMissing = false
      store.configError = "Cannot read " + store.configPath + ": " + FileViewError.toString(error)
    }
    store._configLoaded = true
    store.storeChanged()
  }

  function _ingestBookmarks(rawText) {
    if (store._hasPendingWriteFor("bookmarks")) {
      store._bookmarksLoaded = true
      return
    }
    var parsedRes = store._parseJsonPayload(rawText, store.bookmarksPath)
    store._bookmarksMissing = false
    if (!parsedRes.ok) {
      store.bookmarksError = parsedRes.error
    } else if (!Array.isArray(parsedRes.value) && !(parsedRes.value && typeof parsedRes.value === "object" && Array.isArray(parsedRes.value.bookmarks))) {
      store.bookmarksError = "Invalid bookmarks format in " + store.bookmarksPath + ": expected object with bookmarks array."
    } else {
      store.globalBookmarks = Schema.normalizeBookmarks(parsedRes.value).bookmarks
      store.bookmarksError = ""
    }
    store._bookmarksLoaded = true
    store.storeChanged()
  }

  function _handleBookmarksLoadError(error) {
    if (store._hasPendingWriteFor("bookmarks")) {
      store._bookmarksLoaded = true
      return
    }
    if (error === FileViewError.FileNotFound) {
      store._bookmarksMissing = true
      store.bookmarksError = ""
      store.globalBookmarks = []
    } else {
      store._bookmarksMissing = false
      store.bookmarksError = "Cannot read " + store.bookmarksPath + ": " + FileViewError.toString(error)
    }
    store._bookmarksLoaded = true
    store.storeChanged()
  }

  function _ingestState(rawText) {
    if (store._hasPendingWriteFor("state")) {
      store._stateLoaded = true
      return
    }
    var parsedRes = store._parseJsonPayload(rawText, store.statePath)
    store._stateMissing = false
    if (!parsedRes.ok) {
      store.stateError = parsedRes.error
    } else if (!parsedRes.value || typeof parsedRes.value !== "object" || Array.isArray(parsedRes.value)) {
      store.stateError = "Invalid state format in " + store.statePath + ": expected a JSON object."
    } else {
      store.frecencyState = Schema.normalizeState(parsedRes.value)
      store.stateError = ""
    }
    store._stateLoaded = true
    store.storeChanged()
  }

  function _handleStateLoadError(error) {
    if (store._hasPendingWriteFor("state")) {
      store._stateLoaded = true
      return
    }
    if (error === FileViewError.FileNotFound) {
      store._stateMissing = true
      store.stateError = ""
      store.frecencyState = Schema.normalizeState({})
    } else {
      store._stateMissing = false
      store.stateError = "Cannot read " + store.statePath + ": " + FileViewError.toString(error)
    }
    store._stateLoaded = true
    store.storeChanged()
  }

  function _ingestDefaults(rawText) {
    try {
      var parsed = JSON.parse(String(rawText || ""))
      store._starterBookmarks = Schema.normalizeBookmarks(parsed).bookmarks
    } catch (_e) {
      store._starterBookmarks = []
    }
    store._defaultsLoaded = true
  }

  function _ensureBookmarksChecked() {
    if (!store._bookmarksLoaded) {
      bookmarksFile.waitForJob()
    }
  }

  function _ensureConfigChecked() {
    if (!store._configLoaded) {
      configFile.waitForJob()
    }
  }

  function _seedStarterBookmarksIfMissing() {
    store._ensureBookmarksChecked()
    if (store.bookmarksError !== "" || !store._bookmarksMissing) {
      return false
    }
    if (!store._defaultsLoaded) {
      defaultsBookmarksFile.waitForJob()
    }
    var seeded = store._starterBookmarks.slice()
    store.globalBookmarks = seeded
    store._bookmarksMissing = false
    store.storeChanged()
    store._enqueueWrite(store.bookmarksPath, {
      version: Schema.SCHEMA_VERSION,
      bookmarks: seeded
    }, "bookmarks")
    return true
  }

  function reloadAll() {
    configFile.reload()
    bookmarksFile.reload()
    stateFile.reload()
    defaultsBookmarksFile.reload()
  }

  function saveConfig(nextConfig) {
    store._ensureConfigChecked()
    if (store.configError !== "") {
      return false
    }
    var normalized = Schema.normalizeConfig(nextConfig)
    store.config = normalized
    store._configMissing = false
    store.storeChanged()
    store._enqueueWrite(store.configPath, normalized, "config")
    return true
  }

  function completeOnboarding(options) {
    store._ensureConfigChecked()
    if (store.configError !== "") {
      return false
    }
    var opts = (options && typeof options === "object") ? options : ({})
    var base = store.config || Schema.normalizeConfig({})
    var defaultBrowser = (typeof opts.defaultBrowser === "string" && opts.defaultBrowser.trim() !== "")
      ? opts.defaultBrowser.trim()
      : (base.defaultBrowser || "system")
    var syncBrowsers = (opts.syncBrowsers !== undefined && opts.syncBrowsers !== null)
      ? opts.syncBrowsers
      : base.syncBrowsers

    var nextConfig = Schema.normalizeConfig({
      version: Schema.SCHEMA_VERSION,
      onboardingCompleted: true,
      defaultBrowser: defaultBrowser,
      syncBrowsers: syncBrowsers,
      deduplicateUrls: base.deduplicateUrls,
      externalBookmarkFiles: base.externalBookmarkFiles,
      maxResults: base.maxResults
    })
    if (!store.saveConfig(nextConfig)) {
      return false
    }
    if (opts.includeStarters === true) {
      store._seedStarterBookmarksIfMissing()
    }
    return true
  }

  function skipOnboarding() {
    store._ensureConfigChecked()
    if (store.configError !== "") {
      return false
    }
    var base = store.config || Schema.normalizeConfig({})
    var nextConfig = Schema.normalizeConfig({
      version: Schema.SCHEMA_VERSION,
      onboardingCompleted: true,
      defaultBrowser: "system",
      syncBrowsers: {},
      deduplicateUrls: base.deduplicateUrls,
      externalBookmarkFiles: base.externalBookmarkFiles,
      maxResults: base.maxResults
    })
    if (!store.saveConfig(nextConfig)) {
      return false
    }
    store._seedStarterBookmarksIfMissing()
    return true
  }

  function upsertGlobalBookmark(index, entry) {
    store._ensureBookmarksChecked()
    if (store.bookmarksError !== "") {
      return { ok: false, error: store.bookmarksError }
    }
    var check = Schema.validateBookmarkInput(entry)
    if (!check.ok) {
      return { ok: false, error: check.error }
    }
    var nextList = Array.isArray(store.globalBookmarks) ? store.globalBookmarks.slice() : []
    var targetIndex = -1
    if (typeof index === "number" && isFinite(index)) {
      var floored = Math.floor(index)
      if (floored >= 0 && floored < nextList.length) {
        targetIndex = floored
      }
    }
    if (targetIndex >= 0) {
      nextList[targetIndex] = check.value
    } else {
      targetIndex = nextList.length
      nextList.push(check.value)
    }

    store.globalBookmarks = nextList
    store._bookmarksMissing = false
    store.storeChanged()
    store._enqueueWrite(store.bookmarksPath, {
      version: Schema.SCHEMA_VERSION,
      bookmarks: nextList
    }, "bookmarks")
    return { ok: true, index: targetIndex, bookmark: check.value }
  }

  function deleteGlobalBookmark(index) {
    store._ensureBookmarksChecked()
    if (store.bookmarksError !== "") {
      return { ok: false, error: store.bookmarksError }
    }
    if (typeof index !== "number" || !isFinite(index)) {
      return { ok: false, error: "Invalid bookmark index." }
    }
    var idx = Math.floor(index)
    var current = Array.isArray(store.globalBookmarks) ? store.globalBookmarks : []
    if (idx < 0 || idx >= current.length) {
      return { ok: false, error: "Bookmark index out of range." }
    }
    var nextList = current.slice(0, idx).concat(current.slice(idx + 1))
    store.globalBookmarks = nextList
    store._bookmarksMissing = false
    store.storeChanged()
    store._enqueueWrite(store.bookmarksPath, {
      version: Schema.SCHEMA_VERSION,
      bookmarks: nextList
    }, "bookmarks")
    return { ok: true }
  }

  function recordLaunch(url, queryInput) {
    if (!store._stateLoaded) {
      stateFile.waitForJob()
    }
    if (store.stateError !== "") {
      return false
    }
    if (!Schema.isSafeHttpUrl(url)) {
      return false
    }
    var nextState = Frecency.recordLaunch(store.frecencyState, url.trim(), Date.now(), queryInput)
    store.frecencyState = nextState
    store._stateMissing = false
    store.storeChanged()
    store._enqueueWrite(store.statePath, nextState, "state")
    return true
  }

  function openInEditor(target) {
    var isConfig = target === "config"
    if (isConfig) {
      store._ensureConfigChecked()
    } else {
      store._ensureBookmarksChecked()
    }
    var destPath = isConfig ? store.configPath : store.bookmarksPath
    var isMissing = isConfig ? store._configMissing : store._bookmarksMissing
    var hasErr = isConfig ? (store.configError !== "") : (store.bookmarksError !== "")

    if (!isMissing || hasErr) {
      Quickshell.execDetached(["omarchy-launch-editor", destPath])
      return true
    }

    if (!mkdirProcess.running) {
      store._pendingEditorTarget = destPath
      mkdirProcess.command = ["mkdir", "-p", store.configDir]
      mkdirProcess.running = true
    } else {
      Quickshell.execDetached(["omarchy-launch-editor", destPath])
    }
    return true
  }
}
