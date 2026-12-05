import QtQuick
import qs.Commons
import qs.Commons as Commons

Rectangle {
  id: panel

  property var actions: []
  property string filter: ""
  property string placeholder: "Filter actions…"
  property int selectedIndex: 0
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title
  })
  property real fontScale: 1.0

  signal actionTriggered(string actionId)
  signal closed()

  readonly property var visibleActions: {
    var list = Array.isArray(panel.actions) ? panel.actions : []
    var f = String(panel.filter || "").trim().toLowerCase()
    var out = []
    for (var i = 0; i < list.length; i++) {
      var a = list[i]
      if (!a) continue
      var title = String(a.title || "")
      if (!f || title.toLowerCase().indexOf(f) >= 0) {
        out.push(a)
      }
    }
    return out
  }

  function reset() {
    panel.filter = ""
    panel.selectedIndex = 0
  }

  function move(delta) {
    var n = panel.visibleActions.length
    if (n === 0) return
    panel.selectedIndex = (panel.selectedIndex + delta + n) % n
    actionList.positionViewAtIndex(panel.selectedIndex, ListView.Contain)
  }

  function activateSelected() {
    var a = panel.visibleActions[panel.selectedIndex]
    if (a && a.enabled !== false && a.id) {
      panel.actionTriggered(String(a.id))
    }
  }

  function handleKey(event) {
    if (!panel.visible) return false
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var alt = (event.modifiers & Qt.AltModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var meta = (event.modifiers & Qt.MetaModifier) !== 0
    var key = event.key

    if (key === Qt.Key_Escape || (ctrl && !alt && !shift && !meta && key === Qt.Key_K)) {
      panel.closed()
      return true
    }
    if (key === Qt.Key_Up || (ctrl && !alt && !shift && key === Qt.Key_P)) {
      panel.move(-1)
      return true
    }
    if (key === Qt.Key_Down || (ctrl && !alt && !shift && (key === Qt.Key_J || key === Qt.Key_N))) {
      panel.move(1)
      return true
    }
    if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      panel.activateSelected()
      return true
    }
    if (Util.editsFilter(event, panel.filter)) {
      panel.filter = Util.editedFilter(event, panel.filter)
      return true
    }
    if (!ctrl && !alt && !meta && event.text && event.text.length > 0 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
      panel.filter += event.text
      return true
    }
    return true
  }

  onFilterChanged: selectedIndex = 0
  onActionsChanged: selectedIndex = 0

  width: Style.space(340)
  height: Math.min(
    Style.space(360),
    Math.max(Style.space(84), actionList.contentHeight + searchRow.height + Style.space(16))
  )
  radius: Style.cornerRadius
  color: Commons.Color.menu.background
  border.width: Math.max(1, Style.space(1))
  border.color: Util.alpha(Commons.Color.menu.border, 0.35)

  Keys.onPressed: function(event) {
    if (panel.handleKey(event)) {
      event.accepted = true
    }
  }

  MouseArea {
    anchors.fill: parent
  }

  ListView {
    id: actionList
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: separator.top
    anchors.margins: Style.space(6)
    clip: true
    model: panel.visibleActions
    boundsBehavior: Flickable.StopAtBounds

    delegate: Item {
      id: actionDelegate
      required property var modelData
      required property int index

      readonly property bool newSection: index > 0
        && index < panel.visibleActions.length
        && Boolean(panel.visibleActions[index - 1])
        && Boolean(modelData)
        && String(panel.visibleActions[index - 1].section || "") !== String(modelData.section || "")
      readonly property bool isSelected: index === panel.selectedIndex
      readonly property bool isDisabled: Boolean(modelData && modelData.enabled === false)
      readonly property bool isDestructive: Boolean(modelData && modelData.destructive)
      readonly property string itemIcon: modelData && modelData.icon ? String(modelData.icon) : ""
      readonly property string itemShortcut: modelData && modelData.shortcut ? String(modelData.shortcut) : ""
      readonly property string itemTitle: modelData && modelData.title ? String(modelData.title) : ""

      width: ListView.view.width
      height: Style.space(Math.round(34 * Math.max(1, panel.fontScale))) + (newSection ? Style.space(9) : 0)

      Rectangle {
        visible: actionDelegate.newSection
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: Style.space(4)
        height: 1
        color: Util.alpha(Commons.Color.menu.text, 0.12)
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Style.space(Math.round(34 * Math.max(1, panel.fontScale)))
        radius: Style.cornerRadius
        color: actionDelegate.isSelected ? Commons.Color.menu.selectedBackground : "transparent"
        border.width: actionDelegate.isSelected ? Math.max(1, Style.space(1)) : 0
        border.color: actionDelegate.isSelected ? Commons.Color.menu.selectedBorder : "transparent"
        opacity: actionDelegate.isDisabled ? 0.45 : 1.0

        Behavior on color {
          ColorAnimation {
            duration: Style.duration(80)
            easing.type: Easing.OutCubic
          }
        }

        PlainText {
          id: actionIcon
          anchors.left: parent.left
          anchors.leftMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          width: actionDelegate.itemIcon.length > 0 ? Style.space(18) : 0
          horizontalAlignment: Text.AlignHCenter
          text: actionDelegate.itemIcon
          color: actionDelegate.isDestructive
            ? Commons.Color.urgent
            : (actionDelegate.isSelected ? Commons.Color.menu.selectedText : Commons.Color.menu.text)
          opacity: 0.8
          font.family: Style.font.menuFamily
          font.pixelSize: panel.fontTokens.body
        }

        Row {
          id: shortcutRow
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(3)

          Repeater {
            model: actionDelegate.itemShortcut.length > 0 ? actionDelegate.itemShortcut.split(" ") : []

            Rectangle {
              id: keyChip
              required property string modelData
              height: keyLabel.implicitHeight + Style.space(4)
              width: Math.max(height, keyLabel.implicitWidth + Style.space(10))
              radius: Style.cornerRadius
              color: Util.alpha(
                actionDelegate.isSelected ? Commons.Color.menu.selectedText : Commons.Color.menu.text,
                0.1
              )

              PlainText {
                id: keyLabel
                anchors.centerIn: parent
                text: keyChip.modelData
                color: actionDelegate.isSelected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                opacity: 0.8
                font.family: Style.font.family
                font.pixelSize: panel.fontTokens.caption
              }
            }
          }
        }

        PlainText {
          anchors.left: actionIcon.right
          anchors.leftMargin: actionDelegate.itemIcon.length > 0 ? Style.space(8) : 0
          anchors.right: shortcutRow.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: actionDelegate.itemTitle
          color: actionDelegate.isDestructive
            ? Commons.Color.urgent
            : (actionDelegate.isSelected ? Commons.Color.menu.selectedText : Commons.Color.menu.text)
          font.family: Style.font.menuFamily
          font.pixelSize: panel.fontTokens.body
          font.weight: actionDelegate.isSelected ? Font.Medium : Font.Normal
        }

        MouseArea {
          anchors.fill: parent
          enabled: !actionDelegate.isDisabled
          hoverEnabled: true
          cursorShape: actionDelegate.isDisabled ? Qt.ArrowCursor : Qt.PointingHandCursor
          onPositionChanged: panel.selectedIndex = actionDelegate.index
          onClicked: {
            panel.selectedIndex = actionDelegate.index
            panel.activateSelected()
          }
        }
      }
    }
  }

  PlainText {
    visible: panel.visibleActions.length === 0
    anchors.centerIn: actionList
    text: "No matching actions"
    color: Commons.Color.menu.text
    opacity: 0.5
    font.family: Style.font.menuFamily
    font.pixelSize: panel.fontTokens.caption
  }

  Rectangle {
    id: separator
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: searchRow.top
    height: 1
    color: Util.alpha(Commons.Color.menu.text, 0.12)
  }

  Item {
    id: searchRow
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Style.space(38)

    PlainText {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(12)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      text: panel.filter || panel.placeholder
      color: Commons.Color.menu.text
      opacity: panel.filter ? 1.0 : 0.45
      elide: Text.ElideLeft
      font.family: Style.font.menuFamily
      font.pixelSize: panel.fontTokens.body
    }
  }
}
