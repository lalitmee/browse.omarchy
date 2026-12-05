import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "../core/Schema.js" as Schema

FocusScope {
  id: view

  property var store: null
  property var sync: null
  property var translations: null
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title
  })
  property real fontScale: 1.0
  property string externalPathError: ""

  readonly property var currentConfig: {
    var raw = (view.store && view.store.config) ? view.store.config : ({})
    return Schema.normalizeConfig(raw)
  }

  readonly property string configErrorText: (view.store && typeof view.store.configError === "string")
    ? view.store.configError
    : ""

  readonly property bool isSyncing: Boolean(view.sync && view.sync.syncing)

  readonly property var openersList: {
    var raw = (view.sync && Array.isArray(view.sync.openers) && view.sync.openers.length > 0)
      ? view.sync.openers
      : [{ id: "system", name: "System Default (Omarchy)" }]
    var out = []
    var seen = ({})
    for (var i = 0; i < raw.length; i++) {
      var item = raw[i]
      if (!item || !item.id) continue
      var bid = String(item.id).trim()
      if (bid === "" || seen[bid]) continue
      seen[bid] = true
      out.push({
        id: bid,
        name: item.name ? String(item.name) : bid
      })
    }
    var cur = String(view.currentConfig.defaultBrowser || "system")
    if (cur !== "" && !seen[cur]) {
      out.push({ id: cur, name: cur })
    }
    return out
  }

  readonly property var sourcesList: {
    if (view.sync && Array.isArray(view.sync.bookmarkSources) && view.sync.bookmarkSources.length > 0) {
      return view.sync.bookmarkSources
    }
    var fallbackLabels = {
      "brave": "Brave",
      "vivaldi": "Vivaldi",
      "google-chrome": "Google Chrome",
      "chromium": "Chromium",
      "firefox": "Firefox",
      "zen": "Zen"
    }
    var list = []
    var known = Schema.KNOWN_SYNC_BROWSERS
    for (var i = 0; i < known.length; i++) {
      var id = known[i]
      list.push({
        id: id,
        label: fallbackLabels[id] || id,
        path: "",
        found: false
      })
    }
    return list
  }

  readonly property var externalFiles: Array.isArray(view.currentConfig.externalBookmarkFiles)
    ? view.currentConfig.externalBookmarkFiles
    : []

  signal backRequested()
  signal rerunOnboardingRequested()
  signal refreshSyncRequested()
  signal editRawConfigRequested()

  Commons.Translations {
    id: localStrings
    directory: Qt.resolvedUrl("../i18n")
  }

  function tr(key, fallback) {
    var catalog = view.translations || localStrings
    return String(catalog.t(key, fallback))
  }

  function focusDefault() {
    bodyFlick.contentY = 0
    defaultBrowserGroup.forceActiveFocus()
  }

  function _cloneConfig() {
    var base = (view.store && view.store.config) ? view.store.config : ({})
    try {
      return Schema.normalizeConfig(JSON.parse(JSON.stringify(base)))
    } catch (_e) {
      return Schema.normalizeConfig({})
    }
  }

  function _commitConfig(nextCfg) {
    if (!view.store || typeof view.store.saveConfig !== "function") {
      return false
    }
    return Boolean(view.store.saveConfig(nextCfg))
  }

  function setDefaultBrowser(browserId) {
    var bid = String(browserId || "").trim()
    if (bid === "") return
    var nextCfg = view._cloneConfig()
    nextCfg.defaultBrowser = bid
    view._commitConfig(nextCfg)
  }

  function stepDefaultBrowser(delta) {
    var list = view.openersList
    if (!list || list.length === 0) return
    var idx = -1
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === view.currentConfig.defaultBrowser) {
        idx = i
        break
      }
    }
    var nextIdx = idx < 0 ? 0 : (idx + delta + list.length) % list.length
    view.setDefaultBrowser(list[nextIdx].id)
  }

  function isSyncEnabled(sourceId) {
    var map = view.currentConfig.syncBrowsers
    return Boolean(map && map[sourceId] === true)
  }

  function toggleSyncBrowser(sourceId) {
    var sid = String(sourceId || "").trim()
    if (sid === "") return
    var nextCfg = view._cloneConfig()
    if (!nextCfg.syncBrowsers || typeof nextCfg.syncBrowsers !== "object") {
      nextCfg.syncBrowsers = ({})
    }
    nextCfg.syncBrowsers[sid] = !Boolean(nextCfg.syncBrowsers[sid])
    view._commitConfig(nextCfg)
  }

  function toggleDeduplicateUrls() {
    var nextCfg = view._cloneConfig()
    nextCfg.deduplicateUrls = !(nextCfg.deduplicateUrls !== false)
    view._commitConfig(nextCfg)
  }

  readonly property var windowSizeOptions: [
    { id: "compact", label: "Compact (760\u00d7520)" },
    { id: "standard", label: "Standard (920\u00d7620)" },
    { id: "large", label: "Large (1080\u00d7720)" }
  ]

  function setWindowSize(sizeId) {
    var sz = String(sizeId || "").trim().toLowerCase()
    if (sz !== "compact" && sz !== "standard" && sz !== "large") return
    var nextCfg = view._cloneConfig()
    nextCfg.windowSize = sz
    view._commitConfig(nextCfg)
  }

  function stepWindowSize(delta) {
    var opts = view.windowSizeOptions
    var current = String(view.currentConfig.windowSize || "standard")
    var idx = 1
    for (var i = 0; i < opts.length; i++) {
      if (opts[i].id === current) {
        idx = i
        break
      }
    }
    var nextIdx = (idx + delta + opts.length) % opts.length
    view.setWindowSize(opts[nextIdx].id)
  }

  readonly property var fontSizeOptions: [
    { id: "compact", label: "Compact (0.9\u00d7)" },
    { id: "standard", label: "Standard (1.0\u00d7)" },
    { id: "large", label: "Large (1.15\u00d7)" },
    { id: "xlarge", label: "Extra Large (1.3\u00d7)" }
  ]

  function setFontSize(sizeId) {
    var sz = String(sizeId || "").trim().toLowerCase()
    if (sz !== "compact" && sz !== "standard" && sz !== "large" && sz !== "xlarge") return
    var nextCfg = view._cloneConfig()
    nextCfg.fontSize = sz
    view._commitConfig(nextCfg)
  }

  function stepFontSize(delta) {
    var opts = view.fontSizeOptions
    var current = String(view.currentConfig.fontSize || "standard")
    var idx = 1
    for (var i = 0; i < opts.length; i++) {
      if (opts[i].id === current) {
        idx = i
        break
      }
    }
    var nextIdx = (idx + delta + opts.length) % opts.length
    view.setFontSize(opts[nextIdx].id)
  }

  function toggleLiveSuggestions() {
    var nextCfg = view._cloneConfig()
    nextCfg.liveInputSuggestions = !(nextCfg.liveInputSuggestions !== false)
    view._commitConfig(nextCfg)
  }

  function addExternalFile() {
    var trimmed = String(externalPathInput.text || "").trim()
    if (trimmed === "") {
      externalPathInput.forceActiveFocus()
      return false
    }
    var current = view.externalFiles
    for (var i = 0; i < current.length; i++) {
      if (current[i] === trimmed) {
        view.externalPathError = "Path is already configured."
        return false
      }
    }
    var nextCfg = view._cloneConfig()
    var nextList = Array.isArray(nextCfg.externalBookmarkFiles) ? nextCfg.externalBookmarkFiles.slice() : []
    nextList.push(trimmed)
    nextCfg.externalBookmarkFiles = nextList
    if (view._commitConfig(nextCfg)) {
      externalPathInput.text = ""
      view.externalPathError = ""
      return true
    }
    return false
  }

  function removeExternalFile(idx) {
    if (typeof idx !== "number" || idx < 0) return
    var nextCfg = view._cloneConfig()
    var current = Array.isArray(nextCfg.externalBookmarkFiles) ? nextCfg.externalBookmarkFiles : []
    if (idx >= current.length) return
    nextCfg.externalBookmarkFiles = current.slice(0, idx).concat(current.slice(idx + 1))
    view.externalPathError = ""
    view._commitConfig(nextCfg)
  }

  function isOpenerDetected(sourceId) {
    var list = view.openersList
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === String(sourceId)) return true
    }
    return false
  }

  function compactPath(rawPath) {
    var home = String(Quickshell.env("HOME") || "")
    var p = String(rawPath || "")
    if (home !== "" && p.indexOf(home) === 0) {
      return "~" + p.slice(home.length)
    }
    return p
  }

  function sourceStatusText(src) {
    if (!src) return ""
    if (src.found) {
      var detail = (src.count !== undefined && src.count !== null)
        ? String(src.count)
        : view.compactPath(src.path)
      return view.tr("onboarding.syncFound", "Found (%1)").replace("%1", detail)
    }
    if (src.installed === true || view.isOpenerDetected(src.id)) {
      return view.tr("onboarding.syncMissing", "installed \u2014 no Bookmarks file yet")
    }
    return view.tr("onboarding.syncNotInstalled", "not detected")
  }

  function ensureVisible(item) {
    if (!item || !bodyFlick || !bodyContent) return
    var mapped = item.mapToItem(bodyContent, 0, 0)
    var topY = mapped.y - Style.space(12)
    var bottomY = mapped.y + item.height + Style.space(12)
    if (topY < bodyFlick.contentY) {
      bodyFlick.contentY = Math.max(0, topY)
    } else if (bottomY > bodyFlick.contentY + bodyFlick.height) {
      bodyFlick.contentY = Math.min(
        Math.max(0, bodyFlick.contentHeight - bodyFlick.height),
        bottomY - bodyFlick.height
      )
    }
  }

  function focusableControls() {
    var list = [defaultBrowserGroup]
    for (var i = 0; i < syncSourceRepeater.count; i++) {
      var syncItem = syncSourceRepeater.itemAt(i)
      if (syncItem && syncItem.visible && syncItem.enabled) {
        list.push(syncItem)
      }
    }
    list.push(dedupeRow, liveSuggestRow, windowSizeGroup, fontSizeGroup)
    for (var j = 0; j < externalFilesRepeater.count; j++) {
      var extItem = externalFilesRepeater.itemAt(j)
      if (extItem && extItem.visible && extItem.enabled) {
        list.push(extItem)
      }
    }
    list.push(externalPathInput, addExternalBtn, rerunBtn, refreshBtn, rawConfigBtn)
    return list
  }

  function moveFocus(delta) {
    var list = view.focusableControls()
    if (list.length === 0) return false
    var current = -1
    for (var i = 0; i < list.length; i++) {
      if (list[i].activeFocus) {
        current = i
        break
      }
    }
    var nextIdx = current === -1
      ? (delta >= 0 ? 0 : list.length - 1)
      : (current + delta + list.length) % list.length
    var target = list[nextIdx]
    target.forceActiveFocus()
    view.ensureVisible(target)
    return true
  }

  function handleKey(event) {
    if (!view.visible) return false
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var alt = (event.modifiers & Qt.AltModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var meta = (event.modifiers & Qt.MetaModifier) !== 0
    var key = event.key

    if (key === Qt.Key_Escape) {
      view.backRequested()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_R) {
      view.refreshSyncRequested()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_O) {
      view.editRawConfigRequested()
      return true
    }
    if (!ctrl && !alt && !meta && (key === Qt.Key_Tab || key === Qt.Key_Backtab)) {
      var dir = (shift || key === Qt.Key_Backtab) ? -1 : 1
      return view.moveFocus(dir)
    }

    if (defaultBrowserGroup.activeFocus && !ctrl && !alt && !meta) {
      if (key === Qt.Key_Left || key === Qt.Key_Up) {
        view.stepDefaultBrowser(-1)
        return true
      }
      if (key === Qt.Key_Right || key === Qt.Key_Down || key === Qt.Key_Space) {
        view.stepDefaultBrowser(1)
        return true
      }
      if (key === Qt.Key_Return || key === Qt.Key_Enter) {
        return view.moveFocus(1)
      }
    }

    if (windowSizeGroup.activeFocus && !ctrl && !alt && !meta) {
      if (key === Qt.Key_Left || key === Qt.Key_Up) {
        view.stepWindowSize(-1)
        return true
      }
      if (key === Qt.Key_Right || key === Qt.Key_Down || key === Qt.Key_Space) {
        view.stepWindowSize(1)
        return true
      }
      if (key === Qt.Key_Return || key === Qt.Key_Enter) {
        return view.moveFocus(1)
      }
    }

    if (fontSizeGroup.activeFocus && !ctrl && !alt && !meta) {
      if (key === Qt.Key_Left || key === Qt.Key_Up) {
        view.stepFontSize(-1)
        return true
      }
      if (key === Qt.Key_Right || key === Qt.Key_Down || key === Qt.Key_Space) {
        view.stepFontSize(1)
        return true
      }
      if (key === Qt.Key_Return || key === Qt.Key_Enter) {
        return view.moveFocus(1)
      }
    }

    if (externalPathInput.activeFocus && !ctrl && !alt && !meta && (key === Qt.Key_Return || key === Qt.Key_Enter)) {
      view.addExternalFile()
      return true
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Up || key === Qt.Key_Down)) {
      for (var s = 0; s < syncSourceRepeater.count; s++) {
        var rowItem = syncSourceRepeater.itemAt(s)
        if (rowItem && rowItem.activeFocus) {
          return view.moveFocus(key === Qt.Key_Up ? -1 : 1)
        }
      }
      if (dedupeRow.activeFocus || liveSuggestRow.activeFocus) {
        return view.moveFocus(key === Qt.Key_Up ? -1 : 1)
      }
      for (var e = 0; e < externalFilesRepeater.count; e++) {
        var extNavRow = externalFilesRepeater.itemAt(e)
        if (extNavRow && extNavRow.activeFocus) {
          return view.moveFocus(key === Qt.Key_Up ? -1 : 1)
        }
      }
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Delete || key === Qt.Key_Backspace)) {
      for (var d = 0; d < externalFilesRepeater.count; d++) {
        var delRow = externalFilesRepeater.itemAt(d)
        if (delRow && delRow.activeFocus) {
          view.removeExternalFile(d)
          return true
        }
      }
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Space || key === Qt.Key_Return || key === Qt.Key_Enter)) {
      for (var i = 0; i < syncSourceRepeater.count; i++) {
        var syncRow = syncSourceRepeater.itemAt(i)
        var srcData = i < view.sourcesList.length ? view.sourcesList[i] : null
        if (syncRow && syncRow.activeFocus && srcData && srcData.id) {
          view.toggleSyncBrowser(String(srcData.id))
          return true
        }
      }
      if (dedupeRow.activeFocus) {
        view.toggleDeduplicateUrls()
        return true
      }
      if (liveSuggestRow.activeFocus) {
        view.toggleLiveSuggestions()
        return true
      }
      if (addExternalBtn.activeFocus) {
        view.addExternalFile()
        return true
      }
      if (rerunBtn.activeFocus) {
        view.rerunOnboardingRequested()
        return true
      }
      if (refreshBtn.activeFocus) {
        view.refreshSyncRequested()
        return true
      }
      if (rawConfigBtn.activeFocus) {
        view.editRawConfigRequested()
        return true
      }
      if (backBtn.activeFocus) {
        view.backRequested()
        return true
      }
    }

    return false
  }

  implicitWidth: Style.space(640)
  implicitHeight: Style.space(480)

  Keys.onPressed: function(event) {
    if (view.handleKey(event)) {
      event.accepted = true
    }
  }

  Item {
    id: headerBar
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: Style.space(46)

    Rectangle {
      id: backBtn
      anchors.left: parent.left
      anchors.leftMargin: Style.space(14)
      anchors.verticalCenter: parent.verticalCenter
      width: backLabel.implicitWidth + Style.space(16)
      height: Math.max(Style.space(28), backLabel.implicitHeight + Style.space(8))
      radius: Style.cornerRadius
      activeFocusOnTab: false
      color: (backMouse.containsMouse || backBtn.activeFocus)
        ? Util.alpha(Commons.Color.menu.text, 0.12)
        : "transparent"
      border.width: Math.max(1, Style.space(1))
      border.color: backBtn.activeFocus
        ? Commons.Color.accent
        : Util.alpha(Commons.Color.menu.text, 0.22)

      Behavior on color {
        ColorAnimation {
          duration: Style.duration(80)
          easing.type: Easing.OutCubic
        }
      }

      PlainText {
        id: backLabel
        anchors.centerIn: parent
        text: view.tr("settings.back", "\u2190 Back (Esc)")
        color: Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: view.fontTokens.caption
        font.weight: Font.Medium
      }

      MouseArea {
        id: backMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: view.backRequested()
      }
    }

    PlainText {
      anchors.left: backBtn.right
      anchors.leftMargin: Style.space(12)
      anchors.right: syncBadge.visible ? syncBadge.left : parent.right
      anchors.rightMargin: Style.space(14)
      anchors.verticalCenter: parent.verticalCenter
      text: view.tr("settings.title", "Settings")
      color: Commons.Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: view.fontTokens.title
      font.weight: Font.DemiBold
    }

    Rectangle {
      id: syncBadge
      visible: view.isSyncing
      anchors.right: parent.right
      anchors.rightMargin: Style.space(14)
      anchors.verticalCenter: parent.verticalCenter
      width: syncBadgeText.implicitWidth + Style.space(12)
      height: Math.max(Style.space(22), syncBadgeText.implicitHeight + Style.space(6))
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.accent, 0.16)
      border.width: Math.max(1, Style.space(1))
      border.color: Util.alpha(Commons.Color.accent, 0.45)

      PlainText {
        id: syncBadgeText
        anchors.centerIn: parent
        text: "Syncing\u2026"
        color: Commons.Color.accent
        font.family: Style.font.menuFamily
        font.pixelSize: view.fontTokens.caption
      }
    }
  }

  Rectangle {
    id: headerDivider
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: headerBar.bottom
    height: 1
    color: Util.alpha(Commons.Color.menu.text, 0.12)
  }

  Flickable {
    id: bodyFlick
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: headerDivider.bottom
    anchors.bottom: footerDivider.top
    clip: true
    contentWidth: width
    contentHeight: bodyContent.height
    boundsBehavior: Flickable.StopAtBounds

    Item {
      id: bodyContent
      width: bodyFlick.width
      height: settingsCol.implicitHeight + Style.space(28)

      Column {
        id: settingsCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Style.space(16)
        anchors.rightMargin: Style.space(16)
        anchors.topMargin: Style.space(14)
        spacing: Style.space(16)

        Rectangle {
          visible: view.configErrorText !== ""
          width: parent.width
          height: cfgErrorText.implicitHeight + Style.space(14)
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.urgent, 0.14)
          border.width: Math.max(1, Style.space(1))
          border.color: Util.alpha(Commons.Color.urgent, 0.55)

          PlainText {
            id: cfgErrorText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: view.configErrorText
            color: Commons.Color.urgent
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
          }
        }

        // Default Browser
        Column {
          width: parent.width
          spacing: Style.space(7)

          PlainText {
            width: parent.width
            text: view.tr("settings.defaultBrowser", "Default Browser")
            color: Commons.Color.menu.text
            opacity: 0.88
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
            font.weight: Font.DemiBold
          }

          Rectangle {
            id: defaultBrowserGroup
            width: parent.width
            height: openerFlow.implicitHeight + Style.space(8)
            radius: Style.cornerRadius
            color: "transparent"
            border.width: defaultBrowserGroup.activeFocus ? Math.max(1, Style.space(1)) : 0
            border.color: defaultBrowserGroup.activeFocus
              ? Util.alpha(Commons.Color.accent, 0.65)
              : "transparent"
            activeFocusOnTab: true

            onActiveFocusChanged: if (activeFocus) view.ensureVisible(defaultBrowserGroup)

            Flow {
              id: openerFlow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(4)
              anchors.rightMargin: Style.space(4)
              spacing: Style.space(6)

              Repeater {
                model: view.openersList

                delegate: Rectangle {
                  id: openerPill
                  required property var modelData
                  readonly property string pillId: modelData && modelData.id ? String(modelData.id) : ""
                  readonly property string pillName: modelData && modelData.name ? String(modelData.name) : pillId
                  readonly property bool isChosen: view.currentConfig.defaultBrowser === pillId

                  width: Math.min(openerFlow.width, openerLabel.implicitWidth + Style.space(18))
                  height: Math.max(Style.space(28), openerLabel.implicitHeight + Style.space(10))
                  radius: Style.cornerRadius
                  color: isChosen
                    ? Commons.Color.menu.selectedBackground
                    : (openerMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.08) : Util.alpha(Commons.Color.menu.text, 0.04))
                  border.width: Math.max(1, Style.space(1))
                  border.color: isChosen
                    ? Commons.Color.accent
                    : Util.alpha(Commons.Color.menu.text, 0.2)

                  Behavior on color {
                    ColorAnimation {
                      duration: Style.duration(80)
                      easing.type: Easing.OutCubic
                    }
                  }

                  PlainText {
                    id: openerLabel
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, openerPill.width - Style.space(14))
                    text: openerPill.pillName
                    color: openerPill.isChosen ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: view.fontTokens.caption
                    font.weight: openerPill.isChosen ? Font.DemiBold : Font.Normal
                  }

                  MouseArea {
                    id: openerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      view.setDefaultBrowser(openerPill.pillId)
                      defaultBrowserGroup.forceActiveFocus()
                    }
                  }
                }
              }
            }
          }
        }

        // Synced Browser Bookmarks
        Column {
          width: parent.width
          spacing: Style.space(7)

          PlainText {
            width: parent.width
            text: view.tr("settings.syncBrowsers", "Synced Browser Bookmarks")
            color: Commons.Color.menu.text
            opacity: 0.88
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
            font.weight: Font.DemiBold
          }

          Column {
            width: parent.width
            spacing: Style.space(6)

            Repeater {
              id: syncSourceRepeater
              model: view.sourcesList

              delegate: Rectangle {
                id: syncRow
                required property var modelData
                readonly property string sourceId: modelData && modelData.id ? String(modelData.id) : ""
                readonly property string sourceLabel: modelData && modelData.label ? String(modelData.label) : sourceId
                readonly property bool isFound: Boolean(modelData && modelData.found)
                readonly property bool isEnabled: view.isSyncEnabled(sourceId)
                readonly property string statusText: view.sourceStatusText(modelData)

                width: parent ? parent.width : Style.space(560)
                height: Math.max(Style.space(36), syncRowContent.implicitHeight + Style.space(12))
                radius: Style.cornerRadius
                activeFocusOnTab: true
                color: syncRow.activeFocus
                  ? Util.alpha(Commons.Color.menu.text, 0.09)
                  : (syncRowMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.06) : Util.alpha(Commons.Color.menu.text, 0.03))
                border.width: Math.max(1, Style.space(1))
                border.color: syncRow.activeFocus
                  ? Commons.Color.accent
                  : Util.alpha(Commons.Color.menu.text, 0.16)

                Behavior on color {
                  ColorAnimation {
                    duration: Style.duration(80)
                    easing.type: Easing.OutCubic
                  }
                }

                onActiveFocusChanged: if (activeFocus) view.ensureVisible(syncRow)

                Item {
                  id: syncRowContent
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  implicitHeight: Math.max(syncTrack.height, syncNameText.implicitHeight)

                  PlainText {
                    id: syncNameText
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Style.space(140))
                    text: syncRow.sourceLabel
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: view.fontTokens.body
                    font.weight: syncRow.isEnabled ? Font.Medium : Font.Normal
                  }

                  PlainText {
                    anchors.left: syncNameText.right
                    anchors.leftMargin: Style.space(10)
                    anchors.right: syncTrack.left
                    anchors.rightMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    text: syncRow.statusText
                    color: syncRow.isFound ? Commons.Color.accent : Commons.Color.menu.text
                    opacity: syncRow.isFound ? 0.9 : 0.55
                    font.family: Style.font.family
                    font.pixelSize: view.fontTokens.caption
                  }

                  Rectangle {
                    id: syncTrack
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(34)
                    height: Style.space(18)
                    radius: Style.cornerRadius > 0 ? height / 2 : 0
                    color: syncRow.isEnabled
                      ? Util.alpha(Commons.Color.accent, 0.28)
                      : Util.alpha(Commons.Color.menu.text, 0.08)
                    border.width: Math.max(1, Style.space(1))
                    border.color: syncRow.isEnabled
                      ? Commons.Color.accent
                      : Util.alpha(Commons.Color.menu.text, 0.3)

                    Behavior on color {
                      ColorAnimation {
                        duration: Style.duration(110)
                        easing.type: Easing.OutCubic
                      }
                    }

                    Rectangle {
                      width: Style.space(12)
                      height: Style.space(12)
                      radius: Style.cornerRadius > 0 ? height / 2 : 0
                      anchors.verticalCenter: parent.verticalCenter
                      x: syncRow.isEnabled
                        ? (syncTrack.width - width - Style.space(3))
                        : Style.space(3)
                      color: syncRow.isEnabled
                        ? Commons.Color.accent
                        : Util.alpha(Commons.Color.menu.text, 0.65)

                      Behavior on x {
                        NumberAnimation {
                          duration: Style.duration(110)
                          easing.type: Easing.OutCubic
                        }
                      }
                    }
                  }
                }

                MouseArea {
                  id: syncRowMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    view.toggleSyncBrowser(syncRow.sourceId)
                    syncRow.forceActiveFocus()
                  }
                }
              }
            }
          }
        }

        // Deduplicate Identical URLs
        Rectangle {
          id: dedupeRow
          readonly property bool isEnabled: view.currentConfig.deduplicateUrls !== false
          width: parent.width
          height: Math.max(Style.space(38), dedupeLabel.implicitHeight + Style.space(14))
          radius: Style.cornerRadius
          activeFocusOnTab: true
          color: dedupeRow.activeFocus
            ? Util.alpha(Commons.Color.menu.text, 0.09)
            : (dedupeMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.06) : Util.alpha(Commons.Color.menu.text, 0.03))
          border.width: Math.max(1, Style.space(1))
          border.color: dedupeRow.activeFocus
            ? Commons.Color.accent
            : Util.alpha(Commons.Color.menu.text, 0.16)

          Behavior on color {
            ColorAnimation {
              duration: Style.duration(80)
              easing.type: Easing.OutCubic
            }
          }

          onActiveFocusChanged: if (activeFocus) view.ensureVisible(dedupeRow)

          PlainText {
            id: dedupeLabel
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.right: dedupeTrack.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            text: view.tr("settings.deduplicateUrls", "Deduplicate Identical URLs")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.body
          }

          Rectangle {
            id: dedupeTrack
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(34)
            height: Style.space(18)
            radius: Style.cornerRadius > 0 ? height / 2 : 0
            color: dedupeRow.isEnabled
              ? Util.alpha(Commons.Color.accent, 0.28)
              : Util.alpha(Commons.Color.menu.text, 0.08)
            border.width: Math.max(1, Style.space(1))
            border.color: dedupeRow.isEnabled
              ? Commons.Color.accent
              : Util.alpha(Commons.Color.menu.text, 0.3)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(110)
                easing.type: Easing.OutCubic
              }
            }

            Rectangle {
              width: Style.space(12)
              height: Style.space(12)
              radius: Style.cornerRadius > 0 ? height / 2 : 0
              anchors.verticalCenter: parent.verticalCenter
              x: dedupeRow.isEnabled
                ? (dedupeTrack.width - width - Style.space(3))
                : Style.space(3)
              color: dedupeRow.isEnabled
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.menu.text, 0.65)

              Behavior on x {
                NumberAnimation {
                  duration: Style.duration(110)
                  easing.type: Easing.OutCubic
                }
              }
            }
          }

          MouseArea {
            id: dedupeMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              view.toggleDeduplicateUrls()
              dedupeRow.forceActiveFocus()
            }
          }
        }

        // Live {input} Suggestions
        Rectangle {
          id: liveSuggestRow
          readonly property bool isEnabled: view.currentConfig.liveInputSuggestions !== false
          width: parent.width
          height: Math.max(Style.space(38), liveSuggestLabel.implicitHeight + Style.space(14))
          radius: Style.cornerRadius
          activeFocusOnTab: true
          color: liveSuggestRow.activeFocus
            ? Util.alpha(Commons.Color.menu.text, 0.09)
            : (liveSuggestMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.06) : Util.alpha(Commons.Color.menu.text, 0.03))
          border.width: Math.max(1, Style.space(1))
          border.color: liveSuggestRow.activeFocus
            ? Commons.Color.accent
            : Util.alpha(Commons.Color.menu.text, 0.16)

          Behavior on color {
            ColorAnimation {
              duration: Style.duration(80)
              easing.type: Easing.OutCubic
            }
          }

          onActiveFocusChanged: if (activeFocus) view.ensureVisible(liveSuggestRow)

          PlainText {
            id: liveSuggestLabel
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.right: liveSuggestTrack.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            text: view.tr("settings.liveSuggestions", "Live {input} Suggestions")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.body
          }

          Rectangle {
            id: liveSuggestTrack
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(34)
            height: Style.space(18)
            radius: Style.cornerRadius > 0 ? height / 2 : 0
            color: liveSuggestRow.isEnabled
              ? Util.alpha(Commons.Color.accent, 0.28)
              : Util.alpha(Commons.Color.menu.text, 0.08)
            border.width: Math.max(1, Style.space(1))
            border.color: liveSuggestRow.isEnabled
              ? Commons.Color.accent
              : Util.alpha(Commons.Color.menu.text, 0.3)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(110)
                easing.type: Easing.OutCubic
              }
            }

            Rectangle {
              width: Style.space(12)
              height: Style.space(12)
              radius: Style.cornerRadius > 0 ? height / 2 : 0
              anchors.verticalCenter: parent.verticalCenter
              x: liveSuggestRow.isEnabled
                ? (liveSuggestTrack.width - width - Style.space(3))
                : Style.space(3)
              color: liveSuggestRow.isEnabled
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.menu.text, 0.65)

              Behavior on x {
                NumberAnimation {
                  duration: Style.duration(110)
                  easing.type: Easing.OutCubic
                }
              }
            }
          }

          MouseArea {
            id: liveSuggestMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              view.toggleLiveSuggestions()
              liveSuggestRow.forceActiveFocus()
            }
          }
        }

        // Window Size
        Column {
          width: parent.width
          spacing: Style.space(7)

          PlainText {
            width: parent.width
            text: view.tr("settings.windowSize", "Window Size")
            color: Commons.Color.menu.text
            opacity: 0.88
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
            font.weight: Font.DemiBold
          }

          FocusScope {
            id: windowSizeGroup
            width: parent.width
            implicitHeight: windowSizeFlow.implicitHeight
            height: implicitHeight
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) view.ensureVisible(windowSizeGroup)

            Flow {
              id: windowSizeFlow
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: view.windowSizeOptions
                delegate: Rectangle {
                  id: wsPill
                  required property var modelData
                  readonly property string sizeId: modelData && modelData.id ? String(modelData.id) : "standard"
                  readonly property string sizeLabel: modelData && modelData.label ? String(modelData.label) : sizeId
                  readonly property bool isSelected: String(view.currentConfig.windowSize || "standard") === sizeId

                  width: Math.min(wsPillText.implicitWidth + Style.space(20), windowSizeFlow.width)
                  height: Style.space(28)
                  radius: Style.cornerRadius
                  color: isSelected
                    ? Commons.Color.menu.selectedBackground
                    : (wsMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.08) : Util.alpha(Commons.Color.menu.text, 0.04))
                  border.width: Math.max(1, Style.space(1))
                  border.color: windowSizeGroup.activeFocus && isSelected
                    ? Commons.Color.accent
                    : (isSelected ? Commons.Color.menu.selectedText : Util.alpha(Commons.Color.menu.text, 0.16))

                  Behavior on color {
                    ColorAnimation {
                      duration: Style.duration(80)
                      easing.type: Easing.OutCubic
                    }
                  }

                  PlainText {
                    id: wsPillText
                    anchors.centerIn: parent
                    width: parent.width - Style.space(12)
                    horizontalAlignment: Text.AlignHCenter
                    text: wsPill.sizeLabel
                    color: wsPill.isSelected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: view.fontTokens.caption
                    font.weight: wsPill.isSelected ? Font.DemiBold : Font.Normal
                  }

                  MouseArea {
                    id: wsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      view.setWindowSize(wsPill.sizeId)
                      windowSizeGroup.forceActiveFocus()
                    }
                  }
                }
              }
            }
          }
        }

        // Font Size
        Column {
          width: parent.width
          spacing: Style.space(7)

          PlainText {
            width: parent.width
            text: view.tr("settings.fontSize", "Font Size")
            color: Commons.Color.menu.text
            opacity: 0.88
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
            font.weight: Font.DemiBold
          }

          FocusScope {
            id: fontSizeGroup
            width: parent.width
            implicitHeight: fontSizeFlow.implicitHeight
            height: implicitHeight
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) view.ensureVisible(fontSizeGroup)

            Flow {
              id: fontSizeFlow
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: view.fontSizeOptions
                delegate: Rectangle {
                  id: fsPill
                  required property var modelData
                  readonly property string sizeId: modelData && modelData.id ? String(modelData.id) : "standard"
                  readonly property string sizeLabel: modelData && modelData.label ? String(modelData.label) : sizeId
                  readonly property bool isSelected: String(view.currentConfig.fontSize || "standard") === sizeId

                  width: Math.min(fsPillText.implicitWidth + Style.space(20), fontSizeFlow.width)
                  height: Math.max(Style.space(28), fsPillText.implicitHeight + Style.space(10))
                  radius: Style.cornerRadius
                  color: isSelected
                    ? Commons.Color.menu.selectedBackground
                    : (fsMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.08) : Util.alpha(Commons.Color.menu.text, 0.04))
                  border.width: Math.max(1, Style.space(1))
                  border.color: fontSizeGroup.activeFocus && isSelected
                    ? Commons.Color.accent
                    : (isSelected ? Commons.Color.menu.selectedText : Util.alpha(Commons.Color.menu.text, 0.16))

                  Behavior on color {
                    ColorAnimation {
                      duration: Style.duration(80)
                      easing.type: Easing.OutCubic
                    }
                  }

                  PlainText {
                    id: fsPillText
                    anchors.centerIn: parent
                    width: parent.width - Style.space(12)
                    horizontalAlignment: Text.AlignHCenter
                    text: fsPill.sizeLabel
                    color: fsPill.isSelected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: view.fontTokens.caption
                    font.weight: fsPill.isSelected ? Font.DemiBold : Font.Normal
                  }

                  MouseArea {
                    id: fsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      view.setFontSize(fsPill.sizeId)
                      fontSizeGroup.forceActiveFocus()
                    }
                  }
                }
              }
            }
          }
        }

        // External Bookmark Files
        Column {
          width: parent.width
          spacing: Style.space(7)

          PlainText {
            width: parent.width
            text: view.tr("settings.externalFiles", "External Bookmark Files")
            color: Commons.Color.menu.text
            opacity: 0.88
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
            font.weight: Font.DemiBold
          }

          PlainText {
            visible: view.externalFiles.length === 0
            width: parent.width
            text: view.tr("settings.externalFilesEmpty", "No external files configured.")
            color: Commons.Color.menu.text
            opacity: 0.55
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
          }

          Column {
            visible: view.externalFiles.length > 0
            width: parent.width
            spacing: Style.space(5)

            Repeater {
              id: externalFilesRepeater
              model: view.externalFiles

              delegate: Rectangle {
                id: extFileRow
                required property string modelData
                required property int index

                width: parent ? parent.width : Style.space(560)
                height: Style.space(32)
                radius: Style.cornerRadius
                activeFocusOnTab: true
                color: extFileRow.activeFocus
                  ? Util.alpha(Commons.Color.menu.text, 0.09)
                  : Util.alpha(Commons.Color.menu.text, 0.04)
                border.width: Math.max(1, Style.space(1))
                border.color: extFileRow.activeFocus
                  ? Commons.Color.urgent
                  : Util.alpha(Commons.Color.menu.text, 0.16)

                onActiveFocusChanged: if (activeFocus) view.ensureVisible(extFileRow)

                PlainText {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(10)
                  anchors.right: removeBtn.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  elide: Text.ElideMiddle
                  text: extFileRow.modelData
                  color: Commons.Color.menu.text
                  font.family: Style.font.family
                  font.pixelSize: view.fontTokens.caption
                }

                Rectangle {
                  id: removeBtn
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(22)
                  height: Style.space(22)
                  radius: Style.cornerRadius
                  color: (removeMouse.containsMouse || extFileRow.activeFocus)
                    ? Util.alpha(Commons.Color.urgent, 0.2)
                    : "transparent"
                  border.width: extFileRow.activeFocus ? Math.max(1, Style.space(1)) : 0
                  border.color: Commons.Color.urgent

                  PlainText {
                    anchors.centerIn: parent
                    text: "\u2715"
                    color: (removeMouse.containsMouse || extFileRow.activeFocus)
                      ? Commons.Color.urgent
                      : Commons.Color.menu.text
                    opacity: (removeMouse.containsMouse || extFileRow.activeFocus) ? 1.0 : 0.65
                    font.family: Style.font.family
                    font.pixelSize: view.fontTokens.caption
                  }

                  MouseArea {
                    id: removeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.removeExternalFile(extFileRow.index)
                  }
                }
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(8)

            Rectangle {
              id: externalInputBox
              width: parent.width - addExternalBtn.width - parent.spacing
              height: Style.space(32)
              radius: Style.cornerRadius
              color: Util.alpha(Commons.Color.menu.text, externalPathInput.activeFocus ? 0.09 : 0.05)
              border.width: Math.max(1, Style.space(1))
              border.color: externalPathInput.activeFocus
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.menu.text, 0.22)

              Behavior on border.color {
                ColorAnimation {
                  duration: Style.duration(80)
                  easing.type: Easing.OutCubic
                }
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: externalPathInput.forceActiveFocus()
              }

              PlainText {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: Text.AlignVCenter
                visible: externalPathInput.text.length === 0
                text: view.tr("settings.addExternalFile", "Add File Path\u2026")
                color: Commons.Color.menu.text
                opacity: 0.42
                font.family: Style.font.family
                font.pixelSize: view.fontTokens.caption
              }

              TextInput {
                id: externalPathInput
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Commons.Color.menu.text
                selectionColor: Util.alpha(Commons.Color.accent, 0.35)
                selectedTextColor: Commons.Color.menu.text
                font.family: Style.font.family
                font.pixelSize: view.fontTokens.caption
                clip: true
                selectByMouse: true
                activeFocusOnTab: true
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function(event) {
                  if (view.handleKey(event)) {
                    event.accepted = true
                  }
                }
                onTextEdited: if (view.externalPathError !== "") view.externalPathError = ""
                onActiveFocusChanged: if (activeFocus) view.ensureVisible(externalInputBox)
              }
            }

            Rectangle {
              id: addExternalBtn
              width: addExternalLabel.implicitWidth + Style.space(18)
              height: Style.space(32)
              radius: Style.cornerRadius
              activeFocusOnTab: true
              color: (addExternalMouse.containsMouse || addExternalBtn.activeFocus)
                ? Util.alpha(Commons.Color.accent, 0.25)
                : Util.alpha(Commons.Color.accent, 0.14)
              border.width: Math.max(1, Style.space(1))
              border.color: addExternalBtn.activeFocus
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.accent, 0.45)

              Behavior on color {
                ColorAnimation {
                  duration: Style.duration(80)
                  easing.type: Easing.OutCubic
                }
              }

              onActiveFocusChanged: if (activeFocus) view.ensureVisible(addExternalBtn)

              PlainText {
                id: addExternalLabel
                anchors.centerIn: parent
                text: "+ Add"
                color: Commons.Color.accent
                font.family: Style.font.menuFamily
                font.pixelSize: view.fontTokens.caption
                font.weight: Font.DemiBold
              }

              MouseArea {
                id: addExternalMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: view.addExternalFile()
              }
            }
          }

          PlainText {
            visible: view.externalPathError !== ""
            width: parent.width
            text: view.externalPathError
            color: Commons.Color.urgent
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.caption
          }
        }

        // Actions
        Flow {
          width: parent.width
          spacing: Style.space(8)

          Rectangle {
            id: rerunBtn
            width: rerunLabel.implicitWidth + Style.space(18)
            height: Math.max(Style.space(30), rerunLabel.implicitHeight + Style.space(10))
            radius: Style.cornerRadius
            activeFocusOnTab: true
            color: (rerunMouse.containsMouse || rerunBtn.activeFocus)
              ? Util.alpha(Commons.Color.menu.text, 0.12)
              : Util.alpha(Commons.Color.menu.text, 0.05)
            border.width: Math.max(1, Style.space(1))
            border.color: rerunBtn.activeFocus
              ? Commons.Color.accent
              : Util.alpha(Commons.Color.menu.text, 0.22)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
            }

            onActiveFocusChanged: if (activeFocus) view.ensureVisible(rerunBtn)

            PlainText {
              id: rerunLabel
              anchors.centerIn: parent
              text: view.tr("settings.rerunOnboarding", "Re-run Onboarding")
              color: Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: view.fontTokens.caption
              font.weight: Font.Medium
            }

            MouseArea {
              id: rerunMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: view.rerunOnboardingRequested()
            }
          }

          Rectangle {
            id: refreshBtn
            width: refreshLabel.implicitWidth + Style.space(18)
            height: Math.max(Style.space(30), refreshLabel.implicitHeight + Style.space(10))
            radius: Style.cornerRadius
            activeFocusOnTab: true
            color: (refreshMouse.containsMouse || refreshBtn.activeFocus)
              ? Util.alpha(Commons.Color.accent, 0.22)
              : Util.alpha(Commons.Color.accent, 0.12)
            border.width: Math.max(1, Style.space(1))
            border.color: refreshBtn.activeFocus
              ? Commons.Color.accent
              : Util.alpha(Commons.Color.accent, 0.4)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
            }

            onActiveFocusChanged: if (activeFocus) view.ensureVisible(refreshBtn)

            PlainText {
              id: refreshLabel
              anchors.centerIn: parent
              text: view.tr("settings.refreshSync", "Refresh Browser Sync (^R)")
              color: Commons.Color.accent
              font.family: Style.font.menuFamily
              font.pixelSize: view.fontTokens.caption
              font.weight: Font.Medium
            }

            MouseArea {
              id: refreshMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: view.refreshSyncRequested()
            }
          }

          Rectangle {
            id: rawConfigBtn
            width: rawConfigLabel.implicitWidth + Style.space(18)
            height: Math.max(Style.space(30), rawConfigLabel.implicitHeight + Style.space(10))
            radius: Style.cornerRadius
            activeFocusOnTab: true
            color: (rawConfigMouse.containsMouse || rawConfigBtn.activeFocus)
              ? Util.alpha(Commons.Color.menu.text, 0.12)
              : Util.alpha(Commons.Color.menu.text, 0.05)
            border.width: Math.max(1, Style.space(1))
            border.color: rawConfigBtn.activeFocus
              ? Commons.Color.accent
              : Util.alpha(Commons.Color.menu.text, 0.22)

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
            }

            onActiveFocusChanged: if (activeFocus) view.ensureVisible(rawConfigBtn)

            PlainText {
              id: rawConfigLabel
              anchors.centerIn: parent
              text: view.tr("settings.openRawConfig", "Open Raw Config (^O)")
              color: Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: view.fontTokens.caption
              font.weight: Font.Medium
            }

            MouseArea {
              id: rawConfigMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: view.editRawConfigRequested()
            }
          }
        }
      }
    }
  }

  Rectangle {
    id: footerDivider
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: footerBar.top
    height: 1
    color: Util.alpha(Commons.Color.menu.text, 0.12)
  }

  Item {
    id: footerBar
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Style.space(38)

    PlainText {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(16)
      anchors.right: footerBackHint.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      text: view.tr("settings.refreshSync", "Refresh Browser Sync (^R)") + "  \u00b7  " + view.tr("settings.openRawConfig", "Open Raw Config (^O)")
      color: Commons.Color.menu.text
      opacity: 0.55
      font.family: Style.font.menuFamily
      font.pixelSize: view.fontTokens.caption
    }

    PlainText {
      id: footerBackHint
      anchors.right: parent.right
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      text: view.tr("settings.back", "\u2190 Back (Esc)")
      color: Commons.Color.menu.text
      opacity: 0.55
      font.family: Style.font.menuFamily
      font.pixelSize: view.fontTokens.caption
    }
  }
}
