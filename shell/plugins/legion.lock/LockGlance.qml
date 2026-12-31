import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "deps/components"
import "LockGlance.js" as Glance

// The lock's glance view on touch-only devices (the lock-keypad toggle):
// the time, the date, the weather, the newest notifications and a hint,
// over the lock's own blurred wallpaper. A tap on a card opens it to more
// of its text, a sideways swipe dismisses it (as in the shade); only a swipe up or a typed key moves to the PIN view, which
// is the lock as before plus a small clock; with no input it comes back after
// 15 s, and whenever the lock is shown, the screen goes dark (any way: the
// lock's own blank, the power button, sleep) or the screen is woken. The
// touch that wakes a dark screen only wakes it. Fingerprint unlock runs
// underneath either view, untouched.
//
// Read-only: the notifications plugin's persisted toasts and history, its
// do-not-disturb flag, the lock-hide-notification-text toggle, the bar's
// clock format and the home screen's last weather reading. Nothing here
// acts on a notification or asks the network.
//
// While a player plays or is paused, media controls (LockMedia.qml) sit
// above the cards on the glance, and in a row above the small clock on the
// PIN view when it has the room: previous, play/pause and next, nothing
// more (no app, no seeking).
//
// On a computer (keypad off) it shows nothing and reads nothing but the
// bar's clock format.
Item {
  id: glance

  // The LockView this sits in.
  property var lock: null
  // Where the PIN view's own content starts (its hint or field), for the
  // small clock above it.
  property real pinTop: height * 0.2

  readonly property bool active: !!lock && lock.keypad
  property bool shown: true
  readonly property bool showing: active && shown
  // 1 with the glance up, 0 with the PIN view; animated in between. The
  // view not in use is hidden (visible: false) once the change is over.
  property real progress: showing ? 1 : 0
  Behavior on progress { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

  readonly property string home: Quickshell.env("HOME")
  property bool hideText: false
  property bool doNotDisturb: false
  property string barClockFormat: ""
  property string notificationsRaw: ""
  property string weatherRaw: ""
  readonly property double now: clock.date.getTime()
  readonly property bool twelveHour: Glance.twelveHour(barClockFormat)
  // Swiped away: hidden at once by file name, until a read no longer finds
  // the file (the service's forget runs on its file queue), as the shade
  // does. A mark the files still show after 15 s lapses (a forget that never
  // happened), and the card comes back.
  property var dismissed: ({})
  readonly property var cards: active ? Glance.cards(notificationsRaw, now, hideText, doNotDisturb)
    .filter(function(c) { return !glance.dismissed[c.file] }) : []
  readonly property var shownCards: cards.slice(0, Glance.MAX_CARDS)
  // How many of those cards fit above the hint (refit).
  property int fitCount: Glance.MAX_CARDS
  readonly property string moreText: Glance.moreText(cards.slice(Math.min(fitCount, shownCards.length)))
  // The cards opened to more of their text, by notification file name;
  // all closed again whenever the glance comes back.
  property var expanded: ({})
  readonly property string weatherText: active ? Glance.weatherLine(weatherRaw, now) : ""
  // Where the under-display sensor's part of the screen starts (LockView's
  // keypadClearsSensor): the hint sits just below it, the cards above.
  readonly property real sensorTop: lock && lock.keypadClearsSensor
    ? (lock.sensorKnown ? lock.sensorTopY : height - lock.keypadBottomMargin) : height
  property double lastActivity: Date.now()
  property bool polling: true
  // A touch on a dark screen only wakes it, as on a phone, and so does one
  // within this long of a wake (the rest of that touch, or a finger already
  // on its way).
  property int wakeGuardMs: 400
  property double wakeGuardUntil: 0

  visible: active

  function show() {
    if (!active || (lock && lock.authenticatingPassword)) return
    shown = true
    expanded = ({})
    shellFile.reload()
    if (lock.passwordText.length > 0) lock.passwordTextEdited("")
    noteActivity()
    refresh()
    glance.forceActiveFocus()
    if (lock.inputEnabled) lock.foldKeyboard()
  }

  function reveal() {
    if (!showing) return
    shown = false
    pendingFocus = true
    lock.wakeRequested()
  }

  // The PIN view's field takes focus once it is shown again (an item that
  // is not visible can't), which brings up the on-screen keyboard for a
  // password as before.
  property bool pendingFocus: false
  onProgressChanged: {
    if (pendingFocus && progress < 1) {
      pendingFocus = false
      Qt.callLater(lock.forcePasswordFocus)
    }
  }

  function noteActivity() {
    lastActivity = Date.now()
    idleTimer.since = lastActivity
    if (!active) return
    if (!polling) {
      polling = true
      refresh()
    }
  }

  function armWakeGuard() {
    wakeGuardUntil = Date.now() + wakeGuardMs
  }

  // Whether a touch that starts now only wakes the screen; on a dark one
  // it does nothing (omamobile-doubletap wakes it on a double tap).
  function wakeTouch() {
    if (lock.displayDark) {
      if (lock.darkTapWakes()) {
        armWakeGuard()
        lock.wakeRequested()
      }
      return true
    }
    return Date.now() < wakeGuardUntil
  }

  function refresh() {
    if (active && !notificationsProc.running) notificationsProc.running = true
  }

  function refit() {
    var gap = cardsColumn.spacing
    var avail = cardsArea.height - (glanceMedia.visible ? glanceMedia.implicitHeight + gap : 0)
    var moreHeight = moreLabel.implicitHeight + gap
    var used = 0
    var n = 0
    for (var i = 0; i < cardsRepeater.count; i++) {
      var item = cardsRepeater.itemAt(i)
      if (!item) break
      var h = item.implicitHeight + (n > 0 ? gap : 0)
      var needMore = i + 1 < cards.length
      if (used + h + (needMore ? moreHeight : 0) > avail) break
      used += h
      n++
    }
    fitCount = n
  }

  onShownCardsChanged: Qt.callLater(refit)

  // A card swiped off its side: that one notification is forgotten through
  // the notifications service's forget call (omamobile-omarchy patch 0019),
  // the call the phone's shade makes, so it leaves the toasts, the history
  // and the shade too. Nothing of the notification runs.
  property var forgetQueue: []
  function dismiss(file) {
    if (!file || dismissed[file]) return
    var marks = {}
    for (var k in dismissed) marks[k] = dismissed[k]
    marks[file] = Date.now()
    dismissed = marks
    forgetQueue = forgetQueue.concat([file])
    noteActivity()
    Qt.callLater(runForget)
  }

  function runForget() {
    if (forgetProc.running || forgetQueue.length === 0) return
    forgetProc.command = ["sh", "-c",
      "dir=$1; shift; for name; do qs ipc -p \"$dir\" call notifications forget \"$name\"; done; exit 0",
      "sh", Quickshell.shellDir].concat(forgetQueue)
    forgetQueue = []
    forgetProc.running = true
  }

  function pruneDismissed(raw) {
    var present = Glance.fileNames(raw)
    var marks = {}
    var any = false
    for (var k in dismissed) {
      if (!present[k]) continue
      if (Date.now() - dismissed[k] > 15000) continue
      marks[k] = dismissed[k]
      any = true
    }
    dismissed = any ? marks : ({})
  }

  function toggleCard(file) {
    var next = {}
    for (var k in expanded) next[k] = expanded[k]
    if (next[file]) delete next[file]
    else next[file] = true
    expanded = next
    noteActivity()
  }

  // The card under a point of the glance, or null.
  function cardAt(item, x, y) {
    for (var i = 0; i < cardsRepeater.count; i++) {
      var card = cardsRepeater.itemAt(i)
      if (!card || !card.visible) continue
      var p = item.mapToItem(card, x, y)
      if (p.x >= 0 && p.y >= 0 && p.x <= card.width && p.y <= card.height) return card
    }
    return null
  }
  onHeightChanged: Qt.callLater(refit)

  // A typed key on the glance moves to the PIN view and keeps the key: a
  // digit (or, for a password, any character) goes into the field.
  Keys.onPressed: function(event) {
    if (!showing) return
    var t = event.text
    var printable = t.length === 1 && t.charCodeAt(0) >= 32 && !(event.modifiers & Qt.ControlModifier)
    if (printable && lock.inputEnabled && !lock.authenticatingPassword
        && (!lock.padShown || (t >= "0" && t <= "9"))) {
      if (lock.failureMessage.length > 0) lock.clearFailureRequested()
      lock.passwordTextEdited(lock.passwordText + t)
    } else if (!printable && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter
               && event.key !== Qt.Key_Up && event.key !== Qt.Key_Space) {
      return
    }
    reveal()
    event.accepted = true
  }

  Connections {
    target: glance.lock
    enabled: glance.active
    function onInputEnabledChanged() { if (glance.lock.inputEnabled) glance.show() }
    function onWakeSerialChanged() { glance.armWakeGuard(); glance.show() }
    function onBlankSerialChanged() { glance.show() }
    function onDisplayDarkChanged() { if (!glance.lock.displayDark) glance.armWakeGuard() }
    function onWakeRequested() { glance.noteActivity() }
    // Text that reaches the field another way still shows the PIN view.
    function onPasswordTextChanged() { if (glance.showing && glance.lock.passwordText.length > 0) glance.reveal() }
  }

  Component.onCompleted: if (active) { refresh(); Qt.callLater(function() { if (glance.showing) glance.forceActiveFocus() }) }
  onActiveChanged: if (active) refresh()

  // Back to the glance after 15 s on the PIN view with nothing typed,
  // counted on the wall clock as the lock's blank timer is: a countdown
  // frozen by sleep would otherwise pick up where it stopped after resume.
  Timer {
    id: idleTimer
    objectName: "lockGlanceIdle"
    property int returnAfter: 15000
    // When the PIN view last had input, or the countdown began.
    property double since: 0
    interval: 1000
    repeat: true
    running: glance.active && !glance.shown && glance.lock.passwordText.length === 0 && !glance.lock.authenticatingPassword
    onRunningChanged: if (running) since = Date.now()
    onTriggered: {
      if (!(since > 0)) since = Date.now()
      else if (Date.now() - since >= returnAfter) glance.show()
    }
  }

  // The notification files have no change signal to watch, so they are read
  // again every few seconds while the lock is in use, and not while it sits
  // dark: the lock blanks the screen 10 s after the last input.
  Timer {
    id: pollTimer
    interval: 5000
    repeat: true
    running: glance.active && glance.polling
    onTriggered: {
      if (Date.now() - glance.lastActivity > 20000) glance.polling = false
      else glance.refresh()
    }
  }

  // Quickshell's clock waits for the next minute on a timer, and a sleep
  // stops that timer but not the time: after a wake it showed the time from
  // before the sleep until the rest of that minute had run, up to 60 s. So
  // it is off while the display is dark; turned back on at a wake, it reads
  // the time at once.
  SystemClock {
    id: clock
    objectName: "lockGlanceClock"
    precision: SystemClock.Minutes
    enabled: !glance.lock || !glance.lock.displayDark
  }

  // The player the media controls show; its position asked for only while
  // the lock is lit.
  LockMediaSource {
    id: mediaSource
    ticking: glance.active && !!glance.lock && !glance.lock.displayDark
  }

  Process {
    id: notificationsProc
    command: ["bash", "-c", "shopt -s nullglob; set -- \"$1\"*.json \"$1\"history/*.json; (($#)) && awk 1 \"$@\" 2>/dev/null; true",
              "--", glance.home + "/.local/state/omarchy/notifications/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        glance.notificationsRaw = String(text || "")
        glance.pruneDismissed(glance.notificationsRaw)
      }
    }
  }

  Process {
    id: forgetProc
    onExited: {
      glance.runForget()
      glance.refresh()
    }
  }

  FileView {
    path: glance.active ? glance.home + "/.local/state/omarchy/toggles/lock-hide-notification-text" : ""
    watchChanges: true
    printErrors: false
    onLoaded: glance.hideText = true
    onLoadFailed: glance.hideText = false
    onFileChanged: reload()
  }

  FileView {
    path: glance.active ? glance.home + "/.local/state/omarchy/notifications/quiet.json" : ""
    watchChanges: true
    printErrors: false
    onLoaded: glance.doNotDisturb = Glance.doNotDisturb(text())
    onLoadFailed: glance.doNotDisturb = false
    onFileChanged: reload()
  }

  FileView {
    path: glance.active ? glance.home + "/.local/state/omamobile/weather.json" : ""
    watchChanges: true
    printErrors: false
    onLoaded: glance.weatherRaw = text()
    onLoadFailed: glance.weatherRaw = ""
    onFileChanged: reload()
  }

  FileView {
    // The bar's clock format, read whatever the lock shows, at once (a small
    // file), again on every change and each time the glance comes back. A
    // read that fails (shell.json being replaced) keeps the last format.
    id: shellFile
    path: glance.home + "/.config/omarchy/shell.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onLoaded: {
      var format = Glance.barClockFormat(text())
      if (format !== null) glance.barClockFormat = format
    }
    onFileChanged: reload()
  }

  // ---------------------------------------------------------------- PIN view

  // The time, small, above the PIN view's hint or field.
  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"

  Text {
    id: pinClock
    objectName: "lockPinClock"
    textFormat: Text.PlainText
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.max(glance.lock ? glance.lock.pinClockTop : Style.space(28), glance.pinTop - Style.space(26) - height)
    visible: glance.progress < 1
    opacity: 1 - glance.progress
    text: Qt.formatDateTime(clock.date, Glance.timeFormat(glance.twelveHour))
    color: "#ffffff"
    font.family: glance.uiFont
    font.weight: Font.Light
    font.pixelSize: Math.max(28, Style.space(32))
    font.letterSpacing: -0.5
  }

  // Media controls in one row under the battery, above the small clock;
  // left out when the PIN view has no room for them there.
  LockMedia {
    id: pinMedia
    objectName: "lockPinMedia"
    anchors.horizontalCenter: parent.horizontalCenter
    y: Style.space(72)
    width: Math.min(Style.space(380), parent.width - Style.space(32))
    height: implicitHeight
    compact: true
    textColor: Commons.Color.lock.text
    player: glance.active ? mediaSource.player : null
    hideText: glance.hideText
    readonly property bool fits: y + implicitHeight + Style.space(12) <= pinClock.y
    visible: !!player && fits && glance.progress < 1
    opacity: 1 - glance.progress
    onActivity: glance.lock.wakeRequested()
  }

  // ---------------------------------------------------------------- glance

  Item {
    id: glanceLayer
    objectName: "lockGlanceView"
    anchors.fill: parent
    visible: glance.progress > 0
    enabled: glance.showing
    opacity: glance.progress

    Item {
      id: content
      anchors.fill: parent
      // Follows a swipe a little, and rises as the PIN view comes in.
      transform: Translate {
        y: Math.min(0, swipe.dragY) * 0.4 - Style.space(40) * (1 - glance.progress)
      }

      // Subtle alpine top & bottom atmospheric vignettes for crisp contrast
      Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height * 0.42
        gradient: Gradient {
          GradientStop { position: 0.0; color: Qt.rgba(0.04, 0.08, 0.14, 0.46) }
          GradientStop { position: 1.0; color: Qt.rgba(0.04, 0.08, 0.14, 0.0) }
        }
      }
      Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height * 0.28
        gradient: Gradient {
          GradientStop { position: 0.0; color: Qt.rgba(0.03, 0.05, 0.09, 0.0) }
          GradientStop { position: 1.0; color: Qt.rgba(0.03, 0.05, 0.09, 0.62) }
        }
      }

      Column {
        id: header
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.105)
        width: Math.min(Style.space(400), parent.width - Style.space(32))
        spacing: 0

        // Minimal lock glyph above clock (Android 16 style)
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          bottomPadding: Style.space(10)
          textFormat: Text.PlainText
          text: "󰌾"
          color: Qt.rgba(1, 1, 1, 0.78)
          font.family: Style.font.family
          font.pixelSize: 18
        }

        Text {
          id: timeLabel
          objectName: "lockGlanceTime"
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: Glance.glanceTime(clock.date, glance.twelveHour)
          color: "#ffffff"
          style: Text.Outline
          styleColor: Qt.rgba(0, 0, 0, 0.22)
          font.family: glance.uiFont
          font.weight: Font.Light
          font.pixelSize: Math.round(Math.min(112, Math.max(76, parent.width * 0.26)))
          font.letterSpacing: -3.0
          fontSizeMode: Text.HorizontalFit
          minimumPixelSize: Style.font.display
        }

        Text {
          objectName: "lockGlanceDate"
          width: parent.width
          topPadding: Style.space(6)
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: Qt.formatDate(clock.date, "dddd, MMMM d").toUpperCase()
          color: Qt.rgba(1, 1, 1, 0.90)
          style: Text.Outline
          styleColor: Qt.rgba(0, 0, 0, 0.28)
          font.family: glance.uiFont
          font.weight: Font.Medium
          font.pixelSize: 13
          font.letterSpacing: 1.8
          elide: Text.ElideRight
        }

        Text {
          objectName: "lockGlanceWeather"
          width: parent.width
          topPadding: Style.space(8)
          visible: glance.weatherText.length > 0
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: glance.weatherText
          color: Qt.rgba(1, 1, 1, 0.78)
          font.family: glance.uiFont
          font.pixelSize: 14
          elide: Text.ElideRight
        }
      }

      // Between the header and the hint; the cards that don't fit fold
      // into the "more" line.
      Item {
        id: cardsArea
        anchors.horizontalCenter: parent.horizontalCenter
        y: header.y + header.height + Style.space(40)
        width: header.width
        height: Math.max(0, hint.y - Style.space(24) - y)
        onHeightChanged: Qt.callLater(glance.refit)

        Column {
          id: cardsColumn
          objectName: "lockGlanceCards"
          width: parent.width
          spacing: Style.space(10)

          LockMedia {
            id: glanceMedia
            objectName: "lockGlanceMedia"
            width: cardsColumn.width
            height: implicitHeight
            player: glance.active ? mediaSource.player : null
            hideText: glance.hideText
            onActivity: glance.noteActivity()
            onImplicitHeightChanged: Qt.callLater(glance.refit)
            onVisibleChanged: Qt.callLater(glance.refit)
          }

          Repeater {
            id: cardsRepeater
            model: glance.shownCards

            NotificationCard {
              required property var modelData
              required property int index
              objectName: "lockGlanceCard"
              width: cardsColumn.width
              visible: index < glance.fitCount
              app: modelData.app
              appIcon: modelData.appIcon
              image: modelData.image
              glyph: modelData.glyph
              urgency: modelData.urgency
              timestamp: modelData.timestamp
              summary: modelData.summary
              body: modelData.body
              detail: modelData.detail
              readonly property bool open: !!glance.expanded[modelData.file]
              summaryLines: open ? 2 : 1
              bodyLines: open ? 4 : 1
              cornerRadius: Style.cornerRadius
              fontFamily: Style.font.family
              swipeEnabled: false
              closeButtonShown: false
              // No actions from the lock: a tap opens or closes the card
              // (the glance's touch area below does it; this is the same
              // for a click that reaches the card), and a card swiped off
              // its side (the touch area moves it, the card's own
              // finishSwipe from patch 0017 decides) is forgotten.
              onCardClicked: glance.toggleCard(modelData.file)
              onCloseRequested: glance.dismiss(modelData.file)
              onImplicitHeightChanged: Qt.callLater(glance.refit)
            }
          }

          Text {
            id: moreLabel
            objectName: "lockGlanceMore"
            width: parent.width
            visible: glance.moreText.length > 0
            topPadding: Style.space(2)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: glance.moreText
            color: Commons.Color.lock.placeholder
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            elide: Text.ElideRight
          }

          Text {
            objectName: "lockGlanceQuiet"
            width: parent.width
            // Keep the empty lockscreen serene over the alpine wallpaper
            visible: false
            textFormat: Text.PlainText
            text: ""
          }
        }
      }

      // Frosted Android 16 unlock hint pill + subtle bottom gesture bar
      Rectangle {
        id: hint
        objectName: "lockGlanceHint"
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - Style.space(34)
        height: 36
        width: Math.min(parent.width - Style.space(48), hintText.implicitWidth + 36)
        radius: height / 2
        color: Qt.rgba(0.08, 0.12, 0.18, 0.52)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)

        Text {
          id: hintText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Swipe up to unlock"
          color: Qt.rgba(1, 1, 1, 0.88)
          font.family: glance.uiFont
          font.pixelSize: 13
          font.weight: Font.Medium
          font.letterSpacing: 0.3
        }
      }

      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        width: 120
        height: 4
        radius: 2
        color: Qt.rgba(1, 1, 1, 0.72)
      }
    }

    // Over everything, cards included. The first 12 px of a drag decide its
    // way: mostly sideways on a card swipes that card (off its side, past
    // 35 % or a flick, dismisses it); mostly vertical is the swipe up to the
    // PIN view (a clear drag, 8 % of the height, or a quick flick), from a
    // card too. A tap on a card opens or closes it, a tap anywhere else does
    // nothing, and a touch that wakes a dark screen only wakes it.
    MouseArea {
      id: swipe
      objectName: "lockGlanceSwipe"
      anchors.fill: parent
      property real startY: 0
      property real startX: 0
      property double startAt: 0
      property real dragY: 0
      // This touch woke the screen (glance.wakeTouch): it does nothing else.
      property bool wakeOnly: false
      // "", "x" (a card swipe) or "y" (toward the PIN view), from the first
      // 12 px of movement.
      property string axis: ""
      property var swipeCard: null
      property real lastX: 0
      property double lastAt: 0
      property real velocityX: 0
      onPressed: function(mouse) {
        wakeOnly = glance.wakeTouch()
        startY = mouse.y
        startX = mouse.x
        startAt = Date.now()
        lastX = mouse.x
        lastAt = startAt
        velocityX = 0
        dragY = 0
        axis = ""
        swipeCard = null
      }
      onPositionChanged: function(mouse) {
        if (wakeOnly) return
        var dx = mouse.x - startX
        var dy = mouse.y - startY
        if (!axis && Math.max(Math.abs(dx), Math.abs(dy)) >= Style.space(12)) {
          axis = Math.abs(dx) > Math.abs(dy) ? "x" : "y"
          if (axis === "x") {
            var card = glance.cardAt(swipe, startX, startY)
            swipeCard = card && !card.dismissing ? card : null
          }
        }
        if (axis === "y") dragY = dy
        if (axis === "x" && swipeCard) {
          var t = Date.now()
          if (t > lastAt) velocityX = (mouse.x - lastX) * 1000 / (t - lastAt)
          lastX = mouse.x
          lastAt = t
          swipeCard.swipeOffset = dx
          swipeCard.swipeVelocity = velocityX
        }
      }
      onReleased: function(mouse) {
        var moved = mouse.y - startY
        dragY = 0
        if (wakeOnly) {
          wakeOnly = false
          return
        }
        if (axis === "x") {
          if (swipeCard) swipeCard.finishSwipe()
          swipeCard = null
          return
        }
        var quick = Date.now() - startAt < 300 && moved < -Style.space(24)
        if (axis === "y" && (moved < -glance.height * 0.08 || quick)) {
          glance.reveal()
          return
        }
        if (Math.abs(moved) < Style.space(12) && Math.abs(mouse.x - startX) < Style.space(12)) {
          // A media control's tap; elsewhere on the media card, nothing.
          var control = glanceMedia.visible ? glanceMedia.buttonAt(swipe, mouse.x, mouse.y) : null
          if (control) {
            glanceMedia.run(control.action)
            return
          }
          var card = glance.cardAt(swipe, mouse.x, mouse.y)
          if (card) glance.toggleCard(card.modelData.file)
        }
      }
      onCanceled: {
        dragY = 0
        wakeOnly = false
        if (swipeCard) {
          swipeCard.swipeVelocity = 0
          swipeCard.swipeOffset = 0
        }
        swipeCard = null
      }
    }
  }
}
