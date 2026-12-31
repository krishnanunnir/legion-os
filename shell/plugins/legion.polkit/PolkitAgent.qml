import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PolkitModel.js" as PolkitModel

Item {
  id: root

  property string fontFamily: Style.font.menuFamily
  // Bound to the central [polkit] section in shell.toml via Commons.Color.qml.
  property color accent: Commons.Color.polkit.accent
  property color background: Commons.Color.polkit.background
  property color foreground: Commons.Color.polkit.text
  property color border: Commons.Color.polkit.border
  property color borderError: Commons.Color.polkit.borderError
  property var borderSpec: Border.surfaceSpec("polkit", errorFlash ? "border-error" : "border", errorFlash ? borderError : border, Math.max(1, Style.space(2)), "border-alpha")
  property color scrim: Commons.Color.polkit.scrim
  readonly property int cornerRadius: Style.cornerRadius
  property int contentMargin: Style.spacing.panelPadding
  property int fieldHeight: Math.max(Style.space(42), Style.spacing.controlHeight)

  property bool closing: false
  property bool submitted: false
  property string currentMessage: ""
  property string currentPrompt: ""
  property string currentSupplementary: ""
  property bool responseRequired: false
  property bool responseVisible: false
  property bool failed: false
  property bool errorFlash: false
  // pam_fprintd appears in the polkit PAM stack (a sensor is enrolled).
  property bool fingerprintConfigured: false
  // Lid shut right now — the reader is physically unreachable, so we fall back
  // to the password even when a sensor is enrolled. Refreshed per request.
  property bool laptopClosed: false
  property int shakeOffset: 0
  // Touch-only devices (the lock-keypad toggle) get a 123/ABC switch by the
  // field. The field asks the on-screen keyboard for its digit layout when
  // the credential is a PIN, and its full layout when it is a password (the
  // credential-password toggle); the switch swaps for this prompt.
  property bool touchKeypad: false
  property bool passwordFirst: false
  property bool switchedInput: false
  readonly property bool digitsInput: touchKeypad && (passwordFirst === switchedInput)
  // Omarchy's toggles, where its toggle tools and the lock look
  readonly property string togglesDir: Quickshell.env("HOME") + "/.local/state/omarchy/toggles"

  readonly property bool dialogVisible: polkitAgent.isActive || closing
  // We show one method at a time. Fingerprint owns the dialog while PAM is
  // waiting on the reader (lid open, sensor enrolled); the moment PAM asks for
  // a password — including immediately when the lid is shut and the clamshell
  // gate skips pam_fprintd — we switch to the password field instead.
  readonly property bool fingerprintMode: fingerprintConfigured && !laptopClosed && dialogVisible && !responseRequired && !submitted && !errorFlash
  readonly property int buttonRowHeight: Math.max(48, Style.space(48)) + Style.space(12)
  readonly property int cardBorderInset: Math.max(1, Style.space(2)) * 2
  readonly property int cardHeight: {
    var base = (fingerprintMode ? fieldHeight : (fieldHeight + buttonRowHeight)) + contentMargin * 2 + cardBorderInset
    return panel.height > 0 ? Math.min(base, Math.max(120, panel.height - Style.gapsOut * 2 - Style.space(44))) : base
  }
  // Password mode is a wide field; fingerprint mode collapses to a square that
  // just frames the centered sensor icon.
  readonly property int cardWidth: fingerprintMode ? Math.max(cardHeight, Style.space(180)) : Math.min(Style.space(312), Math.max(Style.space(260), panel.width - Style.gapsOut * 2))

  function authorizationLabel(message) {
    return message ? PolkitModel.authorizationLabel(message, I18n.t) : I18n.t("polkit.authenticationNeeded")
  }

  function loadPamConfig(raw) {
    fingerprintConfigured = PolkitModel.fingerprintConfiguredFromPamConfig(raw)
  }

  function refreshLidState() {
    if (!laptopClosedProc.running) laptopClosedProc.running = true
  }

  function resetSnapshot() {
    currentMessage = ""
    currentPrompt = ""
    currentSupplementary = ""
    responseRequired = false
    responseVisible = false
    failed = false
    errorFlash = false
    submitted = false
    passwordInput.text = ""
  }

  function syncFromFlow() {
    var flow = polkitAgent.flow
    if (!flow) return

    currentMessage = String(flow.message || "")
    currentPrompt = String(flow.inputPrompt || "")
    currentSupplementary = String(flow.supplementaryMessage || "")
    responseRequired = !!flow.isResponseRequired
    responseVisible = !!flow.responseVisible
    failed = !!flow.failed

    if (responseRequired) submitted = false
  }

  function beginFlow() {
    closeTimer.stop()
    errorTimer.stop()
    closing = false
    errorFlash = false
    submitted = false
    switchedInput = false
    passwordInput.text = ""
    refreshLidState()
    syncFromFlow()
    Qt.callLater(refocus)
  }

  function refocus() {
    if (!dialogVisible) return
    // In fingerprint mode there is no field to type into — park focus on the
    // key catcher so Escape still cancels; otherwise focus the password field.
    if (fingerprintMode) {
      keyCatcher.forceActiveFocus()
      return
    }
    // A field that already has focus gets no new focus-in, so the input
    // method (an on-screen keyboard) is not asked to show again: after a
    // wrong password the field was read-only for a moment, the keyboard hid,
    // and tapping the field did not bring it back. Move focus off and back.
    if (passwordInput.activeFocus) keyCatcher.forceActiveFocus()
    passwordInput.forceActiveFocus()
  }

  function submitResponse() {
    var flow = polkitAgent.flow
    if (!flow || !flow.isResponseRequired || submitted || errorFlash) return
    if (passwordInput.text.length === 0) return
    submitted = true
    errorFlash = false
    flow.submit(passwordInput.text)
    passwordInput.text = ""
    keyCatcher.forceActiveFocus()
  }

  function cancelRequest() {
    var flow = polkitAgent.flow
    passwordInput.text = ""
    submitted = false
    closing = true
    closeTimer.restart()
    if (flow) flow.cancelAuthenticationRequest()
  }

  function triggerFailureFeedback() {
    submitted = false
    errorFlash = true
    passwordInput.text = ""
    errorTimer.restart()
    shakeAnimation.restart()
    Qt.callLater(refocus)
  }

  Timer {
    id: closeTimer
    interval: 300
    repeat: false
    onTriggered: {
      closing = false
      resetSnapshot()
    }
  }

  Timer {
    id: errorTimer
    interval: 1200
    repeat: false
    onTriggered: {
      root.errorFlash = false
      // writable again: re-focus so an on-screen keyboard shows again
      Qt.callLater(root.refocus)
    }
  }

  SequentialAnimation {
    id: shakeAnimation
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: Style.duration(35); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: Style.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: Style.duration(55); easing.type: Easing.OutQuad }
  }
  FileView {
    path: root.togglesDir + "/lock-keypad"
    watchChanges: true
    printErrors: false
    onLoaded: root.touchKeypad = true
    onLoadFailed: root.touchKeypad = false
    onFileChanged: reload()
  }

  FileView {
    path: root.togglesDir + "/credential-password"
    watchChanges: true
    printErrors: false
    onLoaded: root.passwordFirst = true
    onLoadFailed: root.passwordFirst = false
    onFileChanged: reload()
  }

  FileView {
    id: pamEtcView
    path: "/etc/pam.d/polkit-1"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadPamConfig(text())
    onLoadFailed: pamUsrView.reload()
    onFileChanged: reload()
  }

  FileView {
    id: pamUsrView
    path: "/usr/lib/pam.d/polkit-1"
    watchChanges: true
    printErrors: false
    onLoaded: if (!pamEtcView.text()) root.loadPamConfig(text())
    onLoadFailed: if (!pamEtcView.text()) root.fingerprintConfigured = false
    onFileChanged: reload()
  }

  Process {
    id: laptopClosedProc
    command: ["bash", "-c", "omarchy-hw-laptop-closed && echo closed || echo open"]
    stdout: StdioCollector { id: laptopClosedOut; waitForEnd: true }
    onExited: root.laptopClosed = String(laptopClosedOut.text || "").trim() === "closed"
  }

  PolkitAgent {
    id: polkitAgent
    path: "/org/omarchy/PolkitAgent"

    onAuthenticationRequestStarted: root.beginFlow()
    onIsActiveChanged: {
      if (isActive) root.syncFromFlow()
      else if (!root.closing) root.resetSnapshot()
    }
    onIsRegisteredChanged: {
      if (isRegistered) console.log("omarchy polkit agent registered")
      else console.warn("omarchy polkit agent is not registered; another agent may be running")
    }
  }

  Connections {
    target: polkitAgent.flow

    function onIsResponseRequiredChanged() {
      root.syncFromFlow()
      if (!polkitAgent.flow || !polkitAgent.flow.isResponseRequired) passwordInput.text = ""
      Qt.callLater(root.refocus)
    }

    function onInputPromptChanged() { root.syncFromFlow() }
    function onResponseVisibleChanged() { root.syncFromFlow() }
    function onSupplementaryMessageChanged() { root.syncFromFlow() }
    function onFailedChanged() { root.syncFromFlow() }

    function onAuthenticationFailed() {
      root.syncFromFlow()
      root.triggerFailureFeedback()
    }

    function onAuthenticationSucceeded() {
      root.closing = true
      closeTimer.restart()
    }

    function onAuthenticationRequestCancelled() {
      root.closing = true
      closeTimer.restart()
    }
  }

  PanelWindow {
    id: panel
    // Right-to-left languages read this window mirrored.
    Binding { target: panel.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
    Binding { target: panel.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

    visible: root.dialogVisible
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-polkit"
    // Top, not Overlay: an on-screen keyboard (squeekboard) is a top-layer
    // surface that maps when the field takes focus, after this one, so it is
    // drawn above the prompt; on the overlay layer the prompt covered it.
    WlrLayershell.layer: WlrLayer.Top
    // OnDemand still takes the keyboard when the prompt maps. Exclusive would
    // also send every touch to this surface, so an on-screen keyboard (a
    // touch-only device's only way to type the password) could not be used.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    // Normal: stay out of other surfaces' exclusive zones, such as the area
    // an on-screen keyboard reserves.
    exclusionMode: ExclusionMode.Normal

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.refocus()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: root.shakeOffset
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: root.refocus() }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            root.cancelRequest()
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.responseRequired) root.submitResponse()
            event.accepted = true
          }
        }
      }

      // Fingerprint mode shows the sensor icon + a touch Cancel pill so users
      // without a hardware keyboard are never trapped.
      Column {
        anchors.centerIn: parent
        visible: root.fingerprintMode
        spacing: Style.space(12)

        OpticalGlyph {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.round(root.fieldHeight * 0.7)
          height: width
          text: "\udb80\ude37"
          fontFamily: root.fontFamily
          fontSize: Math.round(root.fieldHeight * 0.7)
          color: root.errorFlash ? Commons.Color.polkit.textError : root.accent
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(108, Style.space(108))
          height: Math.max(40, Style.space(40))
          radius: Math.min(12, root.cornerRadius)
          color: fpCancelTap.pressed ? Util.alpha(root.foreground, 0.22) : Util.alpha(root.foreground, 0.12)
          Text {
            anchors.centerIn: parent
            text: I18n.t("common.cancel", "Cancel")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          MouseArea {
            id: fpCancelTap
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.cancelRequest()
          }
        }
      }

      Column {
        id: cardCol
        visible: !root.fingerprintMode
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: Style.space(12)

      Row {
        id: cardRow
        width: parent.width
        height: root.fieldHeight
        spacing: Style.space(14)

        Text {
          text: "\uf023"
          color: root.errorFlash ? Commons.Color.polkit.textError : root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.iconLarge
          width: Style.space(26)
          height: root.fieldHeight
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }

        Item {
          width: parent.width - Style.space(40) - (inputSwitch.visible ? inputSwitch.width + parent.spacing : 0)
          height: root.fieldHeight

          TextInput {
            id: passwordInput
            anchors.fill: parent
            verticalAlignment: TextInput.AlignVCenter
            activeFocusOnPress: true
            clip: true
            // Digits: the on-screen keyboard's number layout for a PIN.
            inputMethodHints: root.digitsInput ? Qt.ImhDigitsOnly : Qt.ImhNone
            selectionColor: Util.alpha(root.accent, 0.45)
            selectedTextColor: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
            echoMode: root.responseVisible ? TextInput.Normal : TextInput.Password
            passwordCharacter: "\u2022"
            color: root.errorFlash ? Commons.Color.polkit.textError : root.foreground
            cursorVisible: activeFocus && !root.submitted && !root.errorFlash
            readOnly: root.submitted || root.errorFlash
            enabled: root.dialogVisible
            onAccepted: root.submitResponse()
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.cancelRequest()
                event.accepted = true
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.errorFlash ? I18n.t("polkit.wrong") : (root.submitted ? I18n.t("polkit.checking") : (root.digitsInput ? "Enter PIN" : I18n.t("polkit.enterPassword")))
            color: root.errorFlash ? Commons.Color.polkit.textError : root.foreground
            opacity: root.errorFlash ? 1 : 0.36
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
            elide: Text.ElideRight
            visible: passwordInput.text.length === 0
          }

          Rectangle {
            width: Math.max(1, Style.space(2))
            height: Style.space(24)
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: root.errorFlash ? Commons.Color.polkit.textError : root.foreground
            visible: passwordInput.visible && passwordInput.activeFocus && passwordInput.text.length === 0 && !root.submitted && !root.errorFlash
          }

          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            enabled: passwordInput.visible
            // refocus, not just focus: a tap brings a hidden on-screen
            // keyboard back
            onClicked: root.refocus()
          }
        }

        // 123 / ABC: which on-screen keyboard layout the field asks for
        Item {
          id: inputSwitch
          visible: root.touchKeypad
          width: Style.space(44)
          height: root.fieldHeight

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.digitsInput ? "ABC" : "123"
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            onClicked: {
              root.switchedInput = !root.switchedInput
              // a new focus-in sends the new content type to the keyboard
              Qt.callLater(root.refocus)
            }
          }
        }
      }

      // Touch-first Cancel & Authenticate buttons so a keyboard-less tablet
      // is never trapped in a modal Polkit dialog.
      Row {
        width: parent.width
        height: Math.max(48, Style.space(48))
        spacing: Style.space(10)

        Rectangle {
          width: (parent.width - parent.spacing) / 2
          height: parent.height
          radius: Math.min(12, root.cornerRadius)
          color: cancelTap.pressed ? Util.alpha(root.foreground, 0.22) : Util.alpha(root.foreground, 0.10)
          Text {
            anchors.centerIn: parent
            text: I18n.t("common.cancel", "Cancel")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          MouseArea {
            id: cancelTap
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.cancelRequest()
          }
        }

        Rectangle {
          readonly property bool canSubmit: root.responseRequired && !root.submitted && !root.errorFlash && passwordInput.text.length > 0
          width: (parent.width - parent.spacing) / 2
          height: parent.height
          radius: Math.min(12, root.cornerRadius)
          color: okTap.pressed ? Qt.darker(root.accent, 1.15) : root.accent
          opacity: canSubmit ? 1.0 : 0.45
          Text {
            anchors.centerIn: parent
            text: root.submitted ? I18n.t("polkit.checking", "Checking…") : I18n.t("polkit.unlock", "Unlock")
            color: "#09162b"
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          MouseArea {
            id: okTap
            anchors.fill: parent
            enabled: parent.canSubmit
            cursorShape: Qt.PointingHandCursor
            onClicked: root.submitResponse()
          }
        }
      }
      }
    }

    Rectangle {
      width: Math.min(justificationText.implicitWidth + Style.space(24), panel.width - Style.gapsOut * 2)
      height: Style.space(28)
      anchors.horizontalCenter: card.horizontalCenter
      anchors.bottom: card.top
      anchors.bottomMargin: Style.space(10)
      radius: root.cornerRadius
      color: root.background

      Text {
        id: justificationText
        textFormat: Text.PlainText
        anchors.fill: parent
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(12)
        text: root.authorizationLabel(root.currentMessage)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideMiddle
      }
    }
  }
}
