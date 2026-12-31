// SPDX-License-Identifier: MIT
// Retained licensed4.0.6 compatibility component; not the4.5 daemon.
// Copyright (c) David Heinemeier Hansson
// 
// Permission is hereby granted, free of charge, to any person obtaining
// a copy of this software and associated documentation files (the
// "Software"), to deal in the Software without restriction, including
// without limitation the rights to use, copy, modify, merge, publish,
// distribute, sublicense, and/or sell copies of the Software, and to
// permit persons to whom the Software is furnished to do so, subject to
// the following conditions:
// 
// The above copyright notice and this permission notice shall be
// included in all copies or substantial portions of the Software.
// 
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
// NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
// LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
// OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
// WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
// Mobile touch changes: Copyright (c) 2026 Derek Ross
// Notification card. Pure presentational — no service, Notification, or
// ListModel references. The popup container drives lifetime; the history
// panel drives static rendering. Both use the same component.

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../NotificationLogic.js" as NotificationLogic

BorderSurface {
  id: root

  property string app: ""
  property string appIcon: ""
  property string summary: ""
  property string body: ""
  property string image: ""
  // Nerd Font glyph rendered in the icon slot when no real icon is set.
  // Used by omarchy-notification-send so user-action toasts (`Silenced
  // notifications` etc.) show their bell/lock/etc. glyph without leaking
  // into the summary text.
  property string glyph: ""
  // NotificationUrgency: Low=0, Normal=1, Critical=2 (upstream).
  property int urgency: 1
  property double timestamp: 0
  property int cornerRadius: 0
  // A static summary (a phone's lock screen) keeps each card short, and
  // says beside the summary how many there are and how old ("2 new, 5m").
  property int summaryLines: 2
  property int bodyLines: 3
  property string detail: ""

  // System monospace font injected by the container.
  property string fontFamily: ""

  readonly property bool hovered: hoverTracker.hovered
  // The card is under the user's hand: a mouse over it, or a finger
  // swiping it. The popup container pauses the countdown meanwhile.
  readonly property bool held: hovered || swipeHandler.active

  // Touch: a horizontal swipe dismisses (swipeEnabled), and a close button
  // shows in the top-right corner (closeButtonShown), as a tap runs the
  // default action and a touch screen has no right button. The container
  // shows the button when the seat has a touch screen, so a mouse-only
  // desktop looks and behaves as before.
  property bool swipeEnabled: true
  property bool closeButtonShown: false
  // How far the card has been swiped sideways, in pixels.
  property real swipeOffset: 0
  // Release speed of the last swipe, pixels per second.
  property real swipeVelocity: 0
  property bool dismissing: false

  // Inline reply (the freedesktop `inline-reply` action): the popup container
  // sets the sender's placeholder text while the live notification takes a
  // reply. The history panel leaves it empty: a stored notification can't be
  // answered.
  property string replyPlaceholder: ""
  // The reply field is open. The container keeps the toast on screen and
  // gives its surface keyboard focus meanwhile.
  property bool replying: false

  signal closeRequested()
  signal cardClicked()
  signal replyRequested()
  signal replySent(string text)
  signal replyCancelled()

  function sendReply() {
    var text = replyField.text
    if (text.trim().length === 0) return
    root.replySent(text)
  }

  // A field that opens gets focus, so an on-screen keyboard shows; one that
  // closes forgets what was typed.
  onReplyingChanged: {
    if (replying) Qt.callLater(function() { replyField.forceActiveFocus() })
    else replyField.text = ""
  }
  // Prefer per-notification media/avatar data, then fall back to the app icon.
  // The `check` flag avoids Qt's missing-texture placeholder for unknown names.
  readonly property string smallIconSource: image.length > 0 ? image : iconSource(appIcon)
  readonly property bool hasGlyph: glyph.length > 0
  readonly property bool compactGlyph: NotificationLogic.shouldRenderCompactGlyph(glyph, smallIconSource, singleLineToast)
  readonly property bool hasSmallIcon: smallIconSource.length > 0
  readonly property bool summaryStartsWithGlyph: NotificationLogic.summaryStartsWithGlyph(summary)
  readonly property bool singleLineToast: sanitizedBody.length === 0
  readonly property bool collapseRedundantIcon: singleLineToast && !hasGlyph && summaryStartsWithGlyph
  readonly property string sanitizedBody: sanitizeBody(body)
  readonly property string styledBody: NotificationLogic.styledBody(body, app, appIcon)

  readonly property color dimColor: Qt.darker(Commons.Color.notifications.text, 1.4)
  readonly property color bodyColor: Qt.darker(Commons.Color.notifications.text, 1.15)
  readonly property color accentColor: urgency === 2 ? Commons.Color.urgent : (urgency === 0 ? dimColor : Commons.Color.notifications.countdown)
  readonly property var cardBorderSpec: Border.surfaceSpec("notifications", "border", Commons.Color.notifications.border, Math.max(1, Style.space(2)))

  // A swipe ends: past 35% of the width, or flicked fast enough the same
  // way, the card flies off that side and closes; otherwise it springs back.
  function finishSwipe() {
    var distance = Math.abs(root.swipeOffset)
    var sameWay = root.swipeVelocity * root.swipeOffset > 0
    var flung = sameWay && Math.abs(root.swipeVelocity) >= Style.space(900) && distance >= root.width * 0.1
    if (root.width > 0 && (distance >= root.width * 0.35 || flung)) {
      root.dismissing = true
      swipeAnimation.to = (root.swipeOffset < 0 ? -1 : 1) * (root.width + Style.space(24))
      swipeAnimation.dismiss = true
    } else {
      swipeAnimation.to = 0
      swipeAnimation.dismiss = false
    }
    swipeAnimation.restart()
  }

  function sanitizeBody(s) {
    return NotificationLogic.sanitizeBody(s, app, appIcon)
  }

  function iconSource(icon) {
    var value = String(icon || "")
    if (value.length === 0) return ""
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    return Quickshell.iconPath(value, true)
  }

  implicitWidth: Style.space(380)
  // Add vertical border insets so mainColumn (inset by border on top/left/right)
  // doesn't push content under the bottom edge.
  implicitHeight: Math.max(mainColumn.implicitHeight, closeButtonShown ? closeButton.height : 0) + borderTop + borderBottom
  radius: cornerRadius
  color: Commons.Color.notifications.background
  borderSpec: cardBorderSpec
  clip: true

  // The swipe moves the card sideways and fades it as it goes.
  transform: Translate { x: root.swipeOffset }
  opacity: 1 - 0.6 * Math.min(1, Math.abs(root.swipeOffset) / Math.max(1, root.width))

  // A mouse or stylus resting on the card pauses its countdown. A finger
  // doesn't hover, so touch is left out: a toast that was touched must not
  // count as hovered and stop expiring.
  HoverHandler {
    id: hoverTracker
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) {
        root.closeRequested()
      } else if (!root.replying) {
        // A tap beside the open reply field must not open the app and
        // throw the reply away.
        root.cardClicked()
      }
    }
  }

  // Swipe to dismiss. Only sideways movement past the threshold starts it,
  // so a tap still runs the default action and a right-click still closes.
  // Off while a reply is being typed, so selecting text can't throw the
  // reply away.
  DragHandler {
    id: swipeHandler
    target: null
    yAxis.enabled: false
    dragThreshold: Style.space(12)
    enabled: root.swipeEnabled && !root.replying && !root.dismissing
    onActiveChanged: {
      if (active) {
        swipeAnimation.stop()
        root.swipeVelocity = 0
      } else {
        root.finishSwipe()
      }
    }
    onActiveTranslationChanged: {
      if (!active) return
      root.swipeOffset = activeTranslation.x
      root.swipeVelocity = centroid.velocity.x
    }
  }

  SequentialAnimation {
    id: swipeAnimation
    property real to: 0
    property bool dismiss: false
    NumberAnimation {
      target: root
      property: "swipeOffset"
      to: swipeAnimation.to
      duration: swipeAnimation.dismiss ? 140 : 200
      easing.type: swipeAnimation.dismiss ? Easing.InQuad : Easing.OutBack
    }
    ScriptAction {
      script: {
        if (!swipeAnimation.dismiss) return
        root.closeRequested()
        // A container that keeps the card (nothing removes it) gets it back.
        swipeResetTimer.restart()
      }
    }
  }

  Timer {
    id: swipeResetTimer
    interval: 400
    onTriggered: {
      root.dismissing = false
      root.swipeOffset = 0
    }
  }

  ColumnLayout {
    id: mainColumn
    // Inset by the card border so the content doesn't paint over the card's
    // outer border.
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: root.borderTop
    anchors.leftMargin: root.borderLeft
    anchors.rightMargin: root.borderRight
    spacing: 0

    // Text content.
    RowLayout {
      Layout.fillWidth: true
      Layout.leftMargin: Style.space(12)
      // Text stays clear of the close button's touch target.
      Layout.rightMargin: root.closeButtonShown ? closeButton.width : Style.space(12)
      Layout.topMargin: root.singleLineToast ? Style.space(7) : Style.space(10)
      Layout.bottomMargin: root.singleLineToast ? Style.space(7) : Style.space(10)
      spacing: root.collapseRedundantIcon ? 0 : (root.compactGlyph ? Style.space(8) : Style.space(12))

      Item {
        id: smallIconSlot
        Layout.preferredWidth: visible ? Style.space(40) : 0
        Layout.preferredHeight: visible ? Style.space(40) : 0
        Layout.alignment: Qt.AlignVCenter
        // Hide the slot when the icon failed to resolve (themed-icon name
        // not in the user's icon theme) AND we don't have a glyph fallback
        // — prevents rendering Qt's pink broken-image placeholder.
        visible: !root.collapseRedundantIcon && !root.compactGlyph && (root.hasSmallIcon || root.hasGlyph) && (root.hasGlyph || smallIconImage.status !== Image.Error)

        Image {
          id: smallIconImage
          anchors.fill: parent
          source: root.smallIconSource
          sourceSize.width: smallIconSlot.width * Screen.devicePixelRatio
          sourceSize.height: smallIconSlot.height * Screen.devicePixelRatio
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          smooth: true
          visible: !root.hasGlyph || smallIconImage.status === Image.Ready
        }

        // Glyph fallback (Nerd Font character) when no image icon is
        // available. Used by omarchy-notification-send's `-g` flag.
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: root.hasGlyph && smallIconImage.status !== Image.Ready
          text: root.glyph
          color: Commons.Color.notifications.text
          font.family: root.fontFamily
          font.pixelSize: Style.font.displayLarge
        }
      }

      Text {
        textFormat: Text.PlainText
        Layout.alignment: Qt.AlignVCenter
        visible: root.compactGlyph
        text: root.glyph
        color: Commons.Color.notifications.text
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon
      }

      ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: Style.space(2)

        Text {
          // The spec defines the summary as a single line of plain text, so
          // AutoText could only ever promote a hostile string to rich text.
          // The body below is StyledText on purpose — see Service.qml's
          // bodyMarkupSupported — and is stripped in NotificationLogic.
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: root.summary.length > 0
          text: root.summary
          font.family: "Liberation Sans"
          color: Commons.Color.notifications.text
          font.pixelSize: Style.font.title
          font.bold: true
          wrapMode: Text.WordWrap
          elide: Text.ElideRight
          maximumLineCount: root.summaryLines
        }

        Text {
          Layout.fillWidth: true
          Layout.topMargin: Style.space(2)
          visible: root.sanitizedBody.length > 0
          text: root.styledBody
          textFormat: Text.StyledText
          font.family: "Liberation Sans"
          color: root.bodyColor
          font.pixelSize: Style.font.title
          wrapMode: Text.WordWrap
          elide: Text.ElideRight
          maximumLineCount: root.bodyLines
        }
      }

      Text {
        textFormat: Text.PlainText
        Layout.alignment: Qt.AlignTop
        visible: root.detail.length > 0
        text: root.detail
        color: root.dimColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    // Reply, then a field with Send and Cancel, each tall enough to tap on
    // a touch screen.
    RowLayout {
      id: replyRow
      readonly property real controlHeight: Style.space(40)
      Layout.fillWidth: true
      Layout.leftMargin: Style.space(12)
      Layout.rightMargin: Style.space(12)
      Layout.bottomMargin: Style.space(10)
      visible: root.replyPlaceholder.length > 0
      spacing: Style.space(8)

      TextField {
        id: replyField
        objectName: "notificationReplyField"
        Layout.fillWidth: true
        visible: root.replying
        Layout.preferredHeight: replyRow.controlHeight
        placeholderText: root.replyPlaceholder
        foreground: Commons.Color.notifications.text
        onAccepted: root.sendReply()
        Keys.onEscapePressed: root.replyCancelled()
      }

      Item {
        Layout.fillWidth: true
        visible: !root.replying
      }

      Button {
        visible: root.replying
        text: "Cancel"
        Layout.preferredHeight: replyRow.controlHeight
        foreground: Commons.Color.notifications.text
        onClicked: root.replyCancelled()
      }

      Button {
        objectName: "notificationReplyButton"
        Layout.preferredHeight: replyRow.controlHeight
        text: root.replying ? "Send" : "Reply"
        bordered: true
        foreground: Commons.Color.notifications.text
        onClicked: root.replying ? root.sendReply() : root.replyRequested()
      }
    }
  }

  // Close button: a small glyph with a 44 px touch target in the top-right
  // corner, inside the border.
  MouseArea {
    id: closeButton
    objectName: "notificationCloseButton"
    visible: root.closeButtonShown
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: root.borderTop
    anchors.rightMargin: root.borderRight
    width: Style.space(44)
    height: Style.space(44)
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: "Dismiss notification"
    onClicked: root.closeRequested()

    Rectangle {
      anchors.centerIn: parent
      width: Style.space(28)
      height: width
      radius: width / 2
      color: Commons.Color.notifications.text
      opacity: closeButton.pressed ? 0.18 : 0
    }

    Text {
      textFormat: Text.PlainText
      anchors.centerIn: parent
      text: "󰅖"
      color: root.dimColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.icon
    }
  }
}
