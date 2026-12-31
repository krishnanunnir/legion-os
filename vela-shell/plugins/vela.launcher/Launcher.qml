// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import qs.services as OmarchyServices
import "LauncherModel.js" as LauncherModel
import "Readable.js" as Readable
import "DrawerLink.js" as DrawerLink

// The phone's home surface, after Omalauncher: one bar at the bottom of the
// screen that is app search, app grid and coding-agent prompt at once.
//
// Collapsed, it is a dock holding a single search pill. Tapping it raises the
// app drawer with the input focused. Typing filters the grid; text that reads
// like a sentence (or matches no app) offers "Ask <agent>" (the user's
// Omarchy default agent) instead, and Enter
// takes whichever is on top: the first app, or a terminal running the agent
// with the text as its first prompt.
//
// Apps come from Omarchy's application library (services/AppLibrary.qml: the
// same entries, hidden-entry filters, icons and launch path as the Omarchy
// menu). The host shares its instance with `menu` plugins; see the Loader
// below for why this one is a `panel` that runs its own for now.
Item {
  id: root

  // Injected by the host.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  readonly property bool softwareRender: Quickshell.env("QT_QUICK_BACKEND") === "software"
  property var shell: null
  property var manifest: null

  readonly property string pluginId: (manifest && manifest.id) || "vela.launcher"
  readonly property var appLibrary: shell && shell.appLibrary ? shell.appLibrary : localLibrary.item

  // The host hands its application library only to `menu` plugins, and in
  // this Omarchy build a third-party menu loses its whole shell facade on the
  // next config change (phone/plugins/README.md has the details). So the
  // launcher declares `panel` and runs Omarchy's own AppLibrary type here: the
  // same entries, hidden-entry filters, icon index and launch path, in a
  // second instance. If the host ever provides one, that wins.
  Loader {
    id: localLibrary
    active: !!root.shell && !root.shell.appLibrary
    sourceComponent: Component { OmarchyServices.AppLibrary { } }
  }

  // `opened` is the drawer; the dock is always on screen.
  property bool opened: false
  property string query: ""
  property var apps: []
  property int appsRevision: 0

  // ---------------------------------------------------------------- settings

  property var shellConfig: ({})
  readonly property var settings: LauncherModel.mergedSettings(
    manifest && manifest.settings ? manifest.settings.defaults : ({}), shellConfig, pluginId)

  // The coding agent is the user's choice, made the Omarchy way:
  // omarchy-default-agent stores it in ~/.config/omarchy/defaults/agent and
  // leaves it unset until the user picks one. Read it live so a choice made
  // in Omarchy's menu shows up here at once.
  property string agentId: ""
  readonly property string agentName: LauncherModel.agentName(agentId)
  readonly property bool hasAgent: agentId.length > 0
  readonly property string agentIcon: hasAgent
    ? Util.fileUrl(omarchyPath + "/shell/plugins/agents/assets/" + agentId + ".svg") : ""

  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/defaults/agent"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.agentId = LauncherModel.agentId(text())
    onLoadFailed: root.agentId = ""
  }

  readonly property int columns: Math.max(3, Math.min(6, Number(settings.columns) || 4))
  // The drawer's columns for a grid this wide: `columns` across the
  // screen's shorter side, more of the same width on its side (TOUCH-PLAN
  // 2.4), so the icons keep their size.
  // The screen (the offscreen renders put a stand-in here).
  property var screenInfo: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
  function drawerColumns(gridWidth) {
    var shortSide = screenInfo && screenInfo.width > 0 && screenInfo.height > 0 ? Math.min(screenInfo.width, screenInfo.height) : 0
    return LauncherModel.drawerColumns(columns, gridWidth, shortSide, Style.spacing.lg)
  }
  readonly property int sentenceWords: Math.max(2, Number(settings.sentenceWords) || 3)

  // Plugin entries in shell.json carry their settings inline, but the host
  // only hands those to bar widgets, so read our own entry from the file.
  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.shellConfig = JSON.parse(text() || "{}") } catch (e) { root.shellConfig = ({}) }
    }
  }

  // ---------------------------------------------------------------- results

  readonly property bool promptMode: LauncherModel.looksLikePrompt(query, apps.length, sentenceWords)
  readonly property bool hasQuery: query.trim().length > 0

  function refreshApps() {
    // sortedEntries() yields ranked rows of { entry, score, ... }; the grid
    // wants the DesktopEntry objects themselves.
    var rows = appLibrary ? appLibrary.sortedEntries(query) : []
    var entries = []
    for (var i = 0; i < rows.length; i++)
      if (rows[i] && rows[i].entry) entries.push(rows[i].entry)
    // The same list again (each open asks; the icon refresh after a slide
    // asks again) keeps the model: a new array resets the grid and rebuilds
    // every cell, a visible flash under a sliding drawer.
    var same = entries.length === apps.length
    for (var j = 0; same && j < entries.length; j++) same = entries[j] === apps[j]
    if (!same) apps = entries
  }

  onQueryChanged: refreshApps()
  onAppLibraryChanged: refreshApps()

  Connections {
    target: root.appLibrary
    ignoreUnknownSignals: true
    // One rescan of the desktop entries can say "changed" ten times in a
    // row: Quickshell gives an app that has a copy in
    // ~/.local/share/applications a new object at every rescan and swaps
    // them one by one, and a rescan comes with every bash that starts (mise
    // touches ~/.local/share, which it watches). Each one rebuilt the grid:
    // ten rebuilds, ~120 ms on the main thread, each time a terminal opened
    // (Pixel 7). Signals that arrive in one turn of the event loop are taken
    // together: Qt.callLater runs a function queued several times in one
    // turn only once. A rescan can span more than one turn: on a Pixel 7 Pro
    // a bash start went from six rebuilds to three.
    function onAppsChanged() { Qt.callLater(root.refreshApps) }
  }

  // ---------------------------------------------------------------- actions

  // Not AppLibrary.launch: omamobile-launch starts the app the same way
  // (uwsm-app -- gtk-launch) on a new empty workspace, or focuses it on its
  // own if it is already open. Omarchy's "Launching…" feedback stays.
  function launchApp(entry) {
    if (!entry || !entry.id) return
    if (appLibrary && typeof appLibrary.beginLaunchFeedback === "function" && !LauncherModel.opensShellSurface(entry))
      appLibrary.beginLaunchFeedback(appLibrary.entryName(entry))
    Quickshell.execDetached(LauncherModel.appArgv(entry.id))
    dismiss()
  }

  // Long-press in the drawer: put the app on the home screen
  // (omamobile.home), on the page it shows, and go there, as on Android.
  // Through IPC, like the switcher: a plugin only summons its own panels.
  function addToHome(entry) {
    if (!entry) return
    Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call",
                             "vela.home", "addApp", String(entry.id)])
    dismiss()
  }

  function askAgent(prompt) {
    var text = String(prompt || "").trim()
    if (!text) return "empty"
    if (!hasAgent) {
      Util.execArgv(LauncherModel.PICK_AGENT_ARGV)
      dismiss()
      return "pick-agent"
    }
    Util.execArgv(LauncherModel.promptArgv(text))
    dismiss()
    return "ok"
  }

  // Enter: the agent when the text reads as a prompt, else the top app.
  function activate() {
    if (!hasQuery) return
    if (promptMode || apps.length === 0) askAgent(query)
    else launchApp(apps[0])
  }

  // ---------------------------------------------------------------- lifecycle

  // `shell summon omamobile.launcher '{"query":"..."}'` opens the
  // drawer, optionally pre-filled.
  //
  // '{"gesture":true}' is the home screen's swipe letting go past the point
  // that opens (gestureEnd below): the drawer carries on from under the
  // finger at the finger's speed, the dock stays until it is fully open,
  // and the search field waits for a tap, so no keyboard comes up, as on
  // Android. Every open does that since 0.2.62 (a tap on the dock too):
  // a field focused before the drawer's surface had the keyboard focus woke
  // up at the first touch on the drawer, so a pull down to close it raised
  // the keyboard over the closing drawer (2026-10-31, the Pixel 7 Pro). The
  // field takes the focus when it is tapped; typing on a real keyboard
  // still searches (the sheet passes keys on).
  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    var gesture = payload.gesture === true
    query = typeof payload.query === "string" ? payload.query : ""
    refreshApps()
    opened = true
    focusInputOnShow = payload.focus === true
    focusDrawer()
    settleTo(true, gesture ? gestureSpeed : 0)
    gestureSpeed = 0
  }

  // Host-initiated close (`shell hide`): the drawer slides away from where
  // it is, at the speed of the finger that let it go (dismiss(speed)).
  // A closing drawer never holds a focused text field: the field gives the
  // focus back first, so nothing asks for the keyboard as the drawer goes.
  function close() {
    if (input.activeFocus) sheet.forceActiveFocus()
    opened = false
    query = ""
    homeSwipe = false
    pulling = false
    settleTo(false, gestureSpeed)
    gestureSpeed = 0
  }

  function dismiss(speed) {
    gestureSpeed = Number(speed) || 0
    if (shell && typeof shell.hide === "function") shell.hide(pluginId)
    else close()
  }

  function expand() {
    if (shell && typeof shell.summon === "function") shell.summon(pluginId, "{}")
    else open("{}")
  }

  // `shell call omamobile.launcher <method> <arg>` entry points.
  function search(text) {
    if (!opened) expand()
    query = String(text || "")
    return JSON.stringify({ mode: promptMode ? "agent" : "apps", apps: apps.slice(0, 8).map(function(e) { return e.id }) })
  }

  function ask(prompt) { return askAgent(prompt) }

  function state() {
    return JSON.stringify({
      opened: opened,
      query: query,
      mode: hasQuery ? (promptMode ? "agent" : "apps") : "idle",
      apps: apps.length,
      library: shell && shell.appLibrary ? "host" : (appLibrary ? "local" : "none"),
      agent: agentId,
      command: hasAgent ? LauncherModel.promptArgv("<prompt>") : LauncherModel.PICK_AGENT_ARGV
    })
  }

  // Anything that opens a window (an app, the screensaver) closes the drawer,
  // as on Android: left open, it stays on top and keeps the keyboard focus.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (root.opened && event && event.name === "openwindow") root.dismiss()
    }
  }

  // ---------------------------------------------------------------- geometry

  readonly property color foreground: Commons.Color.menu.text
  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
  property var velaCfg: ({})
  readonly property bool cfgDockEnabled: !velaCfg.home || velaCfg.home.dockEnabled !== false
  readonly property bool cfgDockSearchPill: !velaCfg.home || velaCfg.home.dockSearchPill !== false
  readonly property bool cfgDrawerLabels: !velaCfg.drawer || velaCfg.drawer.showLabels !== false

  FileView {
    id: velaCfgFile
    path: Quickshell.env("HOME") + "/.config/vela/vela.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.velaCfg = JSON.parse(text() || "{}") || ({}) } catch (e) {}
    }
  }
  readonly property int touch: Math.max(44, Style.space(44))
  readonly property int inputHeight: Math.max(48, Style.space(48))
  // On a phone with rounded glass the pill ends higher, so its lower
  // corners are not cut off (LauncherModel.cornerClearance); elsewhere the
  // usual margin.
  readonly property real screenCorner: LauncherModel.cornerRadius(
    Quickshell.env("OMAMOBILE_SCREEN_CORNER_RADIUS"), Quickshell.env("OMAMOBILE_SCREEN_PANEL_WIDTH"),
    Quickshell.screens.length > 0 ? Math.min(Quickshell.screens[0].width, Quickshell.screens[0].height) : 0)
  readonly property int dockBottomMargin: LauncherModel.cornerClearance(screenCorner, Style.spacing.xxl, Style.spacing.xxl, Style.space(6))
  readonly property bool landscape: Quickshell.screens.length > 0 && Quickshell.screens[0].width > Quickshell.screens[0].height
  readonly property int dockHeight: !cfgDockEnabled ? 0 : (landscape || !cfgDockSearchPill ? 92 : 140)
  // The dock shows on every empty workspace, under the drawer too: it
  // reserves no space (ExclusionMode.Ignore), so neither its coming and
  // going nor the drawer's opening resizes any window. The home screen keeps
  // the dock's height free itself (omamobile.home, dockInset). When the dock
  // reserved its height and went away under an open drawer, the drawer's
  // window grew by it as the slide ended, and the compositor showed the old
  // buffer centred in the new size for a frame: the grid jumped half a dock.
  readonly property bool dockShown: cfgDockEnabled && !appOnScreen
  // No dock under an app: while the focused workspace has a window, the
  // dock (and its exclusive zone) goes away and only the home pill's thin
  // strip stays at the bottom, as on a phone. Home (an empty workspace)
  // brings the dock back. Supports both Hyprland (tablet) and Niri (emu).
  readonly property bool hyprAppOnScreen: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.toplevels.values.length > 0
  property bool niriAppOnScreen: false
  readonly property bool usingNiri: !Hyprland.focusedWorkspace && !!Quickshell.env("NIRI_SOCKET")
  readonly property bool appOnScreen: hyprAppOnScreen || (usingNiri && niriAppOnScreen)

  Process {
    id: niriWindowProbe
    command: ["sh", "-c", "timeout 2 niri msg -j windows 2>/dev/null || echo '[]'"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var arr = JSON.parse(String(text || "[]"))
          root.niriAppOnScreen = Array.isArray(arr) && arr.length > 0
        } catch (e) { root.niriAppOnScreen = false }
      }
    }
  }
  Timer {
    interval: 1500
    repeat: true
    running: root.usingNiri
    onTriggered: if (!niriWindowProbe.running) niriWindowProbe.running = true
  }

  // ---------------------------------------------------------------- drawer position

  // Where the drawer is: 0 closed (its sheet just below its window) to 1
  // open, as a share of the sheet's height, so the sheet's top stays under
  // a finger whatever size the window has. A finger moves it directly (no
  // animation in between, so it never lags); letting go settles it with a
  // short ease that starts at the finger's speed (settleTo,
  // LauncherModel.settleMs: 120-260 ms, Easing.OutCubic, no overshoot).
  property real progress: 0
  // A finger moves the drawer: the home screen's swipe up (gestureBegin to
  // gestureEnd, reached through DrawerLink.js), or a pull down in the
  // drawer (the handle, the header, empty space, or the grid at its top).
  property bool homeSwipe: false
  property bool pulling: false
  readonly property bool fingerOnDrawer: homeSwipe || pulling
  // This touch moved the drawer, so it is not also a tap on an app.
  property bool pullMoved: false
  // The first pixels a tap's jitter may move before a pull starts.
  readonly property int pullSlop: 8
  // The pulling finger's recent positions, for its speed at release.
  property var pullSamples: []
  // The time (ms) finger speeds are measured by; the tests set their own.
  property var clock: function() { return Date.now() }
  // The speed (px/s, down positive) a finger let the drawer go at, for the
  // settle that follows through the host's summon or hide.
  property real gestureSpeed: 0
  // The drawer window's render loop is kept ticking from the moment a
  // finger lands on the home screen (gesturePrepare) until the drawer
  // settles: waking from idle mid-swipe, its first frame waited on the
  // compositor (about 100 ms: the sheet stuck, then jumped).
  property bool warm: false
  Timer { id: warmTimer; interval: 600; onTriggered: root.warm = false }
  function gesturePrepare() {
    if (opened) return false
    warm = true
    warmTimer.restart()
    return true
  }
  // OMAMOBILE_DRAWER_FPS=1 logs how many frames the drawer window ticked per
  // gesture ("omamobile-launcher: drawer N frames in M ms").
  readonly property bool fpsLog: Quickshell.env("OMAMOBILE_DRAWER_FPS") === "1"
  // What takes the keyboard focus when the drawer shows: the sheet (the
  // field waits for a tap), or the field for an open that asks for it
  // ('{"focus":true}').
  property bool focusInputOnShow: true
  // The sheet's travel: the drawer window's height once it has one, the
  // screen's before the compositor's first configure.
  readonly property real travel: Math.max(1, drawer.height > 0 ? drawer.height
    : screenInfo && screenInfo.height > 0 ? screenInfo.height : 1000)

  NumberAnimation {
    id: settle
    target: root
    property: "progress"
    easing.type: Easing.OutQuart
    property bool toOpen: false
    onFinished: root.settled(settle.toOpen)
  }

  // Ease to open or closed from wherever the drawer is; speed is the
  // finger's (px/s), if one let it go.
  function settleTo(open, speed) {
    settle.stop()
    var to = open ? 1 : 0
    var ms = Math.min(180, Style.duration(LauncherModel.settleMs((to - progress) * travel, travel, speed)))
    settle.toOpen = open
    if (ms <= 0) {
      progress = to
      settled(open)
      return
    }
    settle.from = progress
    settle.to = to
    settle.duration = ms
    settle.start()
  }

  function settled(open) {
    // New icons (an app installed since): after the slide, so the grid
    // doesn't rebuild under it.
    if (open && appLibrary) appLibrary.refreshIcons()
  }

  function focusDrawer() {
    if (focusInputOnShow) input.forceActiveFocus()
    else sheet.forceActiveFocus()
  }

  // The home screen's swipe up (omamobile.home, through DrawerLink.js):
  // begin once its finger turns out to be going up, move with how far it
  // has gone up (px), end with its speed (px/s, negative up). The drawer
  // decides there whether it opens (LauncherModel.drawerEndsOpen: a fling,
  // or a quarter of the way) and then opens through the host, as a tap does.
  function gestureBegin() {
    if (opened) return false
    settle.stop()
    pulling = false
    homeSwipe = true
    return true
  }

  function gestureMove(px) {
    if (!homeSwipe) return
    progress = Math.max(0, Math.min(1, (Number(px) || 0) / travel))
  }

  function gestureEnd(speed) {
    if (!homeSwipe) return false
    homeSwipe = false
    var v = Number(speed) || 0
    if (!LauncherModel.drawerEndsOpen(progress, v, false)) {
      settleTo(false, v)
      return false
    }
    gestureSpeed = v
    if (shell && typeof shell.summon === "function") shell.summon(pluginId, JSON.stringify({ gesture: true }))
    else open(JSON.stringify({ gesture: true }))
    return true
  }

  Component.onCompleted: DrawerLink.publish(root)
  Component.onDestruction: DrawerLink.withdraw(root)

  // ---------------------------------------------------------------- dock

  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      screen: modelData

      // On every empty workspace, under the drawer too (dockShown). It
      // reserves nothing: the drawer slides up over it from the screen's
      // bottom, the drawer's own search row taking the pill's place, and no
      // window changes size when the drawer opens or closes. The on-screen
      // keyboard covers it.
      visible: root.dockShown && !root.opened
      anchors { bottom: true; left: true; right: true }
      implicitHeight: root.dockHeight
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.namespace: "omamobile-dock"
      // Top layer so dock renders cleanly over Home (which is Bottom layer),
      // while `visible: root.dockShown && !root.opened` hides it whenever an app is open.
      WlrLayershell.layer: WlrLayer.Top

      // Swipe up on the dock to open the app drawer (or hold via bottom strip for recents).
      Item {
        anchors.fill: parent

        Item {
          anchors.fill: parent
          z: 20
          DragHandler {
          target: null
          xAxis.enabled: false
          dragThreshold: 12
          grabPermissions: PointerHandler.CanTakeOverFromAnything
          acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus | PointerDevice.Mouse | PointerDevice.TouchPad
          property bool up: false
          property var samples: []
          onActiveChanged: {
            if (active) {
              up = centroid.scenePosition.y < centroid.scenePressPosition.y
              samples = LauncherModel.addSample([], root.clock(), centroid.scenePosition.y)
              if (up) root.gestureBegin()
              return
            }
            if (!up) return
            up = false
            var speed = LauncherModel.speedOf(samples, root.clock())
            root.gestureEnd(speed)
          }
          onCentroidChanged: {
            if (!active || !up) return
            var travel = Math.max(0, centroid.scenePressPosition.y - centroid.scenePosition.y)
            samples = LauncherModel.addSample(samples, root.clock(), centroid.scenePosition.y)
            root.gestureMove(travel)
          }
          }
        }

        Column {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.bottomMargin: root.landscape ? 4 : 8
          spacing: root.landscape ? 6 : 12

          // Full-width Search pill (hidden in compact landscape dock or when toggled off in Vela)
          SearchPill {
            visible: !root.landscape && root.cfgDockSearchPill
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            height: 44
            placeholder: "Search apps"
            onTapped: root.expand()
            onHeld: root.voiceHold()
          }

          // Clean 5-icon pure-circular dock (includes Vela app for 1-tap shell customization!)
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Math.max(18, Math.min(36, Math.round((parent.width - 5 * 52 - 32) / 4)))

            Repeater {
              model: [
                { icon: "file://" + Quickshell.env("HOME") + "/.local/share/icons/vela/png/browser.png", app: "chromium", fallback: "omarchy-browser" },
                { icon: "file://" + Quickshell.env("HOME") + "/.local/share/icons/vela/png/files.png", app: "org.gnome.Nautilus", fallback: "" },
                { icon: "file://" + Quickshell.env("HOME") + "/.local/share/icons/vela/png/terminal.png", app: "foot", fallback: "" },
                { icon: "file://" + Quickshell.env("HOME") + "/.local/share/icons/vela/png/vela.png", app: "dev.vela.Shell", fallback: "omamobile-agent" },
                { icon: "file://" + Quickshell.env("HOME") + "/.local/share/icons/vela/png/settings.png", app: "org.omamobile.Settings", fallback: "" }
              ]
              delegate: Item {
                required property var modelData
                width: 52
                height: 52

                Image {
                  anchors.fill: parent
                  source: modelData.icon
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  mipmap: true
                  asynchronous: true
                  scale: dockTap.pressed ? 0.90 : 1.0
                  Behavior on scale { NumberAnimation { duration: Style.duration(90) } }
                  sourceSize.width: Math.ceil(width * Screen.devicePixelRatio)
                  sourceSize.height: Math.ceil(height * Screen.devicePixelRatio)
                }

                MouseArea {
                  id: dockTap
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    var found = root.apps.find(function(a) { return a.id === modelData.app })
                    if (!found && modelData.fallback) found = root.apps.find(function(a) { return a.id === modelData.fallback })
                    if (found) root.launchApp(found)
                    else root.expand()
                  }
                }
              }
            }
          }

          // Subtle Android gesture bar (adapts to light/dark Looks)
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 120
            height: 4
            radius: 2
            color: (Commons.Color.popups.background.r * 0.299 + Commons.Color.popups.background.g * 0.587 + Commons.Color.popups.background.b * 0.114) > 0.65
              ? Qt.rgba(0.16, 0.16, 0.15, 0.36)
              : Qt.rgba(1, 1, 1, 0.72)
          }
        }
      }
    }
  }

  // ---------------------------------------------------------------- home indicator

  // Over an app, where the dock is hidden: a thin bar-coloured strip with a
  // pill, as on iOS. Swipe up on it to go home (the empty workspace, where
  // the dock is back); swipe up and hold (or a long swipe) for recent apps,
  // as on Android.
  //
  // It reserves its height (an exclusive zone), as Android's gesture-nav
  // inset does, so windows end above it: with no zone, the pill covered the
  // controls apps keep at the very bottom (the Phone app's Favorites,
  // Recents, Contacts and Keypad tabs). The zone goes with the window: the
  // strip isn't mapped on the home screen (the dock reserves its own height
  // there) or with the drawer open, unless the keyboard is up and covers the
  // dock; nor under the lock screen's keyboard, or for
  // a fullscreen window (video, the screensaver), which keeps the whole
  // screen. Under the lock it isn't drawn (no above_lock rule in
  // hypr/phone.lua), and the session lock's surface covers the whole screen
  // whatever is reserved.
  //
  // While the keyboard is up, the same window is the keyboard's strip, as
  // Android's gesture bar does: it stays mapped with the same height, and
  // only its content changes (the hide key appears). One window, so the
  // space reserved at the bottom never changes while an app is shown and
  // the app only resizes by squeekboard's own height. With two windows (one
  // over the app, one under the keyboard) both were mapped for a moment at
  // each swap, an app resized to that 88 px and missed the final configure,
  // and the home screen showed through a 44 px gap above the strip.
  //
  // The strip is on the Bottom layer. Hyprland arranges the layers that
  // reserve space from the Bottom layer up, so it takes the screen's bottom
  // edge first and squeekboard (the Top layer, which reserves its own
  // height) sits right above it, the way it sits above the dock on the home
  // screen. The strip covers no key, a swipe that starts in it stays its own
  // as the finger crosses the keyboard, and the shell's sheets on the Top
  // and Overlay layers draw over it and keep their touches. The back
  // gesture's edge strips (omamobile.back) end above it.
  //
  // The keyboard's own controls live here too, so nothing floats over the
  // app, as on Android: the strip is just the pill. A double tap shows or
  // hides the keyboard (the keyboard's own action row has Hide and Mic), and
  // a hold opens the voice bar.
  // Both go through omamobile.keyboard's IPC (keyboardCall). The floating
  // hide button that plugin drew above the keyboard covered a terminal's
  // input line, and Send and Next before that.
  property bool oskOpen: false

  Process {
    id: oskWatch
    command: ["omamobile-osk-watch"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        var words = String(line).trim().split(" ")
        if (words[0] === "visible") root.oskOpen = words[1] === "true"
      }
    }
    onExited: {
      root.oskOpen = false
      oskRestart.restart()
    }
  }

  Timer {
    id: oskRestart
    interval: 3000
    onTriggered: oskWatch.running = true
  }

  // A real fullscreen window (mode bit 2; a maximized one reports 1) on the
  // focused workspace, from the windows' last IPC data. Hyprland's events
  // arrive before its IPC answer does, so the re-read is debounced and the
  // value settles a moment later, as Omarchy's notifications do it.
  property int hyprRevision: 0
  readonly property bool fullscreenOnScreen: {
    var revision = hyprRevision
    var workspace = Hyprland.focusedWorkspace
    if (!workspace) return false
    var windows = workspace.toplevels ? workspace.toplevels.values : []
    for (var i = 0; i < windows.length; i++) {
      var ipc = windows[i].lastIpcObject || {}
      if ((Number(ipc.fullscreen) & 2) !== 0) return true
    }
    return false
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      switch (event.name) {
      case "fullscreen": case "openwindow": case "closewindow": case "movewindowv2":
      case "activewindowv2": case "workspacev2": case "focusedmonv2": case "changefloatingmode":
        hyprRefresh.restart()
      }
    }
  }

  Timer {
    id: hyprRefresh
    interval: 100
    onTriggered: { Hyprland.refreshToplevels(); hyprSettle.restart() }
  }

  Timer {
    id: hyprSettle
    interval: 250
    onTriggered: root.hyprRevision++
  }

  function goHome() {
    // As the switcher's Home: an empty workspace, then the home page.
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = \"empty\" })"])
    Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call", "vela.home", "goHome", ""])
  }

  // The on-screen keyboard's calls are omamobile.keyboard's (squeekboard's
  // sm.puri.OSK0 SetVisible): through IPC, as goHome reaches the home
  // screen, since a plugin only calls into its own panels. method:
  // hideKeyboard, showKeyboard or toggleKeyboard.
  function keyboardCall(method) {
    console.log("omamobile-home-indicator: keyboard", method)
    Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call", "omamobile.keyboard", method, ""])
  }

  // Voice input (omamobile.voice): a hold on the pill opens the voice bar.
  // A call must reach
  // it without a process in between, so it is called directly through its
  // VoiceLink.js (the script beside VoiceLinkClient.qml, as the home screen
  // reaches the drawer through DrawerLink.js), and through its IPC when
  // that isn't loaded. method: start (and toggle, press, release for
  // anything that needs them).
  Loader {
    id: voiceLink
    source: Qt.resolvedUrl("../omamobile.voice/VoiceLinkClient.qml")
  }
  readonly property var voice: voiceLink.item ? voiceLink.item.voice : null

  // A hold on the pill (over an app) or the search pill (the home screen):
  // the voice bar, listening, with a haptic tick as the hold takes, as
  // Android's assistant gesture does (feedbackd's button-pressed, so the
  // feedback profile decides).
  function voiceHold() {
    Quickshell.execDetached(["sh", "-c", "command -v fbcli >/dev/null 2>&1 && exec fbcli -E button-pressed"])
    return voiceCall("start")
  }

  function voiceCall(method) {
    console.log("omamobile-home-indicator: voice", method)
    if (root.voice && typeof root.voice[method] === "function") return root.voice[method]()
    Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call", "omamobile.voice", method, ""])
    return "ipc"
  }

  // Once per user, the first time the pill-only bar shows over an app:
  // what the pill does, as a toast (Omarchy's notifications). The marker is
  // Omarchy's own done store (~/.local/state/omarchy/done/, as
  // omamobile-setup-user's steps), and `ensure` claims it atomically, so the
  // toast shows once even with two screens or two shells. A new marker for
  // 0.2.61: the earlier tips named the buttons and gestures this replaced.
  readonly property string pillHintText: "Hold the pill to talk · double-tap for the keyboard"
  function pillHint() {
    Quickshell.execDetached(["sh", "-c", "omarchy-done ensure omamobile-pill-hint && exec omarchy-notification-send -g \"$2\" \"$1\"",
                             "sh", root.pillHintText, String.fromCodePoint(0xF036C)])
  }

  // A moment after the strip shows, so a strip that only flashes up (or
  // the lock's keyboard, before isLocked answers) gets no toast.
  onStripShownChanged: stripShown ? hintDelay.restart() : hintDelay.stop()
  Timer {
    id: hintDelay
    interval: 1500
    property bool asked: false
    onTriggered: {
      if (asked || !root.stripShown) return
      asked = true
      root.pillHint()
    }
  }

  function showRecents() {
    // Through the CLI, like the dock's swipe: a plugin may only summon
    // panels it owns, and the switcher is its own plugin.
    Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.switcher", "{}"])
  }

  // The strip: a full touch target tall (TOUCH-PLAN 2.5), and no taller,
  // for the swipe, the double tap and the hold. That is all an app
  // gives up, over it and under the keyboard alike.
  readonly property int stripHeight: touch

  // Not under the lock screen's keyboard: the strip isn't drawn over the
  // lock, but its reserved height would still lift the keyboard and leave a
  // gap. Asked each time the keyboard comes up or goes (it folds and
  // unfolds as the lock takes and gives back the focus), and again a moment
  // after it goes, since at an unlock it folds before the lock has gone: a
  // stale "locked" would unmap the strip when the keyboard next comes up
  // over an app. The lock service isn't one a third-party plugin can bind
  // to.
  property bool sessionLocked: false
  onOskOpenChanged: {
    if (!lockCheck.running) lockCheck.running = true
    if (!oskOpen) lockRecheck.restart()
  }
  Timer {
    id: lockRecheck
    interval: 1500
    onTriggered: if (!lockCheck.running) lockCheck.running = true
  }

  // The strip is on screen (each screen's window shows with it), and it is
  // the keyboard's strip: the keyboard is up above it.
  // While the keyboard is up the strip shows on the home screen too, and
  // over the open drawer (its search field): the keyboard covers the dock
  // there, and with it the swipe up to the drawer.
  readonly property bool stripShown: (appOnScreen || oskOpen) && (!opened || oskOpen) && !fullscreenOnScreen && !(oskOpen && sessionLocked)
  readonly property bool keyboardStripShown: stripShown && oskOpen

  Process {
    id: lockCheck
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: SplitParser {
      onRead: function(line) { root.sessionLocked = String(line).trim() === "true" }
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: homeStrip
      required property var modelData
      screen: modelData

      // Never hidden for the keyboard: see the comment above.
      visible: root.stripShown
      anchors { bottom: true; left: true; right: true }
      implicitHeight: root.stripHeight
      // Auto: it reserves its height, so windows (and the keyboard, while it
      // is up) end above it.
      exclusionMode: ExclusionMode.Auto
      color: Commons.Color.bar.background
      WlrLayershell.namespace: "omamobile-home-strip"
      // Bottom, under the keyboard's Top: see the comment above.
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      Item {
        anchors.fill: parent

        HomePill { anchors.centerIn: parent }

        // The whole strip: nothing of the app is under it, it is below
        // every key, and the side edges' back strips stop above it.
        HomeSwipe {
          anchors.fill: parent
          strip: root.oskOpen ? "keyboard" : "pill"
        }
      }
    }
  }

  // ---------------------------------------------------------------- drawer

  PanelWindow {
    id: drawer

    // Mapped for the life of the shell. Mapped on each open, a new layer
    // surface's first frames drew before the output's scale and the slide
    // applied (the grid at 3x, or faded at its final place, then a jump):
    // now opening, closing and dragging only move the sheet (no visible,
    // anchor or size changes anywhere). Closed, the sheet sits just below
    // the window and the scrim is at opacity 0, so nothing is drawn and,
    // with nothing changing, Qt renders no frames; the window takes no
    // touch (an empty input region) and no keyboard.
    //
    // Unmapped while it is closed and nothing moves it under software
    // rendering (QT_QUICK_BACKEND=software): a mapped full-screen transparent
    // Top layer is one more full-output layer the compositor blends on every
    // repaint, and with a software renderer (llvmpipe on a 1344x2992 panel,
    // about 330 ms a frame) that alone kept an idle home screen near 90 % CPU.
    // It maps again as soon as a finger lands on the home screen (warm,
    // gesturePrepare), before the swipe moves it, so the first frames still
    // come before the slide. On GPU backends it stays mapped for the life of
    // the shell.
    readonly property bool needed: root.opened || root.progress > 0 || root.fingerOnDrawer || root.warm || settle.running
    visible: !root.softwareRender || needed
    mask: Region { item: root.opened ? sheet : null }
    anchors { top: true; bottom: true; left: true; right: true }
    // Normal: fit between the bar and the on-screen keyboard, like Android's
    // adjustResize.
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-launcher"
    WlrLayershell.layer: WlrLayer.Top
    // OnDemand, not Exclusive: Hyprland sends no touch to other layers while
    // one holds exclusive focus, and that includes the on-screen keyboard.
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // The home screen dims under the rising drawer: Omarchy's own menu
    // scrim (the theme's), as strong as the drawer is open. It shows only
    // above the sheet while it slides; open, the sheet covers it.
    Rectangle {
      objectName: "drawerScrim"
      visible: false
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: 0
    }

    // Keeps this window's render loop ticking every vsync while a finger is
    // on the home screen or the drawer, or the drawer slides, so a new
    // position is drawn on the next frame, never after an idle wake-up.
    FrameAnimation {
      id: drawerTicker
      running: root.warm || root.fingerOnDrawer || settle.running
      property real since: 0
      onRunningChanged: {
        if (running) { since = root.clock(); return }
        if (root.fpsLog) console.log("omamobile-launcher: drawer", currentFrame, "frames in", Math.round(root.clock() - since), "ms")
      }
    }

    Rectangle {
      id: sheet
      objectName: "drawer"
      width: parent.width
      height: parent.height
      y: Math.round((1 - root.progress) * height)
      clip: true
      color: Commons.Color.menu.background

      // Dynamic active Look frosted backdrop (falls back cleanly to Look housing color)
      Image {
        id: drawerBackdrop
        anchors.fill: parent
        source: "file://" + Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/backgrounds/backdrop-frosted.jpg"
        visible: status === Image.Ready
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: Math.min(1280, Math.max(540, parent.width))
        sourceSize.height: Math.min(1280, Math.max(540, parent.height))
        smooth: true
        cache: false
        asynchronous: true
      }

      // Delicate white Android gesture bar at the bottom of the drawer
      Rectangle {
        z: 5
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        width: 120
        height: 4
        radius: 2
        color: Qt.rgba(1, 1, 1, 0.78)
      }

      // After a swipe the sheet has the keyboard focus, not the field (no
      // on-screen keyboard until the field is tapped); typing on a real
      // keyboard still searches, and Escape closes.
      Keys.onEscapePressed: root.dismiss(0)
      Keys.onPressed: function(event) {
        if (!event.text || event.text < " " || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) return
        input.forceActiveFocus()
        root.query = root.query + event.text
        event.accepted = true
      }

      // Pull down to close (TOUCH-PLAN 1.8), as on Android: a drag down that
      // starts anywhere above the search rows (the handle, the header, empty
      // space, or the grid while it is scrolled to its top) moves the drawer
      // with the finger; a grid scrolled down scrolls first, and the pull
      // takes over where it reaches its top. Letting go closes it on a
      // downward flick or past a tenth of the way
      // (LauncherModel.drawerEndsOpen); otherwise it springs back. A
      // PointHandler only watches (a passive grab), so the grid still
      // scrolls and the app cells still take taps; while the drawer follows
      // the finger the grid holds still.
      Item {
        // Over everything in the sheet, so the press reaches it before the
        // grid and its cells take it (a handler on the sheet itself never
        // saw a press on the grid).
        anchors.fill: parent
        z: 10

        PointHandler {
          id: pullPoint
          acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus | PointerDevice.Mouse | PointerDevice.TouchPad
          // This touch may become a pull, it started on the grid, and the dy
          // (scene px, down positive) the pull counts from.
          property bool candidate: false
          property bool onGrid: false
          property real base: 0
          onActiveChanged: {
            if (active) {
              var at = point.pressPosition
              var onAsk = askRow.visible && at.y >= askRow.y && at.y < askRow.y + askRow.height
              var searchBottom = inputRow.y + inputRow.height
              onGrid = at.y >= grid.y && at.y < grid.y + grid.height
              base = 0
              root.pullMoved = false
              candidate = root.opened && !root.homeSwipe && !onAsk && (at.y < inputRow.y || at.y >= searchBottom) && (!onGrid || !root.hasQuery)
              return
            }
            candidate = false
            if (!root.pulling) return
            root.pulling = false
            var speed = LauncherModel.speedOf(root.pullSamples, root.clock())
            if (LauncherModel.drawerEndsOpen(root.progress, speed, true)) root.settleTo(true, speed)
            else root.dismiss(speed)
          }
          onPointChanged: {
            if (!active || !candidate) return
            var dx = point.scenePosition.x - point.scenePressPosition.x
            var dy = point.scenePosition.y - point.scenePressPosition.y
            if (!root.pulling) {
              // Sideways first: never a pull.
              if (Math.abs(dx) > root.pullSlop && Math.abs(dx) > Math.abs(dy - base)) { candidate = false; return }
              // While the grid scrolls, the pull counts from where it is.
              if (onGrid && !grid.atYBeginning) { base = dy; return }
              if (dy - base <= root.pullSlop || Math.abs(dy - base) < Math.abs(dx)) return
              settle.stop()
              base = dy
              root.pullSamples = []
              root.pulling = true
              root.pullMoved = true
              // Nothing else changes here: no focus (the keyboard folding
              // would resize the window under the finger), no dock, no
              // layout; only the sheet's y follows.
            }
            root.progress = Math.max(0, Math.min(1, 1 - (dy - base) / root.travel))
            root.pullSamples = LauncherModel.addSample(root.pullSamples, root.clock(), point.scenePosition.y)
          }
        }
      }

      // ---------- Header: visible touch handle bar (44px touch target)
      Item {
        id: header
        objectName: "drawerHeader"
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Style.spacing.panelPadding
        anchors.rightMargin: Style.spacing.panelPadding
        height: Math.max(28, Style.space(28))
      }

      Item {
        id: handle
        objectName: "drawerHandle"
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.touch * 3
        height: Math.max(root.touch, header.height)

        Rectangle {
          anchors.centerIn: parent
          width: Style.space(44)
          height: 4
          radius: 2
          color: handleTap.pressed || root.pulling ? Commons.Color.accent : Util.alpha(root.foreground, 0.48)
        }

        TapHandler {
          id: handleTap
          onTapped: root.dismiss(0)
        }
      }

      // ---------- App grid
      GridView {
        id: grid
        objectName: "drawerGrid"
        anchors.top: askRow.visible ? askRow.bottom : inputRow.bottom
        anchors.topMargin: 14
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.bottomMargin: 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // Still while a finger pulls the drawer.
        interactive: !root.pulling
        // While searching, results stack up from the input so the best match
        // sits nearest the thumb; the full list reads top-down.
        verticalLayoutDirection: root.hasQuery ? GridView.BottomToTop : GridView.TopToBottom
        cellWidth: Math.floor(width / root.drawerColumns(width))
        cellHeight: 102
        model: root.apps
        opacity: root.promptMode ? 0.5 : 1

        delegate: AppCell {
          required property var modelData
          required property int index
          width: grid.cellWidth
          height: grid.cellHeight
          entry: modelData
          highlighted: index === 0 && root.hasQuery && !root.promptMode
          onTapped: root.launchApp(modelData)
          onHeld: root.addToHome(modelData)
        }
      }

      Text {
        anchors.centerIn: grid
        visible: root.hasQuery && root.apps.length === 0
        textFormat: Text.PlainText
        text: "No apps match"
        color: Qt.darker(root.foreground, 1.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      // ---------- Ask the agent
      BorderSurface {
        id: askRow
        objectName: "askRow"
        visible: root.hasQuery
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: inputRow.bottom
        anchors.leftMargin: Style.spacing.xxl
        anchors.rightMargin: Style.spacing.xxl
        anchors.bottomMargin: Style.spacing.lg
        height: Math.max(root.touch, Style.space(52))
        radius: Style.cornerRadius
        color: askTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
          : root.promptMode ? Commons.Color.menu.selectedBackground : "transparent"
        borderSpec: root.promptMode
          ? Border.flat(Commons.Color.accent, Math.max(1, Style.normalBorderWidth))
          : Border.controlSpec("normal", root.foreground, Commons.Color.accent)

        Item {
          id: askIcon
          anchors.left: parent.left
          anchors.leftMargin: Style.spacing.xl
          anchors.verticalCenter: parent.verticalCenter
          width: Style.font.display
          height: Style.font.display

          Image {
            id: askImage
            anchors.fill: parent
            source: root.agentIcon
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            sourceSize.width: Math.ceil(width * Screen.devicePixelRatio)
            sourceSize.height: Math.ceil(height * Screen.devicePixelRatio)
          }

          Text {
            anchors.centerIn: parent
            visible: askImage.status !== Image.Ready
            textFormat: Text.PlainText
            text: "󰚩"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.display
          }
        }

        Column {
          anchors.left: askIcon.right
          anchors.leftMargin: Style.spacing.xl
          anchors.right: askEnter.left
          anchors.rightMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xxs

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.hasAgent ? "Ask " + root.agentName : "Choose your agent"
            color: root.promptMode ? Commons.Color.menu.selectedText : root.foreground
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.query.trim()
            color: Qt.darker(root.foreground, 1.4)
            font.family: root.uiFont
            font.pixelSize: Readable.px(Style.font.caption)
            elide: Text.ElideRight
          }
        }

        Text {
          id: askEnter
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.xl
          anchors.verticalCenter: parent.verticalCenter
          visible: root.promptMode
          textFormat: Text.PlainText
          text: "󰌑"
          color: Commons.Color.menu.selectedText
          font.family: Style.font.family
          font.pixelSize: Style.font.iconLarge
        }

        MouseArea {
          id: askTouch
          anchors.fill: parent
          onClicked: root.askAgent(root.query)
        }
      }

      // ---------- The one input
      Item {
        id: inputRow
        objectName: "inputRow"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        height: 62

        TextField {
          id: input
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: 16
          anchors.rightMargin: 16
          anchors.verticalCenter: parent.verticalCenter
          height: 46
          verticalAlignment: TextInput.AlignVCenter
          font.pixelSize: Style.font.title
          leftPadding: Style.spacing.controlPaddingX + Style.font.iconLarge + Style.spacing.xl
          placeholderText: "Search apps"
          foreground: root.foreground
          text: root.query
          onTextEdited: root.query = text
          Keys.onReturnPressed: root.activate()
          Keys.onEnterPressed: root.activate()
          Keys.onEscapePressed: {
            if (root.query) root.query = ""
            else root.dismiss()
          }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.spacing.controlPaddingX + Border.left(input._borderSpec)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.promptMode ? "󰚩" : "󰍉"
            color: root.promptMode ? Commons.Color.accent : Qt.darker(root.foreground, 1.3)
            font.family: root.uiFont
            font.pixelSize: 16
          }
          Text {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: "󰇙"
            color: Qt.rgba(1, 1, 1, 0.58)
            font.family: Style.font.family
            font.pixelSize: 16
          }
        }
      }
    }
  }

  // ---------------------------------------------------------------- parts

  // The collapsed bar: looks like the input it turns into.
  component SearchPill: BorderSurface {
    id: pill

    property string placeholder: ""
    readonly property bool lightSurface: (Commons.Color.popups.background.r * 0.299 + Commons.Color.popups.background.g * 0.587 + Commons.Color.popups.background.b * 0.114) > 0.65
    signal tapped()
    signal held()

    radius: Math.round(height / 2)
    color: lightSurface
      ? (pillTouch.pressed ? Qt.rgba(0.91, 0.90, 0.88, 0.96) : Qt.rgba(0.953, 0.949, 0.933, 0.92))
      : (pillTouch.pressed ? Qt.rgba(0.10, 0.14, 0.20, 0.78) : Qt.rgba(0.05, 0.08, 0.12, 0.58))
    borderSpec: Border.flat(lightSurface ? Qt.rgba(0.16, 0.16, 0.15, 0.16) : Qt.rgba(1, 1, 1, 0.10), 1)

    Rectangle {
      anchors.right: parent.right
      anchors.rightMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      width: 34
      height: 34
      radius: 17
      color: pill.lightSurface ? Qt.rgba(0.16, 0.16, 0.15, 0.08) : Qt.rgba(1, 1, 1, 0.07)
      Text {
        anchors.centerIn: parent
        text: "󰍬"
        color: pill.lightSurface ? Qt.rgba(0.16, 0.16, 0.15, 0.75) : Qt.rgba(1, 1, 1, 0.75)
        font.family: Style.font.family
        font.pixelSize: 15
      }
    }

    Text {
      id: pillIcon
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX + pill.borderLeft
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "󰍉"
      color: pill.lightSurface ? "#595752" : Qt.rgba(1, 1, 1, 0.72)
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    Text {
      anchors.left: pillIcon.right
      anchors.leftMargin: Style.spacing.xl
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.controlPaddingX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: pill.placeholder
      color: pill.lightSurface ? "#595752" : Qt.rgba(1, 1, 1, 0.68)
      font.family: Style.uiFont
      font.pixelSize: Style.font.title
      elide: Text.ElideRight
    }

    // A TapHandler, not a MouseArea: it lets go once the touch turns into a
    // drag, so the dock's swipe-up (recent apps) still sees it. Held still,
    // the voice bar (held), as on the pill over an app.
    TapHandler {
      id: pillTouch
      longPressThreshold: 0.45
      onTapped: pill.tapped()
      onLongPressed: pill.held()
    }
  }

  // The home pill: a light bar in a dark outline with a soft halo, so it
  // shows over a dark app and a white one (a browser page, a document) alike.
  component HomePill: Item {
    width: pillBar.width + 6
    height: pillBar.height + 6

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Qt.rgba(0, 0, 0, 0.22)
    }

    Rectangle {
      id: pillBar
      anchors.centerIn: parent
      width: 120
      height: 6
      radius: height / 2
      color: Qt.rgba(1, 1, 1, 0.9)
      border.width: 1
      border.color: Qt.rgba(0, 0, 0, 0.55)
    }
  }

  // Where a home swipe starts. Swipe up and let go: home. Swipe up and hold
  // still for a moment (or swipe far up): recent apps, while the finger is
  // still down, as Android's gesture navigation does. Double-tap: show or
  // hide the on-screen keyboard. Hold still: ask the agent by voice
  // (omamobile.voice) until the finger lets go. strip names the surface in
  // the log: "pill" over an app, "keyboard" under the keyboard.
  component HomeSwipe: Item {
    id: swipeArea
    property string strip: "pill"
    // Items over the strip whose taps are their own: a tap there is never
    // half of a double tap, and a hold there isn't the pill's. None since
    // 0.2.61 (the pill is the whole bar), kept for keys a layout may add.
    property var ownTaps: []

    function onOwnKey(x, y) {
      var keys = swipeArea.ownTaps || []
      for (var i = 0; i < keys.length; i++) {
        var own = keys[i]
        if (own && own.visible && own.contains(own.mapFromItem(swipeArea, x, y))) return true
      }
      return false
    }

    // A TapHandler with the default DragThreshold policy grabs only
    // passively: once the touch moves past the drag threshold the
    // DragHandler takes it over and the tap is cancelled, so a swipe is
    // never also a tap. A tap never moves that far, so the DragHandler never
    // activates and a double tap goes neither home nor to recent apps. A
    // single tap does nothing, as before (the app still loses it).
    //
    // A hold (still, 0.45 s) opens the voice bar (root.voiceHold), as
    // Android's assistant gesture does. It fires only while the finger
    // hasn't moved past the drag threshold: a swipe takes the touch first
    // and cancels it, and a finger that moves after it fired is still a
    // swipe (home or recent apps).
    TapHandler {
      id: doubleTap
      property bool lastOwn: false
      longPressThreshold: 0.45
      onLongPressed: {
        if (swipeArea.onOwnKey(doubleTap.point.position.x, doubleTap.point.position.y)) return
        root.voiceHold()
      }
      onTapped: function(eventPoint) {
        var onOwn = swipeArea.onOwnKey(eventPoint.position.x, eventPoint.position.y)
        var wasOwn = doubleTap.lastOwn
        doubleTap.lastOwn = onOwn
        if (doubleTap.tapCount === 2 && !onOwn && !wasOwn) root.keyboardCall("toggleKeyboard")
      }
    }

    DragHandler {
      id: swipe
      target: null
      xAxis.enabled: false
      property real swipeY: 0
      property bool recents: false
      onActiveTranslationChanged: {
        swipeY = activeTranslation.y
        // Over the open drawer a swipe only closes it: recent apps from
        // there left the drawer half open over the next app.
        if (recents || root.opened) return
        if (swipeY < -120) {
          recents = true
          hold.stop()
          root.showRecents()
        } else if (swipeY < -24) {
          hold.restart()
        }
      }
      onActiveChanged: {
        if (active) { swipeY = 0; recents = false; return }
        hold.stop()
        console.log("omamobile-home-indicator: swipe", Math.round(swipeY), recents ? "recents" : "", "(" + swipeArea.strip + ")")
        if (!recents && swipeY < -24 && root.opened) {
          // Over the drawer (searching): the keyboard goes and the drawer
          // closes, back to the home screen.
          root.keyboardCall("hideKeyboard")
          root.dismiss(0)
        } else if (!recents && swipeY < -24 && !root.appOnScreen) {
          // On the home screen (the keyboard's strip, no app): the drawer
          // opens, as the dock's swipe does, and the keyboard goes.
          root.keyboardCall("hideKeyboard")
          root.expand()
        } else if (!recents && swipeY < -24) root.goHome()
      }
    }

    Timer {
      id: hold
      interval: 350
      onTriggered: {
        if (!swipe.active || swipe.recents || root.opened) return
        swipe.recents = true
        root.showRecents()
      }
    }
  }

  // One app in the grid: icon over a two-line name.
  component AppCell: Item {
    id: cell

    property var entry: null
    objectName: "app-" + (entry ? entry.id : "")
    property bool highlighted: false
    signal tapped()
    signal held()

    BorderSurface {
      anchors.fill: parent
      anchors.margins: Style.spacing.xs
      radius: Style.cornerRadius
      color: cellTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
        : cell.highlighted ? Commons.Color.menu.selectedBackground : "transparent"
      borderSpec: cell.highlighted ? Border.flat(Commons.Color.accent, Math.max(1, Style.normalBorderWidth)) : Border.none()
    }

    Image {
      id: icon
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 8
      width: 54
      height: 54
      scale: cellTouch.pressed ? 0.92 : 1.0
      Behavior on scale { NumberAnimation { duration: 90 } }
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      sourceSize.width: width * Screen.devicePixelRatio
      sourceSize.height: height * Screen.devicePixelRatio
      source: root.appLibrary && cell.entry ? root.appLibrary.iconSource(cell.entry.icon) : ""
    }

    Text {
      visible: root.cfgDrawerLabels
      anchors.top: icon.bottom
      anchors.topMargin: Style.spacing.md
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.spacing.sm
      anchors.rightMargin: Style.spacing.sm
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: root.appLibrary && cell.entry ? root.appLibrary.entryName(cell.entry) : ""
      color: cell.highlighted ? Commons.Color.menu.selectedText : root.foreground
      font.family: root.uiFont
      font.pixelSize: Math.max(12, Style.font.caption)
      wrapMode: Text.Wrap
      maximumLineCount: 2
      elide: Text.ElideRight
    }

    MouseArea {
      id: cellTouch
      anchors.fill: parent
      // Not when the touch pulled the drawer down instead.
      onClicked: if (!root.pullMoved) cell.tapped()
      onPressAndHold: if (!root.pullMoved) cell.held()
    }
  }
}
