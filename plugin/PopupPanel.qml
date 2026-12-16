import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Spline.js" as Spline

Item {
  id: panel

  property var host: null
  property Item anchorItem: null

  property bool infoOpen: false
  property bool showAllApps: false
  property real sandProgress: 0.0

  property int hoveredDayIndex: -1
  property int selectedDayIndex: -1

  readonly property var snapshot: host ? host.snapshot : ({})
  readonly property int todaySec: host ? host.todaySec : 0
  readonly property int weekTotalSec: Number(snapshot.weekTotalSec) || 0
  readonly property int monthSec: Number(snapshot.monthSec) || 0
  readonly property var appsList: snapshot.apps && snapshot.apps.length ? snapshot.apps : []
  readonly property int maxAppSec: appsList.length > 0 ? Math.max(1, Number(appsList[0].sec) || 1) : 1
  readonly property bool isOpen: host ? host.popupOpen : false

  onIsOpenChanged: {
    if (!isOpen) {
      infoOpen = false
    }
  }

  function tr(key, fallback) {
    return host ? host.tr(key, fallback) : fallback
  }

  function fmtNum(n, decimals) {
    return host ? host.fmtNum(n, decimals) : String(n)
  }

  function formatDuration(sec) {
    return host ? host.formatDuration(sec) : "0m"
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
      "mo": tr("days.mo", "Mo"),
      "tu": tr("days.tu", "Tu"),
      "we": tr("days.we", "We"),
      "th": tr("days.th", "Th"),
      "fr": tr("days.fr", "Fr"),
      "sa": tr("days.sa", "Sa"),
      "su": tr("days.su", "Su")
    }
    return map[k] || String(raw || "")
  }

  PopupCard {
    id: popup
    open: panel.isOpen
    anchorItem: panel.anchorItem
    bar: panel.host ? panel.host.bar : null
    owner: panel.host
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

        Item {
          id: hourglassIcon
          Layout.alignment: Qt.AlignVCenter
          implicitWidth: Style.font.heading + Style.space(2)
          implicitHeight: Style.font.heading + Style.space(2)
          transformOrigin: Item.Center

          readonly property real w: width
          readonly property real h: height
          readonly property real cx: w * 0.5
          readonly property real cy: h * 0.5
          readonly property real topY: h * 0.11
          readonly property real botY: h * 0.89
          readonly property real halfBulb: (cy - topY)
          readonly property real topLevel: 1.0 - panel.sandProgress
          readonly property real botLevel: panel.sandProgress

          Shape {
            anchors.fill: parent
            antialiasing: true

            // Top bulb sand (draining down into neck)
            ShapePath {
              strokeWidth: 0
              strokeColor: "transparent"
              fillColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.9)
              startX: hourglassIcon.cx - (hourglassIcon.w * 0.21) * hourglassIcon.topLevel
              startY: hourglassIcon.cy - hourglassIcon.halfBulb * hourglassIcon.topLevel * 0.82
              PathLine {
                x: hourglassIcon.cx + (hourglassIcon.w * 0.21) * hourglassIcon.topLevel
                y: hourglassIcon.cy - hourglassIcon.halfBulb * hourglassIcon.topLevel * 0.82
              }
              PathLine { x: hourglassIcon.cx; y: hourglassIcon.cy }
            }

            // Bottom bulb sand (filling upward with soft center peak)
            ShapePath {
              strokeWidth: 0
              strokeColor: "transparent"
              fillColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.9)
              startX: hourglassIcon.w * 0.28
              startY: hourglassIcon.botY - 1.0
              PathLine { x: hourglassIcon.w * 0.72; y: hourglassIcon.botY - 1.0 }
              PathLine {
                x: hourglassIcon.cx + (hourglassIcon.w * 0.22) * (1.0 - hourglassIcon.botLevel * 0.55)
                y: (hourglassIcon.botY - 1.0) - hourglassIcon.halfBulb * hourglassIcon.botLevel * 0.75
              }
              PathLine {
                x: hourglassIcon.cx
                y: (hourglassIcon.botY - 1.0) - hourglassIcon.halfBulb * hourglassIcon.botLevel * 0.88
              }
              PathLine {
                x: hourglassIcon.cx - (hourglassIcon.w * 0.22) * (1.0 - hourglassIcon.botLevel * 0.55)
                y: (hourglassIcon.botY - 1.0) - hourglassIcon.halfBulb * hourglassIcon.botLevel * 0.75
              }
            }

            // Falling center stream
            ShapePath {
              strokeWidth: (panel.sandProgress > 0.02 && panel.sandProgress < 0.96) ? 1.1 : 0
              strokeColor: (panel.sandProgress > 0.02 && panel.sandProgress < 0.96) ? Commons.Color.accent : "transparent"
              fillColor: "transparent"
              startX: hourglassIcon.cx
              startY: hourglassIcon.cy
              PathLine {
                x: hourglassIcon.cx
                y: (hourglassIcon.botY - 1.0) - hourglassIcon.halfBulb * hourglassIcon.botLevel * 0.85
              }
            }

            // Curved glass silhouette (left wall)
            ShapePath {
              strokeWidth: 1.7
              strokeColor: Commons.Color.accent
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              joinStyle: ShapePath.RoundJoin
              startX: hourglassIcon.w * 0.24
              startY: hourglassIcon.topY
              PathCubic {
                control1X: hourglassIcon.w * 0.24
                control1Y: hourglassIcon.topY + hourglassIcon.halfBulb * 0.45
                control2X: hourglassIcon.cx - hourglassIcon.w * 0.08
                control2Y: hourglassIcon.cy - hourglassIcon.halfBulb * 0.20
                x: hourglassIcon.cx - hourglassIcon.w * 0.04
                y: hourglassIcon.cy
              }
              PathCubic {
                control1X: hourglassIcon.cx - hourglassIcon.w * 0.08
                control1Y: hourglassIcon.cy + hourglassIcon.halfBulb * 0.20
                control2X: hourglassIcon.w * 0.24
                control2Y: hourglassIcon.botY - hourglassIcon.halfBulb * 0.45
                x: hourglassIcon.w * 0.24
                y: hourglassIcon.botY
              }
            }

            // Curved glass silhouette (right wall)
            ShapePath {
              strokeWidth: 1.7
              strokeColor: Commons.Color.accent
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              joinStyle: ShapePath.RoundJoin
              startX: hourglassIcon.w * 0.76
              startY: hourglassIcon.topY
              PathCubic {
                control1X: hourglassIcon.w * 0.76
                control1Y: hourglassIcon.topY + hourglassIcon.halfBulb * 0.45
                control2X: hourglassIcon.cx + hourglassIcon.w * 0.08
                control2Y: hourglassIcon.cy - hourglassIcon.halfBulb * 0.20
                x: hourglassIcon.cx + hourglassIcon.w * 0.04
                y: hourglassIcon.cy
              }
              PathCubic {
                control1X: hourglassIcon.cx + hourglassIcon.w * 0.08
                control1Y: hourglassIcon.cy + hourglassIcon.halfBulb * 0.20
                control2X: hourglassIcon.w * 0.76
                control2Y: hourglassIcon.botY - hourglassIcon.halfBulb * 0.45
                x: hourglassIcon.w * 0.76
                y: hourglassIcon.botY
              }
            }

            // Top & bottom rounded caps
            ShapePath {
              strokeWidth: 2.2
              strokeColor: Commons.Color.accent
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              startX: hourglassIcon.w * 0.14
              startY: hourglassIcon.topY
              PathLine { x: hourglassIcon.w * 0.86; y: hourglassIcon.topY }
            }

            ShapePath {
              strokeWidth: 2.2
              strokeColor: Commons.Color.accent
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              startX: hourglassIcon.w * 0.14
              startY: hourglassIcon.botY
              PathLine { x: hourglassIcon.w * 0.86; y: hourglassIcon.botY }
            }
          }

          SequentialAnimation {
            running: panel.isOpen && Style.duration(1) > 0
            loops: Animation.Infinite
            onRunningChanged: {
              if (!running) {
                hourglassIcon.rotation = 0
                panel.sandProgress = 0
              }
            }

            NumberAnimation {
              target: panel
              property: "sandProgress"
              from: 0
              to: 1
              duration: 2800
              easing.type: Easing.Linear
            }
            PauseAnimation { duration: 400 }
            NumberAnimation {
              target: hourglassIcon
              property: "rotation"
              from: 0
              to: 180
              duration: Style.duration(700)
              easing.type: Easing.InOutCubic
            }
            ScriptAction {
              script: {
                hourglassIcon.rotation = 0
                panel.sandProgress = 0
              }
            }
            PauseAnimation { duration: 350 }
          }
        }

        Text {
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: panel.tr("title", "omaUse")
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.weight: Font.DemiBold
          color: Commons.Color.popups.text
        }

        Rectangle {
          id: infoBadge
          Layout.alignment: Qt.AlignVCenter
          width: Style.space(22)
          height: Style.space(22)
          radius: width / 2
          color: panel.infoOpen
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            : (infoMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1) : "transparent")

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "󰋼"
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            color: panel.infoOpen ? Commons.Color.accent : Commons.Color.muted
          }

          MouseArea {
            id: infoMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: panel.infoOpen = !panel.infoOpen
          }
        }

        Item { Layout.fillWidth: true }

        Text {
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: panel.formatDuration(panel.todaySec)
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
            { label: panel.tr("stats.week", "This Week"), val: panel.formatDuration(panel.weekTotalSec) },
            { label: panel.tr("stats.month", "This Month"), val: panel.formatDuration(panel.monthSec) }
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
          var w = panel.snapshot.week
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
          text: panel.formatScale(chartContainer.maxSec)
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
          text: panel.formatScale(chartContainer.maxSec / 2)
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

            readonly property bool isHighlighted: !modelData.isFuture && (panel.hoveredDayIndex === index || panel.selectedDayIndex === index)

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
              text: panel.dayLabel(modelData.label)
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
              onEntered: panel.hoveredDayIndex = index
              onExited: if (panel.hoveredDayIndex === index) panel.hoveredDayIndex = -1
              onClicked: panel.selectedDayIndex = (panel.selectedDayIndex === index ? -1 : index)
            }
          }
        }

        // Hover / selected day tooltip
        Rectangle {
          visible: panel.hoveredDayIndex >= 0 || panel.selectedDayIndex >= 0
          readonly property int activeIdx: panel.hoveredDayIndex >= 0 ? panel.hoveredDayIndex : panel.selectedDayIndex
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
            text: parent.pt ? (panel.dayLabel(parent.pt.label) + ": " + panel.formatDuration(parent.pt.sec)) : ""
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
          text: panel.tr("apps.title", "Top Apps")
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.weight: Font.DemiBold
          color: Commons.Color.popups.text
        }

        Item { Layout.fillWidth: true }

        Rectangle {
          visible: panel.appsList.length > 0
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
            text: panel.showAllApps
              ? panel.tr("apps.top5", "Show Top 5") + " ▴"
              : panel.tr("apps.all", "All") + " (" + panel.fmtNum(panel.appsList.length) + ") ▾"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: Commons.Color.accent
          }

          MouseArea {
            id: allToggleMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: panel.showAllApps = !panel.showAllApps
          }
        }
      }

      // Empty state
      Text {
        Layout.fillWidth: true
        visible: panel.appsList.length === 0
        textFormat: Text.PlainText
        text: panel.tr("apps.empty", "No app activity recorded today")
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: Commons.Color.muted
      }

      // Top 5 / All Apps list
      ListView {
        Layout.fillWidth: true
        visible: panel.appsList.length > 0
        interactive: panel.showAllApps
        implicitHeight: panel.showAllApps ? Math.min(Style.space(220), contentHeight) : contentHeight
        Layout.preferredHeight: panel.showAllApps ? Math.min(Style.space(220), contentHeight) : contentHeight
        clip: true
        spacing: Style.space(6)
        model: panel.showAllApps ? panel.appsList : panel.appsList.slice(0, 5)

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
              text: panel.formatDuration(modelData.sec)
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
              width: Math.max(Style.space(4), parent.width * ((Number(modelData.sec) || 0) / panel.maxAppSec))
              color: Commons.Color.accent
            }
          }
        }
      }
    }
  }

  PopupWindow {
    id: infoPopup
    visible: panel.isOpen && panel.infoOpen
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
        text: panel.tr("info.body", "Tracks active screen time via Wayland idle & appId. Excludes idle, lock, and sleep. Stored locally in SQLite3 (90 days). No window titles or keystrokes.")
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        color: Commons.Color.popups.text
      }
    }
  }
}
