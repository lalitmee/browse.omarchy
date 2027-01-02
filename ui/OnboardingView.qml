import QtQuick
import Quickshell
import Quickshell.Io
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons

FocusScope {
  id: view

  property bool tabsOnly: false
  property var openers: []
  property var bookmarkSources: []
  property var translations: null
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title,
    heading: Style.font.heading
  })
  property real fontScale: 1.0
  property string selectedBrowser: "system"
  property var selectedSyncBrowsers: ({})
  property var connectedBrowsers: []
  readonly property var tabOpeners: _openersList.filter(function(opener) {
    return opener && opener.exec && ["google-chrome", "brave", "chromium", "vivaldi"].includes(opener.id)
      && !view.connectedBrowsers.some(browser => (browser.browserId === "chrome" ? "google-chrome" : browser.browserId) === opener.id)
  })
  property var selectedTabIds: []
  property var confirmedOpeners: []
  property string setupError: ""
  property bool includeStarters: true

  property var _openersList: []
  property var _sourcesList: []
  property bool _userPickedBrowser: false
  property var _userToggledSources: ({})

  signal completed(var result)
  signal skipped()

  Commons.Translations {
    id: localStrings
    directory: Qt.resolvedUrl("../i18n")
  }

  function tr(key, fallback) {
    var catalog = view.translations || localStrings
    return String(catalog.t(key, fallback))
  }

  function _normalizeOpeners(rawOpeners) {
    var list = Array.isArray(rawOpeners) ? rawOpeners : []
    if (list.length > 0) {
      return list.slice()
    }
    return [{
      id: "system",
      name: "System Default (Omarchy)",
      desktopId: "",
      exec: "omarchy-launch-browser",
      privateFlag: "--private"
    }]
  }

  function _copyBoolMap(srcMap) {
    var copy = ({})
    if (srcMap && typeof srcMap === "object") {
      var keys = Object.keys(srcMap)
      for (var i = 0; i < keys.length; i++) {
        copy[keys[i]] = Boolean(srcMap[keys[i]])
      }
    }
    return copy
  }

  function _applySources(rawSources, preserveUserToggles) {
    var list = Array.isArray(rawSources) ? rawSources.slice() : []
    view._sourcesList = list
    var nextMap = preserveUserToggles ? view._copyBoolMap(view.selectedSyncBrowsers) : ({})
    for (var i = 0; i < list.length; i++) {
      var src = list[i]
      if (!src || !src.id) continue
      var sid = String(src.id)
      if (!preserveUserToggles || !view._userToggledSources[sid]) {
        nextMap[sid] = Boolean(src.found)
      }
    }
    view.selectedSyncBrowsers = nextMap
  }

  function focusDefault() {
    bodyFlick.contentY = 0
    if (view.tabsOnly) {
      var first = tabRepeater.itemAt(0)
      var target = first || skipBtn
      target.forceActiveFocus()
    } else {
      defaultBrowserGroup.forceActiveFocus()
    }
  }

  function open(openersArg, bookmarkSourcesArg) {
    var rawOpeners = openersArg !== undefined ? openersArg : view.openers
    var rawSources = bookmarkSourcesArg !== undefined ? bookmarkSourcesArg : view.bookmarkSources
    view.selectedTabIds = []
    view.setupError = ""
    view._userPickedBrowser = false
    view._userToggledSources = ({})
    view._openersList = view._normalizeOpeners(rawOpeners)

    var hasSystem = false
    for (var i = 0; i < view._openersList.length; i++) {
      if (view._openersList[i] && view._openersList[i].id === "system") {
        hasSystem = true
        break
      }
    }
    view.selectedBrowser = hasSystem
      ? "system"
      : (view._openersList[0] && view._openersList[0].id ? String(view._openersList[0].id) : "system")

    view._applySources(rawSources, false)
    view.includeStarters = true
    view.focusDefault()
  }

  onOpenersChanged: {
    view._openersList = view._normalizeOpeners(view.openers)
    if (!view._userPickedBrowser) {
      var foundSelected = false
      for (var i = 0; i < view._openersList.length; i++) {
        if (view._openersList[i] && view._openersList[i].id === view.selectedBrowser) {
          foundSelected = true
          break
        }
      }
      if (!foundSelected && view._openersList.length > 0 && view._openersList[0].id) {
        view.selectedBrowser = String(view._openersList[0].id)
      }
    }
  }

  onBookmarkSourcesChanged: {
    view._applySources(view.bookmarkSources, true)
  }

  Component.onCompleted: {
    if (view._openersList.length === 0) {
      view._openersList = view._normalizeOpeners(view.openers)
    }
    if (view._sourcesList.length === 0 && Array.isArray(view.bookmarkSources) && view.bookmarkSources.length > 0) {
      view._applySources(view.bookmarkSources, false)
    }
  }

  function isSourceChecked(sourceId) {
    return Boolean(view.selectedSyncBrowsers && view.selectedSyncBrowsers[sourceId])
  }

  function toggleSource(sourceId) {
    var sid = String(sourceId || "")
    if (sid === "") return
    var toggled = view._copyBoolMap(view._userToggledSources)
    toggled[sid] = true
    view._userToggledSources = toggled

    var nextMap = view._copyBoolMap(view.selectedSyncBrowsers)
    nextMap[sid] = !Boolean(nextMap[sid])
    view.selectedSyncBrowsers = nextMap
  }

  function isOpenerDetected(sourceId) {
    var list = view._openersList
    for (var i = 0; i < list.length; i++) {
      if (list[i] && String(list[i].id) === String(sourceId)) {
        return true
      }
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

  function stepBrowser(delta) {
    var list = view._openersList
    if (!list || list.length === 0) return
    var idx = -1
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === view.selectedBrowser) {
        idx = i
        break
      }
    }
    var nextIdx = idx < 0 ? 0 : (idx + delta + list.length) % list.length
    if (list[nextIdx] && list[nextIdx].id) {
      view._userPickedBrowser = true
      view.selectedBrowser = String(list[nextIdx].id)
    }
  }

  function submit() {
    if (setupProcess.running) return
    view.confirmedOpeners = view.tabOpeners.filter(function(opener) {
      return view.selectedTabIds.includes(opener.id)
    })
    if (view.confirmedOpeners.length) {
      view.setupError = ""
      setupProcess.running = true
    } else {
      view.finishSetup()
    }
  }

  function setupCommand() {
    var args = [decodeURIComponent(Qt.resolvedUrl("../bin/browse").toString().replace(/^file:\/\//, "")), "tabs", "setup"]
    for (var opener of view.confirmedOpeners) {
      args.push("--browser", opener.id === "google-chrome" ? "chrome" : opener.id)
    }
    return args
  }

  Process {
    id: setupProcess
    command: view.setupCommand()
    stderr: StdioCollector { id: setupStderr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        view.setupError = view.tr("onboarding.tabSetupError", "Could not register Tab Bridge. Retry, or clear the browser choices to continue.")
        var detail = setupStderr.text.trim()
        if (detail.length) view.setupError += "\n" + detail
        return
      }
      for (var opener of view.confirmedOpeners) {
        Quickshell.execDetached([opener.exec, "https://chromewebstore.google.com/detail/browseomarchy-tab-bridge/mjamhggmckmeiglcdplfgpaaecggbjdf"])
      }
      view.finishSetup()
    }
  }

  enabled: !setupProcess.running

  function finishSetup() {
    view.completed({
      defaultBrowser: view.selectedBrowser || "system",
      syncBrowsers: view._copyBoolMap(view.selectedSyncBrowsers),
      includeStarters: Boolean(view.includeStarters)
    })
  }

  function skip() {
    view.skipped()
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
    var list = view.tabsOnly ? [] : [defaultBrowserGroup]
    for (var i = 0; i < sourceRepeater.count; i++) {
      var item = sourceRepeater.itemAt(i)
      if (item && item.visible && item.enabled) {
        list.push(item)
      }
    }
    if (!view.tabsOnly) list.push(starterRow)
    for (var j = 0; j < tabRepeater.count; j++) list.push(tabRepeater.itemAt(j))
    list.push(finishBtn, skipBtn)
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
      view.skip()
      return true
    }
    if (ctrl && !alt && !meta && (key === Qt.Key_Return || key === Qt.Key_Enter)) {
      view.submit()
      return true
    }
    if (!ctrl && !alt && !meta && (key === Qt.Key_Tab || key === Qt.Key_Backtab)) {
      var dir = (shift || key === Qt.Key_Backtab) ? -1 : 1
      return view.moveFocus(dir)
    }

    if (defaultBrowserGroup.activeFocus && !ctrl && !alt && !meta) {
      if (key === Qt.Key_Left || key === Qt.Key_Up) {
        view.stepBrowser(-1)
        return true
      }
      if (key === Qt.Key_Right || key === Qt.Key_Down || key === Qt.Key_Space) {
        view.stepBrowser(1)
        return true
      }
      if (key === Qt.Key_Return || key === Qt.Key_Enter) {
        return view.moveFocus(1)
      }
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Up || key === Qt.Key_Down)) {
      for (var i = 0; i < sourceRepeater.count; i++) {
        var rowItem = sourceRepeater.itemAt(i)
        if (rowItem && rowItem.activeFocus) {
          return view.moveFocus(key === Qt.Key_Up ? -1 : 1)
        }
      }
      if (starterRow.activeFocus) {
        return view.moveFocus(key === Qt.Key_Up ? -1 : 1)
      }
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Space || key === Qt.Key_Return || key === Qt.Key_Enter)) {
      for (var j = 0; j < sourceRepeater.count; j++) {
        var srcItem = sourceRepeater.itemAt(j)
        var srcData = j < view._sourcesList.length ? view._sourcesList[j] : null
        if (srcItem && srcItem.activeFocus && srcData && srcData.id) {
          view.toggleSource(String(srcData.id))
          return true
        }
      }
      if (starterRow.activeFocus) {
        view.includeStarters = !view.includeStarters
        return true
      }
      if (finishBtn.activeFocus) {
        view.submit()
        return true
      }
      if (skipBtn.activeFocus) {
        view.skip()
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
    height: Math.max(Style.space(64), titleCol.implicitHeight + Style.space(22))

    Column {
      id: titleCol
      anchors.left: parent.left
      anchors.right: headerSkipPill.left
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(18)
      anchors.rightMargin: Style.space(12)
      spacing: Style.space(3)

      PlainText {
        width: parent.width
        text: view.tabsOnly ? view.tr("tabs.connect", "Connect browsers") : view.tr("onboarding.title", "Welcome to browse.omarchy")
        color: Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: view.fontTokens.heading
        font.weight: Font.DemiBold
      }

      PlainText {
        width: parent.width
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        visible: !view.tabsOnly
        text: view.tr("onboarding.subtitle", "Choose your default browser and bookmark sources to get started.")
        color: Commons.Color.menu.text
        opacity: 0.65
        font.family: Style.font.menuFamily
        font.pixelSize: view.fontTokens.caption
      }
    }

    Rectangle {
      id: headerSkipPill
      anchors.right: parent.right
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      width: headerSkipLabel.implicitWidth + Style.space(14)
      height: Math.max(Style.space(24), headerSkipLabel.implicitHeight + Style.space(8))
      radius: Style.cornerRadius
      color: headerSkipMouse.containsMouse
        ? Util.alpha(Commons.Color.menu.text, 0.12)
        : "transparent"
      border.width: Math.max(1, Style.space(1))
      border.color: Util.alpha(Commons.Color.menu.text, 0.22)

      Behavior on color {
        ColorAnimation {
          duration: Style.duration(80)
          easing.type: Easing.OutCubic
        }
      }

      PlainText {
        id: headerSkipLabel
        anchors.centerIn: parent
        text: view.tr("onboarding.hintSkip", "Esc Skip")
        color: Commons.Color.menu.text
        opacity: 0.78
        font.family: Style.font.menuFamily
        font.pixelSize: view.fontTokens.caption
      }

      MouseArea {
        id: headerSkipMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: view.skip()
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
      height: sectionsCol.implicitHeight + Style.space(28)

      Column {
        id: sectionsCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Style.space(18)
        anchors.rightMargin: Style.space(18)
        anchors.topMargin: Style.space(14)
        spacing: Style.space(16)

        // 1. Default Browser for Opening Links
        Column {
          visible: !view.tabsOnly
          width: parent.width
          spacing: Style.space(8)

          PlainText {
            width: parent.width
            text: "1. " + view.tr("onboarding.defaultBrowserHeading", "Default Browser for Opening Links")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.body
            font.weight: Font.DemiBold
          }

          Rectangle {
            id: defaultBrowserGroup
            width: parent.width
            height: radioFlow.implicitHeight + Style.space(8)
            radius: Style.cornerRadius
            color: "transparent"
            border.width: defaultBrowserGroup.activeFocus ? Math.max(1, Style.space(1)) : 0
            border.color: defaultBrowserGroup.activeFocus
              ? Util.alpha(Commons.Color.accent, 0.65)
              : "transparent"
            activeFocusOnTab: true

            onActiveFocusChanged: if (activeFocus) view.ensureVisible(defaultBrowserGroup)

            Flow {
              id: radioFlow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(4)
              anchors.rightMargin: Style.space(4)
              spacing: Style.space(8)

              Repeater {
                model: view._openersList

                delegate: Rectangle {
                  id: radioPill
                  required property var modelData
                  readonly property string pillId: modelData && modelData.id ? String(modelData.id) : ""
                  readonly property string pillName: modelData && modelData.name ? String(modelData.name) : pillId
                  readonly property bool isChosen: view.selectedBrowser === pillId

                  width: Math.min(radioFlow.width, radioRow.implicitWidth + Style.space(18))
                  height: Math.max(Style.space(30), radioRow.implicitHeight + Style.space(10))
                  radius: Style.cornerRadius
                  color: isChosen
                    ? Commons.Color.menu.selectedBackground
                    : (radioMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.08) : Util.alpha(Commons.Color.menu.text, 0.04))
                  border.width: Math.max(1, Style.space(1))
                  border.color: isChosen
                    ? Commons.Color.accent
                    : Util.alpha(Commons.Color.menu.text, 0.22)

                  Behavior on color {
                    ColorAnimation {
                      duration: Style.duration(80)
                      easing.type: Easing.OutCubic
                    }
                  }

                  Row {
                    id: radioRow
                    anchors.centerIn: parent
                    spacing: Style.space(6)

                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(12)
                      height: Style.space(12)
                      radius: width / 2
                      color: "transparent"
                      border.width: Math.max(1, Style.space(1))
                      border.color: radioPill.isChosen
                        ? Commons.Color.accent
                        : Util.alpha(Commons.Color.menu.text, 0.45)

                      Rectangle {
                        visible: radioPill.isChosen
                        anchors.centerIn: parent
                        width: Style.space(6)
                        height: Style.space(6)
                        radius: width / 2
                        color: Commons.Color.accent
                      }
                    }

                    PlainText {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Math.min(implicitWidth, radioFlow.width - Style.space(42))
                      text: radioPill.pillName
                      color: radioPill.isChosen ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                      font.family: Style.font.menuFamily
                      font.pixelSize: view.fontTokens.caption
                      font.weight: radioPill.isChosen ? Font.DemiBold : Font.Normal
                    }
                  }

                  MouseArea {
                    id: radioMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      view._userPickedBrowser = true
                      view.selectedBrowser = radioPill.pillId
                      defaultBrowserGroup.forceActiveFocus()
                    }
                  }
                }
              }
            }
          }
        }

        // 2. Import Browser Bookmarks
        Column {
          visible: !view.tabsOnly
          width: parent.width
          spacing: Style.space(8)

          PlainText {
            width: parent.width
            text: "2. " + view.tr("onboarding.syncHeading", "Import Browser Bookmarks")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.body
            font.weight: Font.DemiBold
          }

          Column {
            width: parent.width
            spacing: Style.space(6)

            Repeater {
              id: sourceRepeater
              model: view._sourcesList

              delegate: Rectangle {
                id: sourceRow
                required property var modelData
                required property int index
                readonly property string sourceId: modelData && modelData.id ? String(modelData.id) : ""
                readonly property string sourceLabel: modelData && modelData.label ? String(modelData.label) : sourceId
                readonly property bool isFound: Boolean(modelData && modelData.found)
                readonly property bool isDetected: isFound || Boolean(modelData && modelData.installed) || view.isOpenerDetected(sourceId)
                readonly property bool isChecked: view.isSourceChecked(sourceId)
                readonly property string statusText: view.sourceStatusText(modelData)

                width: parent ? parent.width : Style.space(560)
                height: Math.max(Style.space(34), sourceContent.implicitHeight + Style.space(12))
                radius: Style.cornerRadius
                activeFocusOnTab: true
                color: sourceRow.activeFocus
                  ? Util.alpha(Commons.Color.menu.text, 0.09)
                  : (sourceMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.06) : Util.alpha(Commons.Color.menu.text, 0.03))
                border.width: Math.max(1, Style.space(1))
                border.color: sourceRow.activeFocus
                  ? Commons.Color.accent
                  : (sourceRow.isChecked ? Util.alpha(Commons.Color.accent, 0.45) : Util.alpha(Commons.Color.menu.text, 0.16))
                opacity: sourceRow.isFound ? 1.0 : (sourceRow.isDetected ? 0.78 : 0.58)

                Behavior on color {
                  ColorAnimation {
                    duration: Style.duration(80)
                    easing.type: Easing.OutCubic
                  }
                }

                onActiveFocusChanged: if (activeFocus) view.ensureVisible(sourceRow)

                Item {
                  id: sourceContent
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  implicitHeight: Math.max(sourceCheckBox.height, sourceTitle.implicitHeight)

                  Rectangle {
                    id: sourceCheckBox
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(16)
                    height: Style.space(16)
                    radius: Math.max(2, Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(4)) : 0)
                    color: sourceRow.isChecked ? Commons.Color.accent : "transparent"
                    border.width: Math.max(1, Style.space(1))
                    border.color: sourceRow.isChecked
                      ? Commons.Color.accent
                      : Util.alpha(Commons.Color.menu.text, 0.42)

                    PlainText {
                      visible: sourceRow.isChecked
                      anchors.centerIn: parent
                      text: "\u2713"
                      color: Commons.Color.menu.background
                      font.family: Style.font.family
                      font.pixelSize: view.fontTokens.caption
                      font.weight: Font.Bold
                    }
                  }

                  PlainText {
                    id: sourceTitle
                    anchors.left: sourceCheckBox.right
                    anchors.leftMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Style.space(150))
                    text: sourceRow.sourceLabel
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: view.fontTokens.body
                    font.weight: sourceRow.isChecked ? Font.Medium : Font.Normal
                  }

                  PlainText {
                    anchors.left: sourceTitle.right
                    anchors.leftMargin: Style.space(10)
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: sourceRow.statusText
                    color: sourceRow.isFound ? Commons.Color.accent : Commons.Color.menu.text
                    opacity: sourceRow.isFound ? 0.95 : 0.65
                    font.family: Style.font.family
                    font.pixelSize: view.fontTokens.caption
                  }
                }

                MouseArea {
                  id: sourceMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    view.toggleSource(sourceRow.sourceId)
                    sourceRow.forceActiveFocus()
                  }
                }
              }
            }
          }
        }

        // 3. Starter Quicklinks
        Column {
          visible: !view.tabsOnly
          width: parent.width
          spacing: Style.space(8)

          PlainText {
            width: parent.width
            text: "3. Starter Quicklinks"
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: view.fontTokens.body
            font.weight: Font.DemiBold
          }

          Rectangle {
            id: starterRow
            width: parent.width
            height: Math.max(Style.space(36), starterText.implicitHeight + Style.space(14))
            radius: Style.cornerRadius
            activeFocusOnTab: true
            color: starterRow.activeFocus
              ? Util.alpha(Commons.Color.menu.text, 0.09)
              : (starterMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.06) : Util.alpha(Commons.Color.menu.text, 0.03))
            border.width: Math.max(1, Style.space(1))
            border.color: starterRow.activeFocus
              ? Commons.Color.accent
              : (view.includeStarters ? Util.alpha(Commons.Color.accent, 0.45) : Util.alpha(Commons.Color.menu.text, 0.16))

            Behavior on color {
              ColorAnimation {
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
            }

            onActiveFocusChanged: if (activeFocus) view.ensureVisible(starterRow)

            Rectangle {
              id: starterCheckBox
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(16)
              height: Style.space(16)
              radius: Math.max(2, Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(4)) : 0)
              color: view.includeStarters ? Commons.Color.accent : "transparent"
              border.width: Math.max(1, Style.space(1))
              border.color: view.includeStarters
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.menu.text, 0.42)

              PlainText {
                visible: view.includeStarters
                anchors.centerIn: parent
                text: "\u2713"
                color: Commons.Color.menu.background
                font.family: Style.font.family
                font.pixelSize: view.fontTokens.caption
                font.weight: Font.Bold
              }
            }

            PlainText {
              id: starterText
              anchors.left: starterCheckBox.right
              anchors.leftMargin: Style.space(10)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              wrapMode: Text.WordWrap
              elide: Text.ElideNone
              text: view.tr("onboarding.starterCheckbox", "Seed 30 starter search, Gmail, and Omarchy quicklinks")
              color: Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: view.fontTokens.body
            }

            MouseArea {
              id: starterMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                view.includeStarters = !view.includeStarters
                starterRow.forceActiveFocus()
              }
            }
          }
        }

        Column {
          width: parent.width
          visible: view.tabsOnly || view.tabOpeners.length > 0
          spacing: Style.space(6)

          PlainText {
            text: view.tr("onboarding.tabsHeading", "Search your open tabs")
            font.pixelSize: view.fontTokens.body
            font.weight: Font.DemiBold
          }
          PlainText {
            width: parent.width
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            font.pixelSize: view.fontTokens.caption
            text: view.tabsOnly && !view.tabOpeners.length
              ? (view.connectedBrowsers.length ? view.tr("tabs.noAdditionalBrowser", "No additional supported browser detected.") : view.tr("tabs.noSupportedBrowser", "No supported browser detected. Install Google Chrome, Brave, Vivaldi, or Chromium, then reopen Browse."))
              : view.tr("onboarding.tabsConsent", "Press Ctrl+T in Browse to find a tab by title or URL and jump to its window. Tab Bridge shares these details locally. Choose browsers below and finish setup to open their extension store pages, then approve installation in each browser. Leave all unchecked to skip.")
          }
          Repeater {
            id: tabRepeater
            model: view.tabOpeners
            delegate: Controls.CheckBox {
              required property var modelData
              text: modelData.name
              checked: view.selectedTabIds.includes(modelData.id)
              font.pixelSize: view.fontTokens.body
              palette.windowText: Commons.Color.menu.text
              onToggled: {
                var ids = view.selectedTabIds.filter(id => id !== modelData.id)
                view.selectedTabIds = checked ? ids.concat([modelData.id]) : ids
              }
              onActiveFocusChanged: if (activeFocus) view.ensureVisible(this)
            }
          }
          PlainText {
            width: parent.width
            visible: view.setupError !== ""
            text: view.setupError
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            font.pixelSize: view.fontTokens.caption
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
    height: Style.space(44)

    Row {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Rectangle {
        id: skipBtn
        anchors.verticalCenter: parent.verticalCenter
        width: skipLabel.implicitWidth + Style.space(16)
        height: Math.max(Style.space(28), skipLabel.implicitHeight + Style.space(8))
        radius: Style.cornerRadius
        activeFocusOnTab: true
        color: (skipMouse.containsMouse || skipBtn.activeFocus)
          ? Util.alpha(Commons.Color.menu.text, 0.12)
          : "transparent"
        border.width: Math.max(1, Style.space(1))
        border.color: skipBtn.activeFocus
          ? Commons.Color.accent
          : Util.alpha(Commons.Color.menu.text, 0.25)

        Behavior on color {
          ColorAnimation {
            duration: Style.duration(80)
            easing.type: Easing.OutCubic
          }
        }

        PlainText {
          id: skipLabel
          anchors.centerIn: parent
          text: view.tr("onboarding.hintSkip", "Esc Skip")
          color: Commons.Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: view.fontTokens.caption
        }

        MouseArea {
          id: skipMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: view.skip()
        }
      }

      Rectangle {
        id: finishBtn
        anchors.verticalCenter: parent.verticalCenter
        width: finishLabel.implicitWidth + Style.space(18)
        height: Math.max(Style.space(28), finishLabel.implicitHeight + Style.space(8))
        radius: Style.cornerRadius
        activeFocusOnTab: true
        color: (finishMouse.containsMouse || finishBtn.activeFocus)
          ? Util.alpha(Commons.Color.accent, 0.3)
          : Util.alpha(Commons.Color.accent, 0.18)
        border.width: Math.max(1, Style.space(1))
        border.color: Commons.Color.accent

        Behavior on color {
          ColorAnimation {
            duration: Style.duration(80)
            easing.type: Easing.OutCubic
          }
        }

        PlainText {
          id: finishLabel
          anchors.centerIn: parent
          text: view.selectedTabIds.length ? view.tr("onboarding.finishTabs", "Finish and open store pages") : view.tr("onboarding.hintFinish", "^\u21B5 Finish Setup")
          color: Commons.Color.accent
          font.family: Style.font.menuFamily
          font.pixelSize: view.fontTokens.caption
          font.weight: Font.DemiBold
        }

        MouseArea {
          id: finishMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: view.submit()
        }
      }
    }
  }
}
