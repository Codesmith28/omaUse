import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property var shell: null

  readonly property var widgetSettings: {
    var layout = shell && shell.barConfig && shell.barConfig.layout ? shell.barConfig.layout : null
    if (!layout) return ({})
    var sections = ["left", "centerBegin", "center", "centerEnd", "tray", "right"]
    for (let s = 0; s < sections.length; s++) {
      const list = layout[sections[s]]
      if (!list || typeof list.length !== "number") continue
      for (let i = 0; i < list.length; i++) {
        const entry = list[i]
        if (entry && entry.id === "codesmith28.omause") {
          return entry
        }
      }
    }
    return ({})
  }

  readonly property int idleTimeoutSec: Math.max(30, Number(setting("idleTimeoutSec", 180)) || 180)
  readonly property bool respectInhibitors: setting("respectInhibitors", true) !== false
  readonly property int weekStart: {
    var d = Qt.locale().firstDayOfWeek
    return (d >= 1 && d <= 7) ? d : 1
  }

  readonly property var activeToplevel: ToplevelManager.activeToplevel
  readonly property string activeAppId: {
    if (!activeToplevel) return ""
    if (activeToplevel.appId && String(activeToplevel.appId).trim() !== "") {
      return String(activeToplevel.appId).slice(0, 64)
    }
    var entries = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i]
      if (entry && entry.wayland === activeToplevel && entry.lastIpcObject) {
        const cls = entry.lastIpcObject.class || entry.lastIpcObject.initialClass
        if (cls && String(cls).trim() !== "") {
          return String(cls).slice(0, 64)
        }
      }
    }
    return ""
  }

  readonly property string resolvedBinPath: {
    var url = String(Qt.resolvedUrl("bin/omause"))
    return url.indexOf("file://") === 0 ? url.slice(7) : url
  }

  property bool locked: false
  // Nothing is recorded until the shell has said whether the session is locked.
  property bool lockKnown: false
  property bool trackerVerified: false
  property bool isIdle: idleMonitor.isIdle
  property bool trackingActive: !isIdle && lockKnown && !locked
  property int serveRestartAttempts: 0
  property double serveStartedAtMs: 0

  function setting(name, fallback) {
    var v = widgetSettings ? widgetSettings[name] : undefined
    return (v === undefined || v === null) ? fallback : v
  }

  function retryLater() {
    if (serveRestartAttempts >= 6) {
      console.warn("omause: tracker did not start after 6 attempts; stopping")
      return false
    }
    serveRestartAttempts += 1
    serveRestartTimer.restart()
    return true
  }

  function sendCommand(obj) {
    if (!serveProcess.running) return false
    serveProcess.write(JSON.stringify(obj) + "\n")
    return true
  }

  function sendTick() {
    sendCommand({
      op: "tick",
      active: root.trackingActive,
      locked: root.locked,
      app: root.activeAppId,
      ts: Math.floor(Date.now() / 1000)
    })
  }

  function sendConfig() {
    sendCommand({
      op: "config",
      weekStart: root.weekStart,
      utcOffsetSec: Math.round(-new Date().getTimezoneOffset() * 60)
    })
  }

  function checkLockState() {
    if (!lockCheckProcess.running) {
      lockCheckProcess.running = true
    }
  }

  Component.onCompleted: {
    checkLockState()
  }

  onTrackingActiveChanged: sendTick()
  onActiveAppIdChanged: {
    if (root.locked) {
      root.checkLockState()
    }
    if (trackingActive) {
      sendTick()
    }
  }
  onIdleTimeoutSecChanged: idleRearmTimer.restart()

  onWeekStartChanged: sendConfig()

  Timer {
    id: idleRearmTimer
    interval: 150
    repeat: false
  }

  IdleMonitor {
    id: idleMonitor
    enabled: !idleRearmTimer.running
    timeout: root.idleTimeoutSec
    respectInhibitors: root.respectInhibitors

    onIsIdleChanged: {
      root.checkLockState()
    }
  }

  Timer {
    id: lockRecheckTimer
    interval: 2000
    repeat: true
    running: root.locked || !root.lockKnown
    onTriggered: root.checkLockState()
  }

  Timer {
    id: tickTimer
    interval: 60000
    repeat: true
    running: root.trackingActive
    onTriggered: {
      root.checkLockState()
      root.sendTick()
    }
  }

  Timer {
    id: serveRestartTimer
    interval: Math.min(30000, 2000 * Math.pow(2, Math.max(0, root.serveRestartAttempts - 1)))
    repeat: false
    onTriggered: {
      if (!serveProcess.running && root.serveRestartAttempts <= 6) {
        fetchProcess.running = true
      }
    }
  }

  Process {
    id: lockCheckProcess
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: StdioCollector { id: lockCheckOutput }
    onExited: function(code, status) {
      var out = code === 0 ? String(lockCheckOutput.text).trim() : ""
      var known = out === "true" || out === "false"
      if (known) root.locked = out === "true"
      root.lockKnown = known
    }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // The tracker is not in the git repository: a new install or update gets it here.
  Process {
    id: fetchProcess
    running: true
    command: ["bash", String(Qt.resolvedUrl("fetch-binary.sh")).replace("file://", "")]
    stderr: SplitParser {
      onRead: function(line) {
        console.warn("omause:", line)
      }
    }
    onExited: function(code, status) {
      root.trackerVerified = code === 0
      if (code === 0) {
        serveProcess.running = true
      } else if (!root.retryLater()) {
        Quickshell.execDetached(["omarchy-notification-send", strings.t("title", "omaUse"), strings.t("fetch.failed")])
      }
    }
  }

  Process {
    id: serveProcess
    stdinEnabled: true
    command: [root.resolvedBinPath, "serve"]
    stderr: SplitParser {
      onRead: function(line) {
        console.warn("omause:", line)
      }
    }
    onStarted: {
      root.serveStartedAtMs = Date.now()
      root.sendConfig()
      root.sendTick()
    }
    onExited: function(code, status) {
      var ranLongEnough = root.serveStartedAtMs > 0 && (Date.now() - root.serveStartedAtMs) > 10000
      root.serveStartedAtMs = 0
      if (ranLongEnough) {
        root.serveRestartAttempts = 0
      }
      root.retryLater()
    }
  }

  ShellIpc {
    target: "codesmith28.omause"

    function status(): string {
      return JSON.stringify({
        active: root.trackingActive,
        idle: root.isIdle,
        locked: root.locked,
        lockKnown: root.lockKnown,
        app: root.activeAppId,
        weekStart: root.weekStart,
        idleTimeoutSec: root.idleTimeoutSec
      })
    }

    function resetToday(): string {
      root.sendCommand({
        op: "reset_today",
        ts: Math.floor(Date.now() / 1000)
      })
      return JSON.stringify({ reset: true })
    }
  }
}
