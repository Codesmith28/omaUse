import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root

  moduleName: "codesmith28.omause"

  readonly property string stateHome: {
    var xdg = Quickshell.env("XDG_STATE_HOME")
    if (xdg && xdg !== "") return xdg
    return Quickshell.env("HOME") + "/.local/state"
  }
  readonly property string snapshotPath: stateHome + "/omarchy/omause/snapshot.json"

  // Preview override for `omarchy agent look plugin --set`
  property var previewSnapshot: null

  readonly property string resolvedBinPath: {
    var url = String(Qt.resolvedUrl("bin/omause"))
    return url.indexOf("file://") === 0 ? url.slice(7) : url
  }

  property bool popupOpen: false
  property bool popupLoaded: false
  property bool detailsOpen: false
  property int weekOffset: 0
  property var weekViewData: null

  function close() {
    popupOpen = false
  }

  function service() {
    return bar && bar.shell ? bar.shell.serviceFor(moduleName) : null
  }

  // The shell tells bar widgets, but not plugin services, when the session locks.
  // False can also mean the bar went away, so an unlock is checked, not assumed.
  readonly property bool sessionLocked: bar ? bar.sessionLocked === true : false
  onSessionLockedChanged: {
    var svc = service()
    if (!svc) return
    if (sessionLocked) svc.locked = true
    else svc.checkLockState()
  }

  // Every open starts at the current week.
  onPopupOpenChanged: {
    if (popupOpen) {
      weekViewData = null
      fetchWeek(0)
    }
  }

  function fetchWeek(offset) {
    root.weekOffset = Math.min(0, Math.floor(Number(offset) || 0))
    // A preview brings its own data; a running fetch checks for a newer request when it exits.
    if (root.previewSnapshot || weekFetchProcess.running) return
    // The service checks the tracker's checksum; until then the popup shows the snapshot.
    var svc = root.service()
    if (!svc || !svc.trackerVerified) return
    weekFetchProcess.fetchedOffset = root.weekOffset
    weekFetchProcess.command = [root.resolvedBinPath, "week", "--offset", String(root.weekOffset), "--json"]
    weekFetchProcess.running = true
  }

  function navigateWeek(delta) {
    var next = Math.min(0, root.weekOffset + delta)
    if (next !== root.weekOffset) fetchWeek(next)
  }

  property var fileSnapshot: ({
    todaySec: 0,
    weekTotalSec: 0,
    weekAvgSec: 0,
    monthSec: 0,
    weekStart: 1,
    week: [
      { label: "Mo", sec: 0, isToday: true, isFuture: false },
      { label: "Tu", sec: 0, isToday: false, isFuture: true },
      { label: "We", sec: 0, isToday: false, isFuture: true },
      { label: "Th", sec: 0, isToday: false, isFuture: true },
      { label: "Fr", sec: 0, isToday: false, isFuture: true },
      { label: "Sa", sec: 0, isToday: false, isFuture: true },
      { label: "Su", sec: 0, isToday: false, isFuture: true }
    ],
    apps: []
  })

  readonly property var snapshot: previewSnapshot ? previewSnapshot : fileSnapshot
  readonly property int todaySec: Number(snapshot.todaySec) || 0

  onPreviewSnapshotChanged: {
    if (previewSnapshot) popupLoaded = true
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function tr(key, fallback) {
    return strings.t(key, fallback)
  }

  function fmtNum(n, decimals) {
    if (Commons.I18n && typeof Commons.I18n.formatNumber === "function") {
      return decimals !== undefined ? Commons.I18n.formatNumber(n, decimals) : Commons.I18n.formatNumber(n)
    }
    return decimals !== undefined ? Number(n).toFixed(decimals) : String(n)
  }

  function formatDuration(sec) {
    var s = Math.max(0, Math.floor(Number(sec) || 0))
    if (s === 0) return fmtNum(0) + "m"
    if (s < 60) return "<" + fmtNum(1) + "m"
    var mins = Math.floor(s / 60)
    var hrs = Math.floor(mins / 60)
    var remMins = mins % 60
    if (hrs > 0) {
      return fmtNum(hrs) + "h " + fmtNum(remMins) + "m"
    }
    return fmtNum(mins) + "m"
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  FileView {
    id: snapshotView
    path: root.snapshotPath
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        const parsed = JSON.parse(text())
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return

        function clampSec(v) {
          const n = Number(v)
          return (isFinite(n) && n >= 0) ? Math.floor(n) : 0
        }

        const safeApps = []
        if (Array.isArray(parsed.apps)) {
          const capped = parsed.apps.slice(0, 200)
          for (let i = 0; i < capped.length; i++) {
            const a = capped[i]
            if (!a || typeof a !== "object") continue
            safeApps.push({
              id: String(a.id || "").slice(0, 64),
              name: String(a.name || a.id || "").slice(0, 64),
              sec: clampSec(a.sec)
            })
          }
        }

        let safeWeek = root.fileSnapshot.week
        if (Array.isArray(parsed.week) && parsed.week.length === 7) {
          let validWeek = true
          const builtWeek = []
          for (let w = 0; w < 7; w++) {
            const d = parsed.week[w]
            if (!d || typeof d !== "object" || Array.isArray(d)) {
              validWeek = false
              break
            }
            builtWeek.push({
              date: String(d.date || "").slice(0, 10),
              label: String(d.label || "").slice(0, 8),
              sec: clampSec(d.sec),
              isToday: Boolean(d.isToday),
              isFuture: Boolean(d.isFuture)
            })
          }
          if (validWeek) safeWeek = builtWeek
        }

        root.fileSnapshot = {
          todaySec: clampSec(parsed.todaySec),
          weekTotalSec: clampSec(parsed.weekTotalSec),
          weekAvgSec: clampSec(parsed.weekAvgSec),
          monthSec: clampSec(parsed.monthSec),
          weekStart: Number(parsed.weekStart) || 1,
          week: safeWeek,
          apps: safeApps
        }
        if (root.popupOpen || root.detailsOpen) root.fetchWeek(root.weekOffset)
      } catch (e) {
        // Ignore transient partial writes
      }
    }
  }

  BarIconButton {
    id: button
    bar: root.bar
    tooltipText: root.tr("title", "omaUse") + " · " + root.formatDuration(root.todaySec)
    iconComponent: Component {
      Hourglass {
        width: Style.bar.iconSize * 0.8
        height: Style.bar.iconSize
        color: button.foreground
        // Only while in use: turning all day would keep the bar redrawing.
        flowing: root.popupOpen || root.detailsOpen
      }
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.popupLoaded = true
        root.popupOpen = !root.popupOpen
      }
    }
  }

  Process {
    id: weekFetchProcess
    property int fetchedOffset: 0
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const parsed = JSON.parse(text)
          if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
            root.weekViewData = parsed
          }
        } catch (e) {
          console.warn("omause: could not read week data:", e)
        }
      }
    }
    onExited: function(code, status) {
      if (fetchedOffset !== root.weekOffset) root.fetchWeek(root.weekOffset)
    }
  }

  Loader {
    id: popupLoader
    active: root.popupLoaded
    asynchronous: false
    source: Qt.resolvedUrl("PopupPanel.qml")
    onLoaded: {
      item.host = root
      item.anchorItem = root
    }
  }
}
