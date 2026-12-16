import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Spline.js" as Spline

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

  property bool popupOpen: false
  property bool infoOpen: false
  property bool showAllApps: false

  property real barHourglassAngle: 0
  property real popupHourglassAngle: 0
  property int hourglassPhase: 0
  readonly property var hourglassGlyphs: ["󰔠", "󰔟", "󰔞"]
  readonly property string currentHourglassGlyph: hourglassGlyphs[Math.min(2, hourglassPhase)]

  onTodaySecChanged: {
    if (!previewSnapshot && todaySec > 0) {
      barHourglassAngle += 180
    }
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      hourglassPhase = 0
    }
  }

  function close() {
    popupOpen = false
    infoOpen = false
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
  readonly property int weekTotalSec: Number(snapshot.weekTotalSec) || 0
  readonly property int monthSec: Number(snapshot.monthSec) || 0
  readonly property var appsList: snapshot.apps && snapshot.apps.length ? snapshot.apps : []
  readonly property int maxAppSec: appsList.length > 0 ? Math.max(1, Number(appsList[0].sec) || 1) : 1

  property int hoveredDayIndex: -1
  property int selectedDayIndex: -1

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function fmtNum(n, decimals) {
    if (Commons.I18n && typeof Commons.I18n.formatNumber === "function") {
      return decimals !== undefined ? Commons.I18n.formatNumber(n, decimals) : Commons.I18n.formatNumber(n)
    }
    return decimals !== undefined ? Number(n).toFixed(decimals) : String(n)
  }

  function formatDuration(sec) {
    var s = Math.max(0, Math.floor(Number(sec) || 0))
    if (s < 60) return "<" + fmtNum(1) + "m"
    var mins = Math.floor(s / 60)
    var hrs = Math.floor(mins / 60)
    var remMins = mins % 60
    if (hrs > 0) {
      return fmtNum(hrs) + "h " + fmtNum(remMins) + "m"
    }
    return fmtNum(mins) + "m"
  }

  function formatScale(sec) {
    var totalMins = Math.round((Number(sec) || 0) / 60)
    if (totalMins === 0) return "0h"
    var hrs = Math.floor(totalMins / 60)
    var mins = totalMins % 60
    if (hrs === 0) return fmtNum(mins) + "m"
    if (mins === 0) return fmtNum(hrs) + "h"
    if (mins === 30) return fmtNum(hrs + 0.5, 1) + "h"
    return fmtNum(hrs) + "h " + fmtNum(mins) + "m"
  }

  function dayLabel(raw) {
    var k = String(raw || "").toLowerCase()
    var map = {
      "mo": strings.t("days.mo", "Mo"),
      "tu": strings.t("days.tu", "Tu"),
      "we": strings.t("days.we", "We"),
      "th": strings.t("days.th", "Th"),
      "fr": strings.t("days.fr", "Fr"),
      "sa": strings.t("days.sa", "Sa"),
      "su": strings.t("days.su", "Su")
    }
    return map[k] || String(raw || "")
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
        var parsed = JSON.parse(text())
        if (parsed && typeof parsed === "object") {
          root.fileSnapshot = parsed
        }
      } catch (e) {
        // Ignore transient partial writes
      }
    }
  }

  BarIconButton {
    id: button
    bar: root.bar
    text: "󰔟"
    textRotation: root.barHourglassAngle
    labelText: ""
    tooltipText: strings.t("title", "omaUse") + " · " + root.formatDuration(root.todaySec)

    Behavior on textRotation {
      NumberAnimation {
        duration: Style.duration(260)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
        root.barHourglassAngle += 180
      }
    }
  }

  Timer {
    id: hourglassTimer
    running: root.popupOpen
    interval: 1100
    repeat: true
    onTriggered: {
      if (root.hourglassPhase < 2) {
        root.hourglassPhase += 1
      } else {
        root.hourglassPhase = 0
        root.popupHourglassAngle += 180
      }
    }
  }

  PopupCard {
    id: popup
    open: root.popupOpen
    anchorItem: root
    bar: root.bar
    owner: root
    contentWidth: fittedContentWidth(Style.space(380))
    contentHeight: fittedContentHeight(cardContent.implicitHeight)

    ColumnLayout {
      id: cardContent
      width: parent.width
      spacing: Style.space(12)

      // Header: Hourglass + Title + Info Icon + Today Total
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)

        Text {
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: root.currentHourglassGlyph
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          color: Commons.Color.accent
          rotation: root.popupHourglassAngle
          transformOrigin: Item.Center

          Behavior on rotation {
            NumberAnimation {
              duration: Style.duration(280)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
            }
          }
        }

        Text {
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: strings.t("title", "omaUse")
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.weight: Font.DemiBold
          color: Commons.Color.popups.text
        }

        Rectangle {
          id: infoBadge
          Layout.alignment: Qt.AlignVCenter
          width: Style.space(22)
          height: Style.space(22)
          radius: width / 2
          color: root.infoOpen
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            : (infoMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1) : "transparent")

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "󰋼"
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            color: root.infoOpen ? Commons.Color.accent : Commons.Color.muted
          }

          MouseArea {
            id: infoMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.infoOpen = !root.infoOpen
          }
        }

        Item { Layout.fillWidth: true }

        Text {
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: root.formatDuration(root.todaySec)
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.weight: Font.Bold
          font.features: ({ "tnum": 1 })
          color: Commons.Color.popups.text
        }
      }

      // Stats Strip: This Week & This Month
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)

        Repeater {
          model: [
            { label: strings.t("stats.week", "This Week"), val: root.formatDuration(root.weekTotalSec) },
            { label: strings.t("stats.month", "This Month"), val: root.formatDuration(root.monthSec) }
          ]

          delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: statCol.implicitHeight + Style.space(12)
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)

            ColumnLayout {
              id: statCol
              anchors.centerIn: parent
              spacing: Style.space(2)

              Text {
                Layout.alignment: Qt.AlignHCenter
                textFormat: Text.PlainText
                text: modelData.label
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                color: Commons.Color.muted
              }

              Text {
                Layout.alignment: Qt.AlignHCenter
                textFormat: Text.PlainText
                text: modelData.val
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                color: Commons.Color.popups.text
              }
            }
          }
        }
      }

      // Smooth 7-day weekly curve + light grid
      Item {
        id: chartContainer
        Layout.fillWidth: true
        implicitHeight: Style.space(128)

        readonly property var weekData: {
          var w = root.snapshot.week
          if (w && w.length === 7) return w
          return [
            { label: "Mo", sec: 0, isToday: true, isFuture: false },
            { label: "Tu", sec: 0, isToday: false, isFuture: true },
            { label: "We", sec: 0, isToday: false, isFuture: true },
            { label: "Th", sec: 0, isToday: false, isFuture: true },
            { label: "Fr", sec: 0, isToday: false, isFuture: true },
            { label: "Sa", sec: 0, isToday: false, isFuture: true },
            { label: "Su", sec: 0, isToday: false, isFuture: true }
          ]
        }

        readonly property real padLeft: Style.space(32)
        readonly property real padRight: Style.space(10)
        readonly property real padTop: Style.space(12)
        readonly property real padBottom: Style.space(22)
        readonly property real plotW: Math.max(10, width - padLeft - padRight)
        readonly property real plotH: Math.max(10, height - padTop - padBottom)

        readonly property real maxSec: {
          var m = 0
          for (var i = 0; i < weekData.length; i++) {
            if (!weekData[i].isFuture) {
              m = Math.max(m, Number(weekData[i].sec) || 0)
            }
          }
          if (m <= 3600) return 3600
          if (m <= 7200) return 7200
          if (m <= 10800) return 10800
          return Math.ceil(m / 7200) * 7200
        }

        readonly property var allPoints: {
          var pts = []
          var n = weekData.length
          for (var i = 0; i < n; i++) {
            var x = padLeft + (n > 1 ? (i / (n - 1)) * plotW : plotW / 2)
            var ratio = Math.max(0, Math.min(1, (Number(weekData[i].sec) || 0) / Math.max(1, maxSec)))
            var y = padTop + plotH * (1 - ratio)
            pts.push({
              x: x,
              y: y,
              sec: Number(weekData[i].sec) || 0,
              label: weekData[i].label || "",
              isFuture: Boolean(weekData[i].isFuture),
              isToday: Boolean(weekData[i].isToday)
            })
          }
          return pts
        }

        readonly property var activePoints: {
          var pts = []
          for (var i = 0; i < allPoints.length; i++) {
            if (!allPoints[i].isFuture) pts.push(allPoints[i])
          }
          return pts
        }

        readonly property var cubicSegments: Spline.monotoneCubicSegments(activePoints, padTop, padTop + plotH)

        function segVal(idx, prop, fallback) {
          return (cubicSegments && idx < cubicSegments.length) ? cubicSegments[idx][prop] : fallback
        }

        function lastActivePoint() {
          return activePoints.length > 0 ? activePoints[activePoints.length - 1] : { x: padLeft, y: padTop + plotH }
        }

        // Y-axis scale labels (max, mid, 0)
        Text {
          x: 0
          y: Math.max(0, chartContainer.padTop - height / 2)
          width: chartContainer.padLeft - Style.space(6)
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: root.formatScale(chartContainer.maxSec)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          color: Commons.Color.muted
          opacity: 0.7
        }

        Text {
          x: 0
          y: chartContainer.padTop + chartContainer.plotH / 2 - height / 2
          width: chartContainer.padLeft - Style.space(6)
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: root.formatScale(chartContainer.maxSec / 2)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          color: Commons.Color.muted
          opacity: 0.7
        }

        Text {
          x: 0
          y: chartContainer.padTop + chartContainer.plotH - height / 2
          width: chartContainer.padLeft - Style.space(6)
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: "0h"
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          color: Commons.Color.muted
          opacity: 0.7
        }

        // Light grid: 3 horizontal lines + 7 vertical day lines
        Repeater {
          model: [0, 0.5, 1]
          delegate: Rectangle {
            required property real modelData
            x: chartContainer.padLeft
            y: chartContainer.padTop + chartContainer.plotH * modelData
            width: chartContainer.plotW
            height: 1
            color: Qt.rgba(Commons.Color.muted.r, Commons.Color.muted.g, Commons.Color.muted.b, 0.16)
          }
        }

        Repeater {
          model: chartContainer.allPoints
          delegate: Rectangle {
            required property var modelData
            x: modelData.x
            y: chartContainer.padTop
            width: 1
            height: chartContainer.plotH
            color: Qt.rgba(Commons.Color.muted.r, Commons.Color.muted.g, Commons.Color.muted.b, 0.1)
          }
        }

        Shape {
          anchors.fill: parent
          antialiasing: true
          visible: chartContainer.activePoints.length >= 2

          // Subtle area fill under non-future curve
          ShapePath {
            id: areaPath
            strokeWidth: 0
            strokeColor: "transparent"
            fillColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
            startX: chartContainer.activePoints.length > 0 ? chartContainer.activePoints[0].x : 0
            startY: chartContainer.padTop + chartContainer.plotH

            PathLine {
              x: chartContainer.activePoints.length > 0 ? chartContainer.activePoints[0].x : 0
              y: chartContainer.activePoints.length > 0 ? chartContainer.activePoints[0].y : 0
            }
            PathCubic {
              control1X: chartContainer.segVal(0, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(0, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(0, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(0, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(0, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(0, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(1, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(1, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(1, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(1, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(1, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(1, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(2, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(2, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(2, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(2, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(2, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(2, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(3, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(3, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(3, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(3, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(3, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(3, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(4, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(4, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(4, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(4, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(4, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(4, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(5, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(5, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(5, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(5, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(5, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(5, "y", chartContainer.lastActivePoint().y)
            }
            PathLine {
              x: chartContainer.lastActivePoint().x
              y: chartContainer.padTop + chartContainer.plotH
            }
          }

          // Smooth spline stroke
          ShapePath {
            id: curvePath
            strokeWidth: 2
            strokeColor: Commons.Color.accent
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            startX: chartContainer.activePoints.length > 0 ? chartContainer.activePoints[0].x : 0
            startY: chartContainer.activePoints.length > 0 ? chartContainer.activePoints[0].y : 0

            PathCubic {
              control1X: chartContainer.segVal(0, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(0, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(0, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(0, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(0, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(0, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(1, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(1, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(1, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(1, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(1, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(1, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(2, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(2, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(2, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(2, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(2, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(2, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(3, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(3, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(3, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(3, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(3, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(3, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(4, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(4, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(4, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(4, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(4, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(4, "y", chartContainer.lastActivePoint().y)
            }
            PathCubic {
              control1X: chartContainer.segVal(5, "c1x", chartContainer.lastActivePoint().x)
              control1Y: chartContainer.segVal(5, "c1y", chartContainer.lastActivePoint().y)
              control2X: chartContainer.segVal(5, "c2x", chartContainer.lastActivePoint().x)
              control2Y: chartContainer.segVal(5, "c2y", chartContainer.lastActivePoint().y)
              x: chartContainer.segVal(5, "x", chartContainer.lastActivePoint().x)
              y: chartContainer.segVal(5, "y", chartContainer.lastActivePoint().y)
            }
          }
        }

        // Interactive day points & 2-letter weekday labels
        Repeater {
          model: chartContainer.allPoints

          delegate: Item {
            required property int index
            required property var modelData
            x: modelData.x - Style.space(10)
            y: 0
            width: Style.space(20)
            height: chartContainer.height

            readonly property bool isHighlighted: !modelData.isFuture && (root.hoveredDayIndex === index || root.selectedDayIndex === index)

            Rectangle {
              visible: !modelData.isFuture
              x: (parent.width - width) / 2
              y: modelData.y - height / 2
              width: isHighlighted ? Style.space(9) : Style.space(6)
              height: width
              radius: width / 2
              color: isHighlighted ? Commons.Color.popups.text : Commons.Color.accent
              border.width: isHighlighted ? 2 : 0
              border.color: Commons.Color.accent

              Behavior on width {
                NumberAnimation { duration: Style.duration(100) }
              }
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              y: chartContainer.padTop + chartContainer.plotH + Style.space(5)
              textFormat: Text.PlainText
              text: root.dayLabel(modelData.label)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.weight: (isHighlighted || modelData.isToday) ? Font.DemiBold : Font.Normal
              color: isHighlighted || modelData.isToday ? Commons.Color.popups.text : Commons.Color.muted
              opacity: modelData.isFuture ? 0.45 : 1.0
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: !modelData.isFuture
              enabled: !modelData.isFuture
              onEntered: root.hoveredDayIndex = index
              onExited: if (root.hoveredDayIndex === index) root.hoveredDayIndex = -1
              onClicked: root.selectedDayIndex = (root.selectedDayIndex === index ? -1 : index)
            }
          }
        }

        // Hover / selected day tooltip
        Rectangle {
          visible: root.hoveredDayIndex >= 0 || root.selectedDayIndex >= 0
          readonly property int activeIdx: root.hoveredDayIndex >= 0 ? root.hoveredDayIndex : root.selectedDayIndex
          readonly property var pt: (activeIdx >= 0 && activeIdx < chartContainer.allPoints.length && !chartContainer.allPoints[activeIdx].isFuture) ? chartContainer.allPoints[activeIdx] : null
          x: pt ? Math.max(chartContainer.padLeft, Math.min(chartContainer.width - width, pt.x - width / 2)) : 0
          y: pt ? Math.max(0, pt.y - height - Style.space(8)) : 0
          width: tipText.implicitWidth + Style.space(10)
          height: tipText.implicitHeight + Style.space(4)
          radius: Style.cornerRadius
          color: Commons.Color.popups.background
          border.width: 1
          border.color: Commons.Color.popups.border

          Text {
            id: tipText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: parent.pt ? (root.dayLabel(parent.pt.label) + ": " + root.formatDuration(parent.pt.sec)) : ""
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.features: ({ "tnum": 1 })
            color: Commons.Color.popups.text
          }
        }
      }

      // Top Apps header + All (N) toggle
      RowLayout {
        Layout.fillWidth: true

        Text {
          textFormat: Text.PlainText
          text: strings.t("apps.title", "Top Apps")
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.DemiBold
          color: Commons.Color.popups.text
        }

        Item { Layout.fillWidth: true }

        Rectangle {
          visible: root.appsList.length > 0
          implicitWidth: allToggleText.implicitWidth + Style.space(12)
          implicitHeight: allToggleText.implicitHeight + Style.space(6)
          radius: Style.cornerRadius
          color: allToggleMouse.containsMouse
            ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)

          Text {
            id: allToggleText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.showAllApps
              ? strings.t("apps.top5", "Show Top 5") + " ▴"
              : strings.t("apps.all", "All") + " (" + root.fmtNum(root.appsList.length) + ") ▾"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: Commons.Color.accent
          }

          MouseArea {
            id: allToggleMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.showAllApps = !root.showAllApps
          }
        }
      }

      // Empty state
      Text {
        Layout.fillWidth: true
        visible: root.appsList.length === 0
        textFormat: Text.PlainText
        text: strings.t("apps.empty", "No app activity recorded today")
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: Commons.Color.muted
      }

      // Top 5 / All Apps list
      ListView {
        Layout.fillWidth: true
        visible: root.appsList.length > 0
        interactive: root.showAllApps
        implicitHeight: root.showAllApps ? Math.min(Style.space(220), contentHeight) : contentHeight
        Layout.preferredHeight: root.showAllApps ? Math.min(Style.space(220), contentHeight) : contentHeight
        clip: true
        spacing: Style.space(6)
        model: root.showAllApps ? root.appsList : root.appsList.slice(0, 5)

        delegate: ColumnLayout {
          required property var modelData
          width: ListView.view.width
          spacing: Style.space(3)

          RowLayout {
            Layout.fillWidth: true

            Text {
              Layout.fillWidth: true
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: String(modelData.name || modelData.id || "")
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: Commons.Color.popups.text
            }

            Text {
              textFormat: Text.PlainText
              text: root.formatDuration(modelData.sec)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.features: ({ "tnum": 1 })
              color: Commons.Color.muted
            }
          }

          Rectangle {
            Layout.fillWidth: true
            height: Style.space(4)
            radius: height / 2
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Rectangle {
              height: parent.height
              radius: parent.radius
              width: Math.max(Style.space(4), parent.width * ((Number(modelData.sec) || 0) / root.maxAppSec))
              color: Commons.Color.accent
            }
          }
        }
      }
    }
  }

  PopupWindow {
    id: infoPopup
    visible: root.popupOpen && root.infoOpen
    color: "transparent"
    implicitWidth: Style.space(290)
    implicitHeight: infoCard.implicitHeight

    anchor {
      window: popup
      adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
      edges: Edges.Top | Edges.Right
      gravity: Edges.Bottom | Edges.Right
      onAnchoring: {
        anchor.rect = Qt.rect(-Style.space(8), 0, popup.width + Style.space(16), 1)
      }
    }

    BorderSurface {
      id: infoCard
      width: parent.width
      implicitHeight: infoBody.implicitHeight + Style.spacing.popupPadding * 2
      color: Commons.Color.popups.background
      borderSpec: Border.localOrSurfaceSpec(
        "popups",
        "border",
        Commons.Color.popups.border,
        Commons.Color.popups.border,
        Math.max(1, Style.space(2))
      )
      radius: Style.cornerRadius

      Text {
        id: infoBody
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Style.spacing.popupPadding
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: strings.t("info.body", "Tracks active screen time via Wayland idle & appId. Excludes idle, lock, and sleep. Stored locally in SQLite3 (90 days). No window titles or keystrokes.")
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        color: Commons.Color.popups.text
      }
    }
  }
}
