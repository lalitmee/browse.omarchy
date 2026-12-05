import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../core/Schema.js" as Schema

Item {
  id: row

  property int index: 0
  property var entry: null
  property string title: entry && entry.title ? String(entry.title) : ""
  property string url: entry && entry.url ? String(entry.url) : ""
  property string alias: entry && entry.alias ? String(entry.alias) : ""
  property string sourceId: entry && entry.sourceId ? String(entry.sourceId) : "global"
  property string sourceLabel: entry && entry.sourceLabel ? String(entry.sourceLabel) : ""
  property string sourceKind: entry && entry.sourceKind ? String(entry.sourceKind) : "global"
  property string folder: entry && entry.folder ? String(entry.folder) : ""
  property bool parameterized: entry ? Boolean(entry.parameterized) : Schema.hasInputPlaceholder(url)
  property bool isSection: false
  property bool selected: false
  property int shortcutNumber: 0
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title
  })
  property real fontScale: 1.0

  signal clicked(int index)
  signal hovered(int index)

  function extractHost(rawUrl) {
    var m = String(rawUrl || "").trim().match(/^https?:\/\/([^/?#:]+)/i)
    if (!m) return ""
    return m[1].toLowerCase().replace(/^www\./, "")
  }

  function computeMonogram(rawUrl, rawTitle, rawSourceId) {
    var host = extractHost(rawUrl)
    var known = {
      "mail.google.com": "GM",
      "google.com": "GG",
      "youtube.com": "YT",
      "github.com": "GH",
      "npmjs.com": "NP",
      "pypi.org": "PY",
      "crates.io": "CR",
      "omarchy.org": "OM",
      "plugins.omarchy.org": "OP",
      "archlinux.org": "AR",
      "wiki.archlinux.org": "AW",
      "hyprland.org": "HY",
      "wiki.hyprland.org": "HY",
      "reddit.com": "RD",
      "stackoverflow.com": "SO",
      "linear.app": "LN",
      "figma.com": "FG",
      "notion.so": "NT"
    }
    var parts = []
    var primary = ""
    var cleanHost = ""
    var words = []
    var a = ""
    var b = ""
    var cleanTitle = ""

    if (host && known[host]) return known[host]
    if (host) {
      parts = host.split(".").filter(function(p) {
        return p && p !== "www" && p !== "m" && p !== "docs" && p !== "app"
      })
      if (parts.length > 0) {
        primary = parts[0].replace(/[^a-z0-9]/g, "")
        if (primary.length >= 2) return primary.slice(0, 2).toUpperCase()
      }
      cleanHost = host.replace(/[^a-z0-9]/g, "")
      if (cleanHost.length >= 2) return cleanHost.slice(0, 2).toUpperCase()
    }
    words = String(rawTitle || "").trim().split(/\s+/).filter(function(w) { return w.length > 0 })
    if (words.length >= 2) {
      a = words[0].replace(/[^A-Za-z0-9]/g, "")
      b = words[1].replace(/[^A-Za-z0-9]/g, "")
      if (a && b) return String(a.charAt(0) + b.charAt(0)).toUpperCase()
    }
    cleanTitle = String(rawTitle || rawSourceId || "BM").replace(/[^A-Za-z0-9]/g, "")
    if (cleanTitle.length >= 2) return cleanTitle.slice(0, 2).toUpperCase()
    if (cleanTitle.length === 1) return String(cleanTitle + cleanTitle).toUpperCase()
    return "BM"
  }

  function computeFaviconSource(rawEntry, rawUrl) {
    var fav = (rawEntry && typeof rawEntry.favIconUrl === "string") ? rawEntry.favIconUrl.trim() : ""
    if (/^(https?:\/\/|data:image\/(png|jpeg|jpg|webp|gif|x-icon|vnd\.microsoft\.icon);base64,)/i.test(fav)) {
      return fav
    }
    var host = extractHost(rawUrl)
    if (host !== "") {
      return "https://www.google.com/s2/favicons?domain=" + encodeURIComponent(host) + "&sz=64"
    }
    return ""
  }

  readonly property string monogram: computeMonogram(row.url, row.title, row.sourceId)
  readonly property string faviconSource: computeFaviconSource(row.entry, row.url)
  readonly property string displaySourceLabel: row.sourceLabel.length > 0
    ? row.sourceLabel
    : (row.sourceKind === "global" ? "Global" : row.sourceId)
  readonly property color badgeAccent: row.selected
    ? Commons.Color.menu.selectedText
    : (row.sourceKind === "global"
      ? Commons.Color.accent
      : (row.sourceKind === "external" ? Commons.Color.menu.text : Commons.Color.muted))

  width: ListView.view ? ListView.view.width : Style.space(520)
  height: row.isSection
    ? (row.title.length > 0 ? Style.space(Math.round(28 * Math.max(1, row.fontScale))) : Style.space(6))
    : Style.space(Math.round(48 * Math.max(1, row.fontScale)))

  PlainText {
    visible: row.isSection && row.title.length > 0
    anchors.left: parent.left
    anchors.leftMargin: Style.space(12)
    anchors.right: parent.right
    anchors.rightMargin: Style.space(12)
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(4)
    text: row.title
    color: Commons.Color.menu.text
    opacity: 0.55
    font.family: Style.font.menuFamily
    font.pixelSize: row.fontTokens.caption
    font.weight: Font.DemiBold
  }

  Rectangle {
    id: surface
    visible: !row.isSection
    anchors.fill: parent
    radius: Style.cornerRadius
    color: row.selected ? Commons.Color.menu.selectedBackground : "transparent"
    border.width: row.selected ? Math.max(1, Style.space(1)) : 0
    border.color: row.selected ? Commons.Color.menu.selectedBorder : "transparent"

    Behavior on color {
      ColorAnimation {
        duration: Style.duration(90)
        easing.type: Easing.OutCubic
      }
    }

    Rectangle {
      id: badge
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(30)
      height: Style.space(30)
      radius: Style.cornerRadius
      color: Util.alpha(row.badgeAccent, row.selected ? 0.2 : 0.14)
      border.width: Math.max(1, Style.space(1))
      border.color: row.selected
        ? Util.alpha(Commons.Color.menu.selectedText, 0.45)
        : Util.alpha(row.badgeAccent, 0.28)

      Image {
        id: faviconImage
        anchors.centerIn: parent
        width: Style.space(18)
        height: Style.space(18)
        source: row.faviconSource
        visible: status === Image.Ready
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: true
        smooth: true
        mipmap: true
      }

      PlainText {
        anchors.centerIn: parent
        visible: faviconImage.status !== Image.Ready
        text: row.monogram
        color: row.selected
          ? Commons.Color.menu.selectedText
          : (row.sourceKind === "browser" ? Commons.Color.menu.text : row.badgeAccent)
        font.family: Style.font.family
        font.pixelSize: row.fontTokens.caption
        font.weight: Font.DemiBold
      }
    }

    Row {
      id: accessories
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      Rectangle {
        id: inputPill
        readonly property color pillAccent: row.selected ? Commons.Color.menu.selectedText : Commons.Color.accent
        visible: row.parameterized
        anchors.verticalCenter: parent.verticalCenter
        height: inputPillText.implicitHeight + Style.space(4)
        width: inputPillText.implicitWidth + Style.space(10)
        radius: Style.cornerRadius
        color: Util.alpha(inputPill.pillAccent, row.selected ? 0.24 : 0.16)
        border.width: Math.max(1, Style.space(1))
        border.color: Util.alpha(inputPill.pillAccent, 0.45)

        PlainText {
          id: inputPillText
          anchors.centerIn: parent
          text: "{input}"
          color: inputPill.pillAccent
          font.family: Style.font.family
          font.pixelSize: row.fontTokens.caption
        }
      }

      Rectangle {
        visible: row.alias.length > 0
        anchors.verticalCenter: parent.verticalCenter
        height: aliasText.implicitHeight + Style.space(4)
        width: aliasText.implicitWidth + Style.space(10)
        radius: Style.cornerRadius
        color: "transparent"
        border.width: Math.max(1, Style.space(1))
        border.color: Util.alpha(row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text, 0.28)

        PlainText {
          id: aliasText
          anchors.centerIn: parent
          text: row.alias
          color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
          opacity: row.selected ? 0.9 : 0.75
          font.family: Style.font.family
          font.pixelSize: row.fontTokens.caption
        }
      }

      PlainText {
        visible: row.displaySourceLabel.length > 0
        anchors.verticalCenter: parent.verticalCenter
        text: "[" + row.displaySourceLabel + "]"
        color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
        opacity: row.selected ? 0.85 : 0.55
        font.family: Style.font.menuFamily
        font.pixelSize: row.fontTokens.caption
      }

      PlainText {
        visible: row.shortcutNumber >= 1 && row.shortcutNumber <= 9
        anchors.verticalCenter: parent.verticalCenter
        text: "Alt+" + row.shortcutNumber
        color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
        opacity: row.selected ? 0.75 : 0.45
        font.family: Style.font.family
        font.pixelSize: row.fontTokens.caption
      }
    }

    Column {
      anchors.left: badge.right
      anchors.leftMargin: Style.space(10)
      anchors.right: accessories.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      PlainText {
        width: parent.width
        text: row.title
        color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: row.fontTokens.subtitle
        font.weight: row.selected ? Font.DemiBold : Font.Medium
      }

      PlainText {
        width: parent.width
        visible: row.url.length > 0
        text: row.url
        color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
        opacity: row.selected ? 0.8 : 0.55
        font.family: Style.font.family
        font.pixelSize: row.fontTokens.caption
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: !row.isSection
    hoverEnabled: true
    cursorShape: row.isSection ? Qt.ArrowCursor : Qt.PointingHandCursor
    onPositionChanged: row.hovered(row.index)
    onClicked: row.clicked(row.index)
  }
}
