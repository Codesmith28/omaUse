import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

Item {
  id: root

  property var shell: null

  readonly property var widgetSettings: {
    var layout = shell && shell.barConfig && shell.barConfig.layout ? shell.barConfig.layout : null
    if (!layout) return ({})
    var sections = ["left", "centerBegin", "center", "centerEnd", "tray", "right"]
    for (var s = 0; s < sections.length; s++) {
      var list = layout[sections[s]]
      if (!list || typeof list.length !== "number") continue
      for (var i = 0; i < list.length; i++) {
        var entry = list[i]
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
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      if (entry && entry.wayland === activeToplevel && entry.lastIpcObject) {
        var cls = entry.lastIpcObject.class || entry.lastIpcObject.initialClass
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
  property bool isIdle: idleMonitor.isIdle
  property bool trackingActive: !isIdle && !locked
  property int serveRestartAttempts: 0
  property double serveStartedAtMs: 0

  function setting(name, fallback) {
    var v = widgetSettings ? widgetSettings[name] : undefined
    return (v === undefined || v === null) ? fallback : v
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
    running: root.locked
    onTriggered: root.checkLockState()
  }

  Timer {
    id: tickTimer
    interval: 60000
    repeat: true
    running: root.trackingActive
    onTriggered: root.sendTick()
  }

  Timer {
    id: serveRestartTimer
    interval: Math.min(30000, 2000 * Math.pow(2, Math.max(0, root.serveRestartAttempts - 1)))
    repeat: false
    onTriggered: {
      if (!serveProcess.running && root.serveRestartAttempts <= 6) {
        serveProcess.running = true
      }
    }
  }

  Process {
    id: lockCheckProcess
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: StdioCollector {
      onStreamFinished: {
        var out = String(text).trim().toLowerCase()
        root.locked = (out === "true" || out === "1" || out === "locked")
      }
    }
    onExited: function(code, status) {
      if (code !== 0 && root.locked) {
        root.locked = false
      }
    }
  }

  Process {
    id: serveProcess
    stdinEnabled: true
    running: true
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
      if (root.serveRestartAttempts < 6) {
        root.serveRestartAttempts += 1
        serveRestartTimer.restart()
      } else {
        console.warn("omause: serveProcess exceeded max restart attempts (6); stopping")
      }
    }
  }

  ShellIpc {
    target: "codesmith28.omause"

    function status(): string {
      return JSON.stringify({
        active: root.trackingActive,
        idle: root.isIdle,
        locked: root.locked,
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
