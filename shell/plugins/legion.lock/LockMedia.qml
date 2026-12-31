import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "LockMedia.js" as Media

// Media controls on the lock: the art (local only, LockMedia.js; else the
// app's icon), the track and the app's name, how far it has played, and
// previous, play/pause and next. Transport only: nothing here opens the
// app, seeks, picks another player or reaches anything past the lock.
// With the lock-hide-notification-text toggle on, the app's name and
// "Playing" or "Paused" stand in for the track, and no art shows.
//
// On the glance it is a card above the notifications, in their palette
// (the glance's touch area over it hands its taps to buttonAt); on the PIN
// view, `compact`, a single row in the lock's palette with its own touch.
BorderSurface {
  id: media

  property var player: null
  property bool compact: false
  property bool hideText: false
  property color textColor: Commons.Color.notifications.text
  // Called before a control acts (the lock counts it as activity).
  signal activity()

  readonly property int touchSize: Math.max(44, Style.space(44))
  readonly property int inner: Style.space(compact ? 8 : 14)
  readonly property int artSize: compact ? touchSize : Math.max(56, Style.space(56))
  readonly property bool isPlaying: Media.playing(player)
  readonly property var shown: Media.lines(player, hideText)
  readonly property string artUrl: player && !hideText ? Media.artSource(player.trackArtUrl) : ""
  readonly property var desktopEntry: {
    if (!player) return null
    var names = [player.desktopEntry, player.identity]
    for (var i = 0; i < names.length; i++) {
      var n = String(names[i] || "")
      if (!n) continue
      var e = typeof DesktopEntries.heuristicLookup === "function" ? DesktopEntries.heuristicLookup(n) : DesktopEntries.byId(n)
      if (e) return e
    }
    return null
  }
  readonly property string iconSource: {
    var icon = desktopEntry && desktopEntry.icon ? String(desktopEntry.icon) : ""
    if (!icon) return ""
    if (icon.charAt(0) === "/") return "file://" + icon
    return Quickshell.iconPath(icon, true)
  }

  visible: !!player
  implicitHeight: !player ? 0 : compact ? artSize + inner * 2 : column.implicitHeight + inner * 2
  radius: Style.cornerRadius
  color: compact ? Commons.Color.lock.background : Commons.Color.notifications.background
  borderSpec: compact ? Border.surfaceSpec("lock", "border", Commons.Color.lock.border, Math.max(1, Style.space(2)), "border-alpha")
    : Border.surfaceSpec("notifications", "border", Commons.Color.notifications.border, Math.max(1, Style.space(2)))

  Accessible.role: Accessible.Grouping
  Accessible.name: Media.accessibleName(player, hideText)

  // The control under a point of `item`, if it can act; the glance's touch
  // area asks this for a tap.
  function buttonAt(item, x, y) {
    var buttons = [previousButton, playButton, nextButton]
    for (var i = 0; i < buttons.length; i++) {
      var b = buttons[i]
      if (!b.visible || !b.enabled) continue
      var p = item.mapToItem(b, x, y)
      if (p.x >= 0 && p.y >= 0 && p.x <= b.width && p.y <= b.height) return b
    }
    return null
  }

  function run(action) {
    var p = player
    if (!p) return false
    activity()
    if (action === "previous" && p.canGoPrevious) p.previous()
    else if (action === "next" && p.canGoNext) p.next()
    else if (action === "playPause" && Media.canPlayPause(p)) {
      if (p.isPlaying && p.canPause) p.pause()
      else if (!p.isPlaying && p.canPlay) p.play()
      else p.togglePlaying()
    } else return false
    return true
  }

  // ---- art, or the app's icon, or Omarchy's media glyph
  BorderSurface {
    id: artFrame
    objectName: "lockMediaArt"
    x: media.inner
    y: media.inner
    width: media.artSize
    height: media.artSize
    radius: Style.cornerRadius
    clip: true
    color: Style.normalFillFor(media.textColor, Commons.Color.accent)
    borderSpec: Border.controlSpec("normal", media.textColor, Commons.Color.accent)

    Image {
      id: art
      anchors.fill: parent
      anchors.margins: artFrame.borderLeft
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      sourceSize.width: media.artSize * 2
      sourceSize.height: media.artSize * 2
      source: media.artUrl
      visible: status === Image.Ready
    }

    Image {
      id: appIcon
      anchors.centerIn: parent
      width: Math.round(media.artSize * 0.6)
      height: width
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      sourceSize.width: width * 2
      sourceSize.height: height * 2
      source: art.visible ? "" : media.iconSource
      visible: !art.visible && status === Image.Ready
    }

    Text {
      anchors.centerIn: parent
      visible: !art.visible && !appIcon.visible
      textFormat: Text.PlainText
      text: "󰝚"
      color: media.textColor
      font.family: Style.font.family
      font.pixelSize: media.compact ? Style.font.title : Style.font.display
    }
  }

  Column {
    id: column
    x: media.inner
    y: media.inner
    width: media.width - media.inner * 2
    spacing: Style.space(8)

    // The words beside the art (and, compact, the controls after them).
    Item {
      width: parent.width
      height: media.artSize

      Column {
        anchors.left: parent.left
        anchors.leftMargin: media.artSize + Style.space(12)
        anchors.right: parent.right
        anchors.rightMargin: media.compact ? controls.width + Style.space(8) : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Text {
          objectName: "lockMediaApp"
          width: parent.width
          visible: !media.compact && !media.hideText && text !== ""
          textFormat: Text.PlainText
          text: Media.appName(media.player)
          color: Qt.darker(media.textColor, 1.4)
          font.family: Style.font.family
          font.pixelSize: Math.max(12, Style.font.caption)
          elide: Text.ElideRight
        }

        Text {
          objectName: "lockMediaTitle"
          width: parent.width
          textFormat: Text.PlainText
          text: media.shown.title
          color: media.textColor
          font.family: Style.font.family
          font.pixelSize: media.compact ? Style.font.body : Style.font.subtitle
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          objectName: "lockMediaDetail"
          width: parent.width
          visible: text !== ""
          textFormat: Text.PlainText
          text: media.shown.detail
          color: Qt.darker(media.textColor, 1.15)
          font.family: Style.font.family
          font.pixelSize: media.compact ? Math.max(12, Style.font.caption) : Style.font.body
          elide: Text.ElideRight
        }
      }
    }

    // How far the track has played: shown, never a seek bar.
    Item {
      objectName: "lockMediaProgress"
      visible: !media.compact && Media.hasTimeline(media.player)
      width: parent.width
      height: visible ? Math.max(4, Style.space(4)) : 0

      Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Style.selectedFillFor(media.textColor, Commons.Color.accent)
      }

      Rectangle {
        height: parent.height
        radius: height / 2
        width: parent.width * (media.player ? Media.fraction(media.player.position, media.player.length) : 0)
        color: Commons.Color.accent
      }
    }

    // Room for the controls under the words, on the glance.
    Item {
      visible: !media.compact
      width: parent.width
      height: visible ? media.touchSize : 0
    }
  }

  Row {
    id: controls
    anchors.right: media.compact ? parent.right : undefined
    anchors.rightMargin: media.compact ? media.inner : 0
    anchors.horizontalCenter: media.compact ? undefined : parent.horizontalCenter
    y: media.compact ? media.inner + (media.artSize - media.touchSize) / 2 : media.height - media.inner - media.touchSize
    spacing: media.compact ? Style.space(2) : Style.space(24)

    MediaButton {
      id: previousButton
      objectName: "lockMediaPrevious"
      glyph: "󰒮"
      name: "Previous track"
      action: "previous"
      enabled: !!media.player && !!media.player.canGoPrevious
    }

    MediaButton {
      id: playButton
      objectName: "lockMediaPlayPause"
      glyph: media.isPlaying ? "󰏤" : "󰐊"
      name: media.isPlaying ? "Pause" : "Play"
      action: "playPause"
      primary: true
      enabled: Media.canPlayPause(media.player)
    }

    MediaButton {
      id: nextButton
      objectName: "lockMediaNext"
      glyph: "󰒭"
      name: "Next track"
      action: "next"
      enabled: !!media.player && !!media.player.canGoNext
    }
  }

  component MediaButton: BorderSurface {
    id: button
    property string glyph: ""
    property string name: ""
    property string action: ""
    property bool primary: false

    width: primary && !media.compact ? Math.round(media.touchSize * 1.4) : media.touchSize
    height: media.touchSize
    radius: Style.cornerRadius
    opacity: enabled ? 1 : 0.4
    color: buttonTouch.pressed ? Style.pressedFillFor(media.textColor, Commons.Color.accent)
      : primary ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha) : "transparent"
    borderSpec: primary ? Border.controlSpec("selected", media.textColor, Commons.Color.accent) : Border.none()

    Accessible.role: Accessible.Button
    Accessible.name: button.name
    Accessible.onPressAction: if (button.enabled) media.run(button.action)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.glyph
      color: button.primary ? Commons.Color.accent : media.textColor
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    MouseArea {
      id: buttonTouch
      anchors.fill: parent
      enabled: button.enabled
      onClicked: media.run(button.action)
    }
  }
}
