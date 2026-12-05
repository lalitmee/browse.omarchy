import QtQuick
import qs.Commons
import qs.Commons as Commons

Rectangle {
  id: confirmBar

  property string confirmText: ""
  property string acceptLabel: "↵ Delete"
  property string cancelLabel: "Esc Cancel"
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title
  })
  property real fontScale: 1.0

  signal accepted()
  signal cancelled()

  function handleKey(event) {
    if (!confirmBar.visible) return false
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      confirmBar.accepted()
      return true
    }
    if (event.key === Qt.Key_Escape) {
      confirmBar.cancelled()
      return true
    }
    return false
  }

  implicitWidth: Style.space(480)
  implicitHeight: Math.max(Style.space(42), messageText.implicitHeight + Style.space(16))
  radius: Style.cornerRadius
  color: Util.alpha(Commons.Color.urgent, 0.14)
  border.width: Math.max(1, Style.space(1))
  border.color: Util.alpha(Commons.Color.urgent, 0.5)

  Keys.onPressed: function(event) {
    if (confirmBar.handleKey(event)) {
      event.accepted = true
    }
  }

  MouseArea {
    anchors.fill: parent
  }

  Row {
    id: actionRow
    anchors.right: parent.right
    anchors.rightMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(8)

    Rectangle {
      id: cancelBtn
      anchors.verticalCenter: parent.verticalCenter
      width: cancelText.implicitWidth + Style.space(16)
      height: Math.max(Style.space(26), cancelText.implicitHeight + Style.space(8))
      radius: Style.cornerRadius
      color: cancelMouse.containsMouse ? Util.alpha(Commons.Color.menu.text, 0.12) : "transparent"
      border.width: Math.max(1, Style.space(1))
      border.color: Util.alpha(Commons.Color.menu.text, 0.28)

      Behavior on color {
        ColorAnimation {
          duration: Style.duration(80)
          easing.type: Easing.OutCubic
        }
      }

      PlainText {
        id: cancelText
        anchors.centerIn: parent
        text: confirmBar.cancelLabel
        color: Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: confirmBar.fontTokens.caption
      }

      MouseArea {
        id: cancelMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: confirmBar.cancelled()
      }
    }

    Rectangle {
      id: acceptBtn
      anchors.verticalCenter: parent.verticalCenter
      width: acceptText.implicitWidth + Style.space(16)
      height: Math.max(Style.space(26), acceptText.implicitHeight + Style.space(8))
      radius: Style.cornerRadius
      color: acceptMouse.containsMouse
        ? Util.alpha(Commons.Color.urgent, 0.34)
        : Util.alpha(Commons.Color.urgent, 0.22)
      border.width: Math.max(1, Style.space(1))
      border.color: Commons.Color.urgent

      Behavior on color {
        ColorAnimation {
          duration: Style.duration(80)
          easing.type: Easing.OutCubic
        }
      }

      PlainText {
        id: acceptText
        anchors.centerIn: parent
        text: confirmBar.acceptLabel
        color: Commons.Color.urgent
        font.family: Style.font.menuFamily
        font.pixelSize: confirmBar.fontTokens.caption
        font.weight: Font.DemiBold
      }

      MouseArea {
        id: acceptMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: confirmBar.accepted()
      }
    }
  }

  Row {
    anchors.left: parent.left
    anchors.leftMargin: Style.space(12)
    anchors.right: actionRow.left
    anchors.rightMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(8)

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(18)
      height: Style.space(18)
      radius: width / 2
      color: Util.alpha(Commons.Color.urgent, 0.24)
      border.width: Math.max(1, Style.space(1))
      border.color: Commons.Color.urgent

      PlainText {
        anchors.centerIn: parent
        text: "!"
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: confirmBar.fontTokens.caption
        font.weight: Font.Bold
      }
    }

    PlainText {
      id: messageText
      width: Math.max(0, parent.width - Style.space(26))
      anchors.verticalCenter: parent.verticalCenter
      text: confirmBar.confirmText
      color: Commons.Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: confirmBar.fontTokens.body
      font.weight: Font.Medium
    }
  }
}
