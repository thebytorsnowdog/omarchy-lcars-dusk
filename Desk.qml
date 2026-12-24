import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

// LCARS Desk: one DeskView per screen on the desktop layer, fed by
// collector.py. Shown only while an LCARS theme is on.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool hidden: false
  property bool raised: false
  property string themeName: ""
  readonly property bool shown: !hidden && themeName.toLowerCase().indexOf("lcars") === 0

  property var snapshot: null
  property real snapshotAt: 0
  property real now: Date.now()
  property var colours: ({})

  readonly property string currentDir: Quickshell.env("HOME") + "/.local/state/omarchy/current"
  readonly property string collectorPath: decodeURIComponent(String(Qt.resolvedUrl("collector.py")).replace(/^file:\/\//, ""))

  // The bar draws over the desktop layer, so the view starts below it. A notch
  // makes the bar taller on that screen alone, so ask for it by name.
  function topInsetFor(screenName) {
    var bar = shell ? shell.bar : null
    if (!bar || bar.barHidden || bar.position !== "top") return 33
    var size = typeof bar.barSizeFor === "function" ? bar.barSizeFor(screenName) : bar.barSize
    return size > 0 ? size : 33
  }

  // --------------------------------------------------------------- collector

  // Set while we stop the collector ourselves, so its exit is not a failure.
  property bool stopping: false

  onShownChanged: syncCollector()
  Component.onCompleted: syncCollector()

  function syncCollector() {
    restartTimer.stop()
    if (shown) {
      if (!collector.running) collector.running = true
      return
    }
    raised = false
    if (collector.running) {
      stopping = true
      collector.running = false
    }
  }

  function readSnapshot(line) {
    var text = String(line || "").trim()
    if (!text) return
    try {
      var next = JSON.parse(text)
      if (!next || typeof next !== "object") return
      root.snapshot = next
      root.snapshotAt = Date.now()
    } catch (e) {
      console.warn("lcars-desk: unreadable line from the collector: " + e)
    }
  }

  Process {
    id: collector
    command: ["python3", root.collectorPath, "--interval", "4"]
    stdout: SplitParser { onRead: function(line) { root.readSnapshot(line) } }
    onExited: function(code) {
      var expected = root.stopping
      root.stopping = false
      if (!root.shown) return
      // Hidden and shown again before the old one had gone: start at once.
      if (expected) Qt.callLater(root.syncCollector)
      else {
        console.warn("lcars-desk: the collector exited with " + code + ", restarting in 10 seconds")
        restartTimer.restart()
      }
    }
  }
  Timer {
    id: restartTimer
    interval: 10000
    onTriggered: if (root.shown) collector.running = true
  }
  Timer {
    interval: 10000
    repeat: true
    running: root.shown
    triggeredOnStart: true
    onTriggered: root.now = Date.now()
  }

  // ------------------------------------------------------------------- theme

  // Omarchy names some palette keys in two ways; the view uses the long ones.
  readonly property var paletteAliases: ({
    lighter_bg: "lighter_background", dark_fg: "dark_foreground", light_fg: "light_foreground",
    bright_fg: "bright_foreground", purple: "magenta"
  })

  function parsePalette(text) {
    var found = {}, aliased = {}
    String(text || "").split("\n").forEach(function(line) {
      var match = /^\s*([A-Za-z0-9_]+)\s*=\s*"(#[0-9A-Fa-f]{6})"\s*(?:#.*)?$/.exec(line)
      if (!match) return
      found[match[1]] = match[2]
      if (root.paletteAliases[match[1]]) aliased[root.paletteAliases[match[1]]] = match[2]
    })
    // Caught half way through a theme change: keep the colours we have.
    if (found.background && found.foreground) root.colours = Object.assign(aliased, found)
  }

  // The whole theme directory is swapped, which leaves a watcher on the old
  // file, so every change reads both again, and once more when it has settled.
  function rereadTheme() {
    nameFile.reload()
    coloursFile.reload()
  }
  function themeChanged() {
    rereadTheme()
    settleTimer.restart()
  }

  FileView {
    id: nameFile
    path: root.currentDir + "/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: root.themeChanged()
    onLoaded: root.themeName = String(text()).trim()
  }
  FileView {
    id: coloursFile
    path: root.currentDir + "/theme/colors.toml"
    watchChanges: true
    printErrors: false
    onFileChanged: root.themeChanged()
    onLoaded: root.parsePalette(text())
  }
  Timer {
    id: settleTimer
    interval: 1000
    onTriggered: root.rereadTheme()
  }

  // ----------------------------------------------------------------- actions

  // T3 Code opens a link to one of its threads and comes to the front. Without
  // both ids there is no link, so just bring the window forward.
  function openThread(id) {
    var environment = snapshot && snapshot.t3 ? snapshot.t3.environment : null
    if (id && environment)
      Quickshell.execDetached(["xdg-open", "t3code://threads/" + encodeURIComponent(environment) + "/" + encodeURIComponent(id)])
    else
      Quickshell.execDetached(["omarchy-launch-or-focus", "com.t3tools.T3Code", "gtk-launch com.t3tools.T3Code"])
    raised = false
  }

  function openRingside() {
    Quickshell.execDetached(["xdg-open", "http://127.0.0.1:8700"])
    raised = false
  }

  // Climbs from the agent to the first parent that owns a window. The pid
  // arrives as $1; nothing is written into the script.
  readonly property string focusScript: [
    'pid=$1',
    '[[ $pid =~ ^[0-9]+$ ]] || exit 1',
    'clients=$(hyprctl clients -j) || exit 1',
    'while (( pid > 1 )); do',
    '  address=$(jq -r --argjson pid "$pid" "first(.[] | select(.pid == \\$pid) | .address) // empty" <<<"$clients")',
    '  if [[ -n $address ]]; then',
    '    [[ $address =~ ^0x[0-9a-f]+$ ]] || exit 1',
    '    exec hyprctl dispatch "hl.dsp.focus({ window = \\"address:$address\\" })"',
    '  fi',
    '  pid=$(ps -o ppid= -p "$pid" | tr -d " ")',
    '  [[ $pid =~ ^[0-9]+$ ]] || exit 1',
    'done',
    'exit 1'
  ].join("\n")

  function focusAgent(pid) {
    var agents = snapshot && snapshot.agents ? snapshot.agents : []
    var agent = null
    for (var i = 0; i < agents.length; i++) if (agents[i] && agents[i].pid === pid) agent = agents[i]
    if (!agent) return
    if (agent.host === "T3 Code") {
      openThread(agent.thread || "")
      return
    }
    Quickshell.execDetached(["bash", "-c", focusScript, "lcars-desk-focus", String(pid)])
    raised = false
  }

  IpcHandler {
    target: "lcars-desk"

    function toggle(): void {
      root.hidden = !root.hidden
    }
    function raise(): void {
      root.hidden = false
      root.raised = root.shown && !root.raised
    }
    function status(): string {
      return JSON.stringify({
        shown: root.shown,
        raised: root.raised,
        theme: root.themeName,
        snapshotAgeMs: root.snapshotAt > 0 ? Date.now() - root.snapshotAt : null
      })
    }
  }

  // ----------------------------------------------------------------- windows

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: window
      required property var modelData
      readonly property bool onFocusedMonitor: !!Hyprland.focusedMonitor && Hyprland.focusedMonitor.name === modelData.name

      screen: modelData
      visible: root.shown
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.namespace: "lcars-desk"
      WlrLayershell.layer: root.raised ? WlrLayer.Overlay : WlrLayer.Bottom
      WlrLayershell.keyboardFocus: root.raised && window.onFocusedMonitor ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

      DeskView {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.raised = false

        snapshot: root.snapshot
        now: root.now
        palette: root.colours
        raised: root.raised
        topInset: root.topInsetFor(window.modelData.name)

        onOpenThread: function(id) { root.openThread(id) }
        onOpenRingside: root.openRingside()
        onFocusAgent: function(pid) { root.focusAgent(pid) }
        onDismissed: root.raised = false
      }
    }
  }
}
