import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool syncingPasswordText: false
  // Touch-only devices: a number pad under the field (the lock-keypad toggle).
  property bool keypad: false
  // A phone with a fingerprint sensor under the display has it in the lower
  // third of the screen, where the pad would otherwise sit: a finger on the
  // sensor pressed a key. With fingerprints set up, the pad keeps the lower
  // third clear, and a hint above the field says either works, as on Android.
  readonly property bool keypadClearsSensor: keypad && fingerprintConfigured
  // A password rather than a PIN (the credential-password toggle): the lock
  // starts on the text field and the on-screen keyboard instead of the pad.
  // The ABC/123 switch in the field swaps either way, so a password with
  // letters and digits can always be typed.
  property bool passwordFirst: false
  // The glance view (LockGlance.qml) over the PIN view on touch-only
  // devices: the PIN view's parts fade in as it goes, and are hidden while it
  // is up. The lock bumps wakeSerial when the screen is woken and
  // blankSerial when it goes dark, and each brings the glance back; while
  // displayDark, a touch only wakes the screen.
  property int wakeSerial: 0
  property int blankSerial: 0
  property bool displayDark: false
  // Double tap to wake: on a touch-only lock no touch on the dark screen
  // wakes it; omamobile-doubletap recognises the double tap (and ignores it
  // with the phone in a pocket, by proximity) and wakes the lock through
  // its IPC. A computer's lock wakes on any input as before.
  function darkTapWakes() {
    return !keypad
  }
  readonly property real pinOpacity: 1 - glance.progress
  readonly property bool pinVisible: glance.progress < 1
  property bool switchedInput: false
  readonly property bool padShown: keypad && (passwordFirst === switchedInput)
  readonly property real inputSwitchReserve: keypad ? Math.round(inputSwitch.implicitWidth + 12) : 0
  readonly property real fieldSideReserve: Math.max(fingerprintReserve, inputSwitchReserve)
  // A phone asks for the layout below with OMAMOBILE_LOCK_AROUND_SENSOR=1
  // in the shell's environment (its device package's shell-env.d). Every
  // other phone keeps the lock as it was, the file below unread.
  readonly property bool layoutAroundSensor: Quickshell.env("OMAMOBILE_LOCK_AROUND_SENSOR") === "1"
  // Where the sensor is, from the phone's fingerprint bridge
  // (/run/omamobile-fp-ui/state.json: its centre and radius in panel pixels
  // and the panel's size), as fractions of the screen's height; -1 when the
  // file is missing or makes no sense. A sensor that starts in the upper
  // half of the panel makes no sense: the pad above it would have no room.
  // Without it the sensor is taken to start a third of the way up the
  // screen, as before. Phones differ: the Pixel 10a's starts at 68 % of the
  // height, its words and keys went over it.
  property real sensorTopFraction: -1
  property real sensorBottomFraction: -1
  // Read only in portrait, the panel's own orientation.
  readonly property bool sensorKnown: keypadClearsSensor && sensorTopFraction > 0 && height > width
  readonly property int sensorTopY: sensorKnown ? Math.round(height * sensorTopFraction) : Math.round(height * 0.66)
  readonly property int sensorBottomY: sensorKnown ? Math.round(height * sensorBottomFraction) : height
  readonly property int keypadBottomMargin: sensorKnown ? height - sensorTopY + Style.space(16)
    : Math.round(height * (keypadClearsSensor ? 0.34 : 0.08))
  // With the sensor known and room under it, "Emergency call" goes below the
  // sensor rather than between the pad and the sensor.
  readonly property bool emergencyBelowSensor: sensorKnown && padShown
    && sensorBottomY + Style.space(20) + Style.space(44) <= height
  // The top of the screen is the status line's (the battery, and the
  // camera cutout of a phone), then the PIN view's small clock: the pad
  // shrinks before its field and the line above it run into those.
  readonly property int pinClockTop: layoutAroundSensor && keypad ? Style.space(56) : Style.space(24)
  readonly property int pinTopReserve: layoutAroundSensor && keypad
    ? pinClockTop + Math.round(Style.font.display * 1.3) + Style.space(22) : Style.space(48)

  function readSensor(text) {
    var s = null
    try { s = JSON.parse(String(text || "")) } catch (e) { s = null }
    var num = function(v) { return typeof v === "number" && isFinite(v) }
    var ok = !!s && num(s.y) && num(s.r) && num(s.h) && s.h > 0 && s.r > 0
      && s.y - s.r >= s.h / 2 && s.y + s.r < s.h
    sensorTopFraction = ok ? (s.y - s.r) / s.h : -1
    sensorBottomFraction = ok ? (s.y + s.r) / s.h : -1
  }
  // Whichever line sits above the field with the number pad, for its room.
  readonly property Item keypadLineAbove: keypadHint.visible || !unavailableNotice.visible ? keypadHint : unavailableNotice

  readonly property string placeholderText: padShown ? "Enter PIN" : Commons.I18n.t("lock.enterPassword")
  // No wider than the screen allows: 381 px ran off a 360 px wide phone.
  readonly property int fieldWidth: layoutAroundSensor && width > 0
    ? Math.min(381, Math.round(width - Style.space(48))) : 381
  readonly property int fieldHeight: 67
  readonly property int outlineThickness: 3
  readonly property int fieldFontSize: Math.round(Style.font.heading * 1.125)
  readonly property int passwordDotFontSize: Math.round(Style.font.heading * 1.33)
  readonly property int passwordDotLetterSpacing: Math.round(Style.font.heading * 0.19)
  // Space to keep clear on each side of the field for the fingerprint icon
  // (icon width plus a gap) so the centered dots never run under it.
  readonly property real fingerprintReserve: fingerprintConfigured ? Math.round(fingerprintIcon.implicitWidth + 12) : 0
  // Shrink the dots to fit once the password outgrows the field, so every
  // keystroke stays visible — otherwise long passwords clip with no feedback.
  readonly property real passwordDotScale: dotMetrics.advanceWidth > 0
    ? Math.min(1, (passwordInput.width - 4) / dotMetrics.advanceWidth)
    : 1
  readonly property bool showPasswordCursor: inputEnabled && !authenticatingPassword && failureMessage.length === 0
  readonly property bool errorState: failureMessage.length > 0
  readonly property var inputBorderSpec: errorState
    ? Border.surfaceSpec("lock", "border-error", Commons.Color.lock.borderError, root.outlineThickness, "border-alpha")
    : Border.surfaceSpec("lock", "border-active", Commons.Color.lock.borderActive, root.outlineThickness, "border-alpha")

  // A video wallpaper shows its still poster: nothing plays behind the lock.
  readonly property bool video: Util.isVideoPath(root.backgroundPath)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()

  function forcePasswordFocus() {
    if (glance.showing) { glance.forceActiveFocus(); return }
    if (padShown) {
      keypadKeys.forceActiveFocus()
      return
    }
    // A field that already has focus gets no new focus-in, so an on-screen
    // keyboard that hid (a failed attempt disables the field) is not asked
    // back. Move focus off and back.
    if (keypad && passwordInput.activeFocus) keypadKeys.forceActiveFocus()
    passwordInput.forceActiveFocus()
  }

  function switchInput() {
    switchedInput = !switchedInput
    wakeRequested()
    Qt.callLater(forcePasswordFocus)
  }

  onAuthenticatingPasswordChanged: {
    if (!authenticatingPassword && keypad && !padShown) Qt.callLater(forcePasswordFocus)
    if (!authenticatingPassword && padShown) foldTimer.restart()
  }

  // A number-pad lock wants no on-screen keyboard, but one can show over the
  // lock (it is allowed there for the ABC switch) when the field's input
  // method wakes up: at lock and after each attempt. Fold it then
  // (squeekboard's sm.puri.OSK0; harmless without it). Nothing here touches
  // the field, its focus or the PIN.
  function foldKeyboard() {
    Quickshell.execDetached(["busctl", "--user", "call", "sm.puri.OSK0", "/sm/puri/OSK0",
                             "sm.puri.OSK0", "SetVisible", "b", "false"])
  }
  onPadShownChanged: if (padShown) foldTimer.restart()
  Timer {
    id: foldTimer
    interval: 400
    // only on a lock taking input (not the style preview's copy)
    running: root.padShown && root.inputEnabled
    onTriggered: if (root.padShown && root.inputEnabled) root.foldKeyboard()
  }

  FileView {
    id: sensorFile
    path: root.layoutAroundSensor && root.keypadClearsSensor ? "/run/omamobile-fp-ui/state.json" : ""
    watchChanges: true
    printErrors: false
    onLoaded: root.readSensor(text())
    onLoadFailed: root.readSensor("")
    onFileChanged: reload()
  }

  // The fingerprint stack can start after the lock is up (at boot, or
  // started again), and the bridge writes the file only then, into a
  // directory the stack makes: before that there is nothing to watch. So
  // while the lock is shown and has no sensor, look for the file again
  // every 2 s, as the phone shell's fingerprint plugin does; each reload()
  // sets the watch up again, so the file is followed once it is there.
  Timer {
    objectName: "lockSensorRetry"
    interval: 2000
    repeat: true
    triggeredOnStart: true
    running: sensorFile.path !== "" && root.loadBackground && root.sensorTopFraction < 0
    onTriggered: sensorFile.reload()
  }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/toggles/credential-password"
    watchChanges: true
    printErrors: false
    onLoaded: root.passwordFirst = true
    onLoadFailed: root.passwordFirst = false
    onFileChanged: reload()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  // Waking a DPMS-blanked display can stall the compositor for seconds while
  // the monitor modesets, so the wake key's release arrives late and client-side
  // key repeat floods the field with that character. A held key has no business
  // typing a password; only holding Backspace/Delete to clear stays useful.
  function dropsAutoRepeat(key) {
    return key !== Qt.Key_Backspace && key !== Qt.Key_Delete
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  // The field loses focus while a password is checked (it is disabled then),
  // and forcing focus onto it would not stick until the check ends.
  function restorePasswordFocus() {
    if (!inputEnabled || !passwordInput.enabled) return
    // With the number pad the keys hold focus, not the field.
    if (padShown ? !keypadKeys.activeFocus : !passwordInput.activeFocus) forcePasswordFocus()
  }

  onPasswordTextChanged: syncPasswordText()
  onInputEnabledChanged: {
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // A VT switch, which the NVIDIA driver forces around every suspend, takes the
  // keyboard away and Qt drops the field's focus with it. Nothing gives it back
  // when the keyboard returns, so typing went nowhere until the field was clicked.
  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    syncPasswordText()
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // Measures the masked password at full size; passwordDotScale compares this
  // against the field width to decide how far the dots must shrink to fit.
  TextMetrics {
    id: dotMetrics
    font.family: Style.font.family
    font.pixelSize: root.passwordDotFontSize
    font.letterSpacing: root.passwordDotLetterSpacing
    text: "●".repeat(passwordInput.text.length)
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    BackgroundMedia {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      // Decode only once sized, at the lock's own size: an unsized first
      // request decoded the file at its native resolution, then again once
      // sized. That size is what the lock service keeps decoded ahead of the
      // lock, so the first frame has the wallpaper.
      cached: true
      constrainDecode: true
      decodeSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25
      contrast: -0.08
    }

    // Smooth frosted Look backdrop that fades in behind the PIN pad
    Item {
      anchors.fill: parent
      visible: root.pinVisible && root.pinOpacity > 0
      opacity: root.pinOpacity
      Rectangle {
        anchors.fill: parent
        color: Commons.Color.popups.background
      }
      Image {
        anchors.fill: parent
        source: "file://" + Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/backgrounds/backdrop-frosted.jpg"
        visible: status === Image.Ready
        fillMode: Image.PreserveAspectCrop
        smooth: true
        sourceSize.width: Math.min(2560, Math.max(540, Math.ceil(parent.width * Screen.devicePixelRatio)))
        sourceSize.height: Math.min(2560, Math.max(540, Math.ceil(parent.height * Screen.devicePixelRatio)))
        cache: false
        asynchronous: true
      }
      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.05, 0.08, 0.13, 0.28)
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: !root.keypad
      onClicked: {
        if (root.displayDark && !root.darkTapWakes()) return
        root.wakeRequested()
        root.forcePasswordFocus()
      }
      onPositionChanged: if (!(root.keypad && root.displayDark)) root.wakeRequested()
    }

    Item {
      id: keypadKeys
      Keys.onPressed: function(event) {
        if (!numberPad.enabled) return
        root.wakeRequested()
        // As in the field: a held key types nothing (Omarchy 4.5's guard).
        if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
          event.accepted = true
          return
        }
        if (event.text.length === 1 && event.text >= "0" && event.text <= "9") numberPad.digit(event.text)
        else if (event.key === Qt.Key_Backspace) numberPad.backspace()
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) numberPad.enter()
        else if (event.key === Qt.Key_Escape) root.passwordTextEdited("")
        else return
        event.accepted = true
      }
    }

    Keypad {
      id: numberPad
      objectName: "lockKeypad"
      visible: root.padShown && root.pinVisible
      opacity: root.pinOpacity
      enabled: root.inputEnabled && !root.authenticatingPassword
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: root.keypadBottomMargin
      // what is left above it for the field, the line over it and a margin
      maxHeight: parent.height - root.keypadBottomMargin - root.fieldHeight - Style.space(40)
        - (root.keypadLineAbove.visible ? root.keypadLineAbove.height + Style.space(18) : 0) - root.pinTopReserve
      onDigit: function(value) {
        root.wakeRequested()
        if (root.failureMessage.length > 0) root.clearFailureRequested()
        root.passwordTextEdited(root.passwordText + value)
      }
      onBackspace: {
        root.wakeRequested()
        root.passwordTextEdited(root.passwordText.slice(0, -1))
      }
      onEnter: {
        var submitted = root.passwordText
        root.passwordTextEdited("")
        if (submitted.length > 0) root.submitPassword(submitted)
      }
    }

    Rectangle {
      id: inputField
      objectName: "lockPinField"
      readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
      readonly property int borderTop: 1
      readonly property int borderRight: 1
      readonly property int borderBottom: 1
      readonly property int borderLeft: 1
      visible: root.pinVisible
      opacity: root.pinOpacity
      width: Math.min(Style.space(340), parent.width - Style.space(64))
      height: 58
      anchors.horizontalCenter: parent.horizontalCenter
      y: root.padShown ? numberPad.y - Style.space(34) - height
        : root.keypad ? Math.round(parent.height * 0.22)
        : Math.round((parent.height - height) / 2)
      color: Qt.rgba(0.08, 0.12, 0.19, 0.62)
      border.width: root.errorState ? 2 : 1
      border.color: root.errorState ? Commons.Color.lock.borderError : Qt.rgba(1, 1, 1, 0.18)
      radius: height / 2
      clip: true

      TextInput {
        id: passwordInput
        anchors.fill: parent
        anchors.topMargin: inputField.borderTop
        // Reserve the fingerprint icon's width on both sides so the centered
        // dots stay symmetric and never slide under the icon as they grow.
        anchors.rightMargin: inputField.borderRight + 18 + root.fieldSideReserve
        anchors.bottomMargin: inputField.borderBottom
        anchors.leftMargin: inputField.borderLeft + 18 + root.fieldSideReserve
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: TextInput.AlignHCenter
        activeFocusOnPress: !root.padShown
        clip: true
        enabled: root.inputEnabled && !root.authenticatingPassword
        readOnly: root.authenticatingPassword
        echoMode: TextInput.Password
        passwordCharacter: "\u25CF"
        passwordMaskDelay: 0
        color: Commons.Color.lock.text
        selectionColor: Commons.Color.lock.selection
        selectedTextColor: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.passwordDotFontSize * root.passwordDotScale)) : root.fieldFontSize
        font.letterSpacing: text.length > 0 ? root.passwordDotLetterSpacing * root.passwordDotScale : 0
        cursorVisible: activeFocus && root.showPasswordCursor && text.length > 0
        cursorDelegate: Rectangle {
          width: 2
          color: Commons.Color.lock.text
          visible: passwordInput.cursorVisible
        }

        onTextChanged: {
          if (!root.syncingPasswordText) root.passwordTextEdited(text)
          if (text.length > 0) {
            root.wakeRequested()
          }
          if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
        }

        onAccepted: {
          var submitted = root.passwordText
          root.passwordTextEdited("")
          if (submitted.length > 0) root.submitPassword(submitted)
        }

        Keys.onPressed: function(event) {
          root.wakeRequested()
          if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
            root.passwordTextEdited("")
            event.accepted = true
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.fill: passwordInput
        text: root.authenticatingPassword ? Commons.I18n.t("lock.checking") : (root.failureMessage.length > 0 ? root.failureMessage : root.placeholderText)
        visible: passwordInput.text.length === 0
        color: root.authenticatingPassword ? "#ffffff" : (root.failureMessage.length > 0 ? Commons.Color.lock.textError : Qt.rgba(1, 1, 1, 0.52))
        font.family: inputField.uiFont
        font.pixelSize: 16
        font.weight: Font.Normal
        font.italic: !root.authenticatingPassword && root.failureMessage.length > 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }

      // ABC / 123 on touch-only devices: clean frosted pill switch
      Rectangle {
        id: inputSwitch
        objectName: "inputSwitch"
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: root.keypad
        width: 48
        height: 36
        radius: 18
        color: switchTap.pressed ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.10)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.padShown ? "ABC" : "123"
          color: Qt.rgba(1, 1, 1, 0.90)
          font.family: inputField.uiFont
          font.pixelSize: 12
          font.weight: Font.DemiBold
        }

        MouseArea {
          id: switchTap
          anchors.centerIn: parent
          width: Math.max(parent.width + 12, 56)
          height: inputField.height
          enabled: root.inputEnabled && !root.authenticatingPassword
          cursorShape: Qt.PointingHandCursor
          onClicked: root.switchInput()
        }
      }

      // Fingerprint hint pinned inside the field's right edge when a sensor is
      // enrolled, so the user knows they can touch to unlock instead of typing.
      // Matches hyprlock, which draws its fingerprint icon in the same spot.
      // A reader the shell cannot reach crosses out rather than disappears, so
      // it stops inviting touches that can never unlock.
      Text {
        id: fingerprintIcon
        objectName: "fingerprintIndicator"
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.rightMargin: inputField.borderRight + 18
        anchors.verticalCenter: parent.verticalCenter
        visible: root.fingerprintConfigured
        text: root.fingerprintUnavailable ? "󰺱" : "󰈷"
        color: root.fingerprintUnavailable ? Commons.Color.lock.textError : Commons.Color.lock.placeholder
        font.family: Style.font.family
        font.pixelSize: Math.round(root.fieldFontSize * 1.1)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }
    }

    // The crossed-out icon has no meaning to a user who has never seen it — it
    // is not intuitive that it signals a broken reader — so the words carry the
    // explanation and the icon only reinforces it.
    // With the number pad, the space under the field is the pad's, so the
    // notice goes above the field, where the hint below would otherwise be.
    Text {
      id: unavailableNotice
      objectName: "fingerprintUnavailableNotice"
      textFormat: Text.PlainText
      anchors.top: root.keypad ? undefined : inputField.bottom
      anchors.topMargin: root.keypad ? 0 : 18
      anchors.bottom: root.keypad ? inputField.top : undefined
      anchors.bottomMargin: root.keypad ? Style.space(18) : 0
      width: parent.width - Style.space(32)
      wrapMode: root.keypad ? Text.WordWrap : Text.NoWrap
      anchors.horizontalCenter: inputField.horizontalCenter
      visible: root.fingerprintConfigured && root.fingerprintUnavailable && root.pinVisible
      opacity: root.pinOpacity
      text: Commons.I18n.t("lock.fingerprintUnavailable")
      color: Commons.Color.lock.textError
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.italic: true
      horizontalAlignment: Text.AlignHCenter
    }

    // Touch-only devices with fingerprints: say that either unlocks. Not
    // while the reader is unavailable: the notice above says so instead.
    Text {
      id: keypadHint
      objectName: "keypadFingerprintHint"
      textFormat: Text.PlainText
      anchors.bottom: inputField.top
      anchors.bottomMargin: Style.space(18)
      anchors.horizontalCenter: inputField.horizontalCenter
      width: parent.width - Style.space(32)
      visible: root.keypadClearsSensor && !root.fingerprintUnavailable && root.pinVisible
      opacity: root.pinOpacity
      text: root.padShown ? "Touch the fingerprint sensor or enter your PIN"
        : "Touch the fingerprint sensor or enter your password"
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      wrapMode: Text.WordWrap
      horizontalAlignment: Text.AlignHCenter
    }

    // Hidden on Wi-Fi-only TB320FC tablet (no cellular modem / emergency dialer).
    Item {
      id: emergencyButton
      objectName: "lockEmergencyCall"
      visible: false
      width: 0
      height: 0
    }

    LockGlance {
      id: glance
      anchors.fill: parent
      lock: root
      pinTop: root.keypadClearsSensor ? keypadHint.y : inputField.y
    }

    // The battery, top right, over the glance and the PIN view alike; shown
    // only on a device that has one.
    LockBattery {
      objectName: "lockBattery"
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: Style.space(24)
      lit: !root.displayDark
      wakeSerial: root.wakeSerial
    }
  }
}
