import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../core/Schema.js" as Schema

FocusScope {
  id: form

  property var openers: []
  property var translations: null
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title
  })
  property real fontScale: 1.0
  property string mode: "create"
  property int editIndex: -1
  property string selectedBrowser: "default"
  property string errorMessage: ""
  property int _lastUrlCursor: -1

  readonly property string titleText: titleInput.text
  readonly property string urlText: urlInput.text
  readonly property string promptText: promptInput.text
  readonly property string aliasText: aliasInput.text
  readonly property string tagsText: tagsInput.text
  readonly property bool isParameterized: Schema.hasInputPlaceholder(form.urlText)

  readonly property var browserOptions: {
    var out = [{
      id: "default",
      name: form.tr("search.browserDefault", "Default")
    }]
    var seen = { "default": true }
    var list = Array.isArray(form.openers) ? form.openers : []
    for (var i = 0; i < list.length; i++) {
      var item = list[i]
      if (!item || !item.id) continue
      var bid = String(item.id).trim()
      if (bid === "" || seen[bid]) continue
      seen[bid] = true
      out.push({
        id: bid,
        name: item.name ? String(item.name) : bid
      })
    }
    var cur = String(form.selectedBrowser || "").trim()
    if (cur !== "" && !seen[cur]) {
      out.push({ id: cur, name: cur })
    }
    return out
  }

  signal saved(int index, var entry)
  signal editRawRequested()
  signal cancelled()

  Commons.Translations {
    id: localStrings
    directory: Qt.resolvedUrl("../i18n")
  }

  function tr(key, fallback) {
    var catalog = form.translations || localStrings
    return String(catalog.t(key, fallback))
  }

  function modeHeading() {
    if (form.mode === "edit") return form.tr("form.editTitle", "Edit Bookmark")
    if (form.mode === "pin") return form.tr("form.pinTitle", "Pin Copy to Global")
    return form.tr("form.createTitle", "New Bookmark")
  }

  function parseTags(raw) {
    var parts = String(raw || "").split(",")
    var out = []
    var seen = ({})
    for (var i = 0; i < parts.length; i++) {
      var tag = parts[i].trim()
      if (tag !== "" && !seen[tag]) {
        seen[tag] = true
        out.push(tag)
      }
    }
    return out
  }

  function focusDefault() {
    bodyFlick.contentY = 0
    titleInput.cursorPosition = titleInput.text.length
    titleInput.forceActiveFocus()
  }

  function _populateFromEntry(entry) {
    var e = (entry && typeof entry === "object") ? entry : ({})
    titleInput.text = e.title ? String(e.title) : ""
    urlInput.text = e.url ? String(e.url) : ""
    promptInput.text = e.prompt ? String(e.prompt) : ""
    var rawBrowser = e.browser ? String(e.browser).trim() : ""
    form.selectedBrowser = rawBrowser !== "" ? rawBrowser : "default"
    aliasInput.text = e.alias ? String(e.alias) : ""
    if (Array.isArray(e.tags)) {
      tagsInput.text = e.tags.join(", ")
    } else if (typeof e.tags === "string") {
      tagsInput.text = e.tags
    } else {
      tagsInput.text = ""
    }
    form._lastUrlCursor = urlInput.text.length
    form.errorMessage = ""
  }

  function loadForCreate() {
    form.mode = "create"
    form.editIndex = -1
    form._populateFromEntry(null)
    form.focusDefault()
  }

  function loadForEdit(index, entry) {
    form.mode = "edit"
    form.editIndex = (typeof index === "number" && isFinite(index)) ? Math.floor(index) : -1
    form._populateFromEntry(entry)
    form.focusDefault()
  }

  function loadForPinCopy(entry) {
    form.mode = "pin"
    form.editIndex = -1
    form._populateFromEntry(entry)
    form.focusDefault()
  }

  function setError(message) {
    form.errorMessage = String(message || "")
  }

  function insertInputPlaceholder() {
    var current = String(urlInput.text || "")
    var token = "{input}"
    var selStart = urlInput.selectionStart
    var selEnd = urlInput.selectionEnd
    var hasSelection = urlInput.activeFocus && selStart !== selEnd
    var pos = current.length

    if (hasSelection) {
      var low = Math.min(selStart, selEnd)
      var high = Math.max(selStart, selEnd)
      urlInput.text = current.slice(0, low) + token + current.slice(high)
      pos = low + token.length
    } else {
      var anchorPos = urlInput.activeFocus
        ? urlInput.cursorPosition
        : (form._lastUrlCursor >= 0 && form._lastUrlCursor <= current.length
          ? form._lastUrlCursor
          : current.length)
      urlInput.text = current.slice(0, anchorPos) + token + current.slice(anchorPos)
      pos = anchorPos + token.length
    }

    form._lastUrlCursor = pos
    form.errorMessage = ""
    urlInput.forceActiveFocus()
    urlInput.cursorPosition = pos
    form.ensureVisible(urlBox)
  }

  function stepBrowser(delta) {
    var opts = form.browserOptions
    if (!opts || opts.length === 0) return
    var idx = -1
    for (var i = 0; i < opts.length; i++) {
      if (opts[i].id === form.selectedBrowser) {
        idx = i
        break
      }
    }
    var nextIdx = idx < 0 ? 0 : (idx + delta + opts.length) % opts.length
    form.selectedBrowser = opts[nextIdx].id
  }

  function submit() {
    var candidate = {
      title: titleInput.text,
      url: urlInput.text,
      prompt: form.isParameterized ? promptInput.text : "",
      browser: form.selectedBrowser,
      alias: aliasInput.text,
      tags: form.parseTags(tagsInput.text)
    }
    var res = Schema.validateBookmarkInput(candidate)
    if (!res.ok) {
      if (String(titleInput.text || "").trim() === "") {
        form.errorMessage = form.tr("form.errorTitleRequired", res.error)
        titleInput.forceActiveFocus()
        form.ensureVisible(titleBox)
      } else {
        form.errorMessage = String(urlInput.text || "").trim() === ""
          ? res.error
          : form.tr("form.errorUrlInvalid", res.error)
        urlInput.forceActiveFocus()
        form.ensureVisible(urlBox)
      }
      return false
    }
    form.errorMessage = ""
    form.saved(form.editIndex, res.value)
    return true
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
    var list = [titleInput, urlInput, insertInputBtn]
    if (form.isParameterized) {
      list.push(promptInput)
    }
    list.push(browserGroup, aliasInput, tagsInput, saveBtn, rawBtn, cancelBtn)
    return list
  }

  function moveFocus(delta) {
    var list = form.focusableControls()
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
    form.ensureVisible(target)
    return true
  }

  function handleKey(event) {
    if (!form.visible) return false
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var alt = (event.modifiers & Qt.AltModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var meta = (event.modifiers & Qt.MetaModifier) !== 0
    var key = event.key

    if (key === Qt.Key_Escape) {
      form.cancelled()
      return true
    }
    if (ctrl && !alt && !meta && (key === Qt.Key_Return || key === Qt.Key_Enter)) {
      form.submit()
      return true
    }
    if (ctrl && !alt && !shift && !meta && key === Qt.Key_O) {
      form.editRawRequested()
      return true
    }
    if (!ctrl && !alt && !meta && (key === Qt.Key_Tab || key === Qt.Key_Backtab)) {
      var dir = (shift || key === Qt.Key_Backtab) ? -1 : 1
      return form.moveFocus(dir)
    }

    if (browserGroup.activeFocus && !ctrl && !alt && !meta) {
      if (key === Qt.Key_Left || key === Qt.Key_Up) {
        form.stepBrowser(-1)
        return true
      }
      if (key === Qt.Key_Right || key === Qt.Key_Down || key === Qt.Key_Space) {
        form.stepBrowser(1)
        return true
      }
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space)) {
      if (insertInputBtn.activeFocus) {
        form.insertInputPlaceholder()
        return true
      }
      if (backBtn.activeFocus || cancelBtn.activeFocus) {
        form.cancelled()
        return true
      }
      if (saveBtn.activeFocus) {
        form.submit()
        return true
      }
      if (rawBtn.activeFocus) {
        form.editRawRequested()
        return true
      }
    }

    if (!ctrl && !alt && !meta && (key === Qt.Key_Return || key === Qt.Key_Enter)) {
      if (titleInput.activeFocus || urlInput.activeFocus || promptInput.activeFocus || aliasInput.activeFocus || tagsInput.activeFocus) {
        return form.moveFocus(1)
      }
    }

    return false
  }

  implicitWidth: Style.space(640)
  implicitHeight: Style.space(470)

  Keys.onPressed: function(event) {
    if (form.handleKey(event)) {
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
        text: form.tr("form.back", "\u2190 Back (Esc)")
        color: Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: form.fontTokens.caption
        font.weight: Font.Medium
      }

      MouseArea {
        id: backMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: form.cancelled()
      }
    }

    PlainText {
      anchors.left: backBtn.right
      anchors.leftMargin: Style.space(12)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      text: form.modeHeading()
      color: Commons.Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: form.fontTokens.title
      font.weight: Font.DemiBold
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
      height: formColumn.implicitHeight + Style.space(28)

      Column {
        id: formColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Style.space(16)
        anchors.rightMargin: Style.space(16)
        anchors.topMargin: Style.space(14)
        spacing: Style.space(12)

        Rectangle {
          id: errorBanner
          visible: form.errorMessage !== ""
          width: parent.width
          height: errorText.implicitHeight + Style.space(14)
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.urgent, 0.14)
          border.width: Math.max(1, Style.space(1))
          border.color: Util.alpha(Commons.Color.urgent, 0.55)

          PlainText {
            id: errorText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: form.errorMessage
            color: Commons.Color.urgent
            font.family: Style.font.menuFamily
            font.pixelSize: form.fontTokens.body
            font.weight: Font.Medium
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(5)

          PlainText {
            width: parent.width
            text: form.tr("form.fieldTitle", "Title")
            color: Commons.Color.menu.text
            opacity: 0.85
            font.family: Style.font.menuFamily
            font.pixelSize: form.fontTokens.caption
            font.weight: Font.DemiBold
          }

          Rectangle {
            id: titleBox
            width: parent.width
            height: Style.space(Math.round(34 * Math.max(1, form.fontScale)))
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.menu.text, titleInput.activeFocus ? 0.09 : 0.05)
            border.width: Math.max(1, Style.space(1))
            border.color: titleInput.activeFocus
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
              onClicked: titleInput.forceActiveFocus()
            }

            PlainText {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              verticalAlignment: Text.AlignVCenter
              visible: titleInput.text.length === 0
              text: form.tr("form.fieldTitlePlaceholder", "e.g. Search GitHub repositories")
              color: Commons.Color.menu.text
              opacity: 0.42
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.body
            }

            TextInput {
              id: titleInput
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              verticalAlignment: TextInput.AlignVCenter
              color: Commons.Color.menu.text
              selectionColor: Util.alpha(Commons.Color.accent, 0.35)
              selectedTextColor: Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.body
              clip: true
              selectByMouse: true
              activeFocusOnTab: true
              Keys.priority: Keys.BeforeItem
              Keys.onPressed: function(event) {
                if (form.handleKey(event)) {
                  event.accepted = true
                }
              }
              onTextEdited: if (form.errorMessage !== "") form.errorMessage = ""
              onActiveFocusChanged: if (activeFocus) form.ensureVisible(titleBox)
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(5)

          Item {
            width: parent.width
            height: Math.max(urlFieldLabel.implicitHeight, insertInputBtn.height)

            PlainText {
              id: urlFieldLabel
              anchors.left: parent.left
              anchors.right: insertInputBtn.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              text: form.tr("form.fieldUrl", "URL / Link Template")
              color: Commons.Color.menu.text
              opacity: 0.85
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.caption
              font.weight: Font.DemiBold
            }

            Rectangle {
              id: insertInputBtn
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: insertInputText.implicitWidth + Style.space(14)
              height: Math.max(Style.space(22), insertInputText.implicitHeight + Style.space(6))
              radius: Style.cornerRadius
              activeFocusOnTab: true
              color: (insertMouse.containsMouse || insertInputBtn.activeFocus)
                ? Util.alpha(Commons.Color.accent, 0.24)
                : Util.alpha(Commons.Color.accent, 0.14)
              border.width: Math.max(1, Style.space(1))
              border.color: insertInputBtn.activeFocus
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.accent, 0.45)

              Behavior on color {
                ColorAnimation {
                  duration: Style.duration(80)
                  easing.type: Easing.OutCubic
                }
              }

              PlainText {
                id: insertInputText
                anchors.centerIn: parent
                text: form.tr("form.insertInput", "+ Insert {input}")
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: form.fontTokens.caption
                font.weight: Font.Medium
              }

              MouseArea {
                id: insertMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: form.insertInputPlaceholder()
              }

              onActiveFocusChanged: if (activeFocus) form.ensureVisible(insertInputBtn)
            }
          }

          Rectangle {
            id: urlBox
            width: parent.width
            height: Style.space(Math.round(34 * Math.max(1, form.fontScale)))
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.menu.text, urlInput.activeFocus ? 0.09 : 0.05)
            border.width: Math.max(1, Style.space(1))
            border.color: urlInput.activeFocus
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
              onClicked: urlInput.forceActiveFocus()
            }

            PlainText {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              verticalAlignment: Text.AlignVCenter
              visible: urlInput.text.length === 0
              text: form.tr("form.fieldUrlPlaceholder", "https://example.com/search?q={input}")
              color: Commons.Color.menu.text
              opacity: 0.42
              font.family: Style.font.family
              font.pixelSize: form.fontTokens.body
            }

            TextInput {
              id: urlInput
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              verticalAlignment: TextInput.AlignVCenter
              color: Commons.Color.menu.text
              selectionColor: Util.alpha(Commons.Color.accent, 0.35)
              selectedTextColor: Commons.Color.menu.text
              font.family: Style.font.family
              font.pixelSize: form.fontTokens.body
              clip: true
              selectByMouse: true
              activeFocusOnTab: true
              Keys.priority: Keys.BeforeItem
              Keys.onPressed: function(event) {
                if (form.handleKey(event)) {
                  event.accepted = true
                }
              }
              onCursorPositionChanged: {
                if (activeFocus) {
                  form._lastUrlCursor = cursorPosition
                }
              }
              onTextEdited: if (form.errorMessage !== "") form.errorMessage = ""
              onActiveFocusChanged: if (activeFocus) form.ensureVisible(urlBox)
            }
          }
        }

        Column {
          id: promptSection
          visible: form.isParameterized
          width: parent.width
          spacing: Style.space(5)

          PlainText {
            width: parent.width
            text: form.tr("form.fieldPrompt", "Prompt Label")
            color: Commons.Color.menu.text
            opacity: 0.85
            font.family: Style.font.menuFamily
            font.pixelSize: form.fontTokens.caption
            font.weight: Font.DemiBold
          }

          Rectangle {
            id: promptBox
            width: parent.width
            height: Style.space(Math.round(34 * Math.max(1, form.fontScale)))
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.menu.text, promptInput.activeFocus ? 0.09 : 0.05)
            border.width: Math.max(1, Style.space(1))
            border.color: promptInput.activeFocus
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
              onClicked: promptInput.forceActiveFocus()
            }

            PlainText {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              verticalAlignment: Text.AlignVCenter
              visible: promptInput.text.length === 0
              text: form.tr("form.fieldPromptPlaceholder", "Enter query\u2026")
              color: Commons.Color.menu.text
              opacity: 0.42
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.body
            }

            TextInput {
              id: promptInput
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              verticalAlignment: TextInput.AlignVCenter
              color: Commons.Color.menu.text
              selectionColor: Util.alpha(Commons.Color.accent, 0.35)
              selectedTextColor: Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.body
              clip: true
              selectByMouse: true
              activeFocusOnTab: true
              Keys.priority: Keys.BeforeItem
              Keys.onPressed: function(event) {
                if (form.handleKey(event)) {
                  event.accepted = true
                }
              }
              onActiveFocusChanged: if (activeFocus) form.ensureVisible(promptBox)
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(6)

          PlainText {
            width: parent.width
            text: form.tr("form.fieldBrowser", "Open With")
            color: Commons.Color.menu.text
            opacity: 0.85
            font.family: Style.font.menuFamily
            font.pixelSize: form.fontTokens.caption
            font.weight: Font.DemiBold
          }

          Rectangle {
            id: browserGroup
            width: parent.width
            height: browserFlow.implicitHeight + Style.space(8)
            radius: Style.cornerRadius
            color: "transparent"
            border.width: browserGroup.activeFocus ? Math.max(1, Style.space(1)) : 0
            border.color: browserGroup.activeFocus
              ? Util.alpha(Commons.Color.accent, 0.65)
              : "transparent"
            activeFocusOnTab: true

            onActiveFocusChanged: if (activeFocus) form.ensureVisible(browserGroup)

            Flow {
              id: browserFlow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(4)
              anchors.rightMargin: Style.space(4)
              spacing: Style.space(6)

              Repeater {
                model: form.browserOptions

                delegate: Rectangle {
                  id: browserPill
                  required property var modelData
                  readonly property string pillId: modelData && modelData.id ? String(modelData.id) : ""
                  readonly property string pillName: modelData && modelData.name ? String(modelData.name) : pillId
                  readonly property bool isChosen: form.selectedBrowser === pillId

                  width: Math.min(browserFlow.width, pillLabel.implicitWidth + Style.space(18))
                  height: Math.max(Style.space(28), pillLabel.implicitHeight + Style.space(10))
                  radius: Style.cornerRadius
                  color: isChosen
                    ? Commons.Color.menu.selectedBackground
                    : (pillMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.08) : Util.alpha(Commons.Color.menu.text, 0.04))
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
                    id: pillLabel
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, browserPill.width - Style.space(14))
                    text: browserPill.pillName
                    color: browserPill.isChosen ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: form.fontTokens.caption
                    font.weight: browserPill.isChosen ? Font.DemiBold : Font.Normal
                  }

                  MouseArea {
                    id: pillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      form.selectedBrowser = browserPill.pillId
                      browserGroup.forceActiveFocus()
                    }
                  }
                }
              }
            }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(12)

          Column {
            width: Math.floor((parent.width - parent.spacing) * 0.38)
            spacing: Style.space(5)

            PlainText {
              width: parent.width
              text: form.tr("form.fieldAlias", "Alias (optional)")
              color: Commons.Color.menu.text
              opacity: 0.85
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.caption
              font.weight: Font.DemiBold
            }

            Rectangle {
              id: aliasBox
              width: parent.width
              height: Style.space(Math.round(34 * Math.max(1, form.fontScale)))
              radius: Style.cornerRadius
              color: Util.alpha(Commons.Color.menu.text, aliasInput.activeFocus ? 0.09 : 0.05)
              border.width: Math.max(1, Style.space(1))
              border.color: aliasInput.activeFocus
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
                onClicked: aliasInput.forceActiveFocus()
              }

              PlainText {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: Text.AlignVCenter
                visible: aliasInput.text.length === 0
                text: form.tr("form.fieldAliasPlaceholder", "e.g. gh")
                color: Commons.Color.menu.text
                opacity: 0.42
                font.family: Style.font.family
                font.pixelSize: form.fontTokens.body
              }

              TextInput {
                id: aliasInput
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Commons.Color.menu.text
                selectionColor: Util.alpha(Commons.Color.accent, 0.35)
                selectedTextColor: Commons.Color.menu.text
                font.family: Style.font.family
                font.pixelSize: form.fontTokens.body
                clip: true
                selectByMouse: true
                activeFocusOnTab: true
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function(event) {
                  if (form.handleKey(event)) {
                    event.accepted = true
                  }
                }
                onActiveFocusChanged: if (activeFocus) form.ensureVisible(aliasBox)
              }
            }
          }

          Column {
            width: parent.width - Math.floor((parent.width - parent.spacing) * 0.38) - parent.spacing
            spacing: Style.space(5)

            PlainText {
              width: parent.width
              text: form.tr("form.fieldTags", "Tags (comma-separated, optional)")
              color: Commons.Color.menu.text
              opacity: 0.85
              font.family: Style.font.menuFamily
              font.pixelSize: form.fontTokens.caption
              font.weight: Font.DemiBold
            }

            Rectangle {
              id: tagsBox
              width: parent.width
              height: Style.space(Math.round(34 * Math.max(1, form.fontScale)))
              radius: Style.cornerRadius
              color: Util.alpha(Commons.Color.menu.text, tagsInput.activeFocus ? 0.09 : 0.05)
              border.width: Math.max(1, Style.space(1))
              border.color: tagsInput.activeFocus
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
                onClicked: tagsInput.forceActiveFocus()
              }

              PlainText {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: Text.AlignVCenter
                visible: tagsInput.text.length === 0
                text: form.tr("form.fieldTagsPlaceholder", "e.g. dev, search")
                color: Commons.Color.menu.text
                opacity: 0.42
                font.family: Style.font.menuFamily
                font.pixelSize: form.fontTokens.body
              }

              TextInput {
                id: tagsInput
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Commons.Color.menu.text
                selectionColor: Util.alpha(Commons.Color.accent, 0.35)
                selectedTextColor: Commons.Color.menu.text
                font.family: Style.font.menuFamily
                font.pixelSize: form.fontTokens.body
                clip: true
                selectByMouse: true
                activeFocusOnTab: true
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function(event) {
                  if (form.handleKey(event)) {
                    event.accepted = true
                  }
                }
                onActiveFocusChanged: if (activeFocus) form.ensureVisible(tagsBox)
              }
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
    height: Style.space(42)

    Row {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(14)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Rectangle {
        id: rawBtn
        anchors.verticalCenter: parent.verticalCenter
        width: rawLabel.implicitWidth + Style.space(16)
        height: Math.max(Style.space(26), rawLabel.implicitHeight + Style.space(8))
        radius: Style.cornerRadius
        activeFocusOnTab: true
        color: (rawMouse.containsMouse || rawBtn.activeFocus)
          ? Util.alpha(Commons.Color.menu.text, 0.12)
          : "transparent"
        border.width: Math.max(1, Style.space(1))
        border.color: rawBtn.activeFocus
          ? Commons.Color.accent
          : Util.alpha(Commons.Color.menu.text, 0.22)

        Behavior on color {
          ColorAnimation {
            duration: Style.duration(80)
            easing.type: Easing.OutCubic
          }
        }

        PlainText {
          id: rawLabel
          anchors.centerIn: parent
          text: form.tr("form.hintEditRaw", "^O Edit Raw JSON")
          color: Commons.Color.menu.text
          opacity: 0.85
          font.family: Style.font.menuFamily
          font.pixelSize: form.fontTokens.caption
        }

        MouseArea {
          id: rawMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: form.editRawRequested()
        }
      }
    }

    Row {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(14)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Rectangle {
        id: cancelBtn
        anchors.verticalCenter: parent.verticalCenter
        width: cancelLabel.implicitWidth + Style.space(16)
        height: Math.max(Style.space(26), cancelLabel.implicitHeight + Style.space(8))
        radius: Style.cornerRadius
        activeFocusOnTab: true
        color: (cancelMouse.containsMouse || cancelBtn.activeFocus)
          ? Util.alpha(Commons.Color.menu.text, 0.12)
          : "transparent"
        border.width: Math.max(1, Style.space(1))
        border.color: cancelBtn.activeFocus
          ? Commons.Color.accent
          : Util.alpha(Commons.Color.menu.text, 0.25)

        Behavior on color {
          ColorAnimation {
            duration: Style.duration(80)
            easing.type: Easing.OutCubic
          }
        }

        PlainText {
          id: cancelLabel
          anchors.centerIn: parent
          text: form.tr("form.hintCancel", "Esc Cancel")
          color: Commons.Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: form.fontTokens.caption
        }

        MouseArea {
          id: cancelMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: form.cancelled()
        }
      }

      Rectangle {
        id: saveBtn
        anchors.verticalCenter: parent.verticalCenter
        width: saveLabel.implicitWidth + Style.space(18)
        height: Math.max(Style.space(26), saveLabel.implicitHeight + Style.space(8))
        radius: Style.cornerRadius
        activeFocusOnTab: true
        color: (saveMouse.containsMouse || saveBtn.activeFocus)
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
          id: saveLabel
          anchors.centerIn: parent
          text: form.tr("form.hintSave", "^\u21B5 Save")
          color: Commons.Color.accent
          font.family: Style.font.menuFamily
          font.pixelSize: form.fontTokens.caption
          font.weight: Font.DemiBold
        }

        MouseArea {
          id: saveMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: form.submit()
        }
      }
    }
  }
}
