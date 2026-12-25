import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Selected day and week totals over a bar per day, with week arrows.
// Shared by the popup and the details window; `view` is the PopupPanel.
ColumnLayout {
  id: chart

  required property var view
  property int plotHeight: Style.space(110)

  spacing: Style.space(10)

  component Stat: ColumnLayout {
    id: stat
    property string label: ""
    property int sec: 0
    property string averageLabel: ""
    property int averageSec: 0

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.alignment: Qt.AlignTop
    spacing: Style.space(1)

    Text {
      Layout.fillWidth: true
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: stat.label
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.weight: Font.DemiBold
      color: Commons.Color.popups.text
    }

    // Large digits with small units.
    Text {
      textFormat: Text.RichText
      text: chart.view.formatDuration(stat.sec).replace("<", "&lt;")
        .replace(/[hm]/g, '<span style="font-size:' + Style.font.body + 'px; font-weight:400">$&</span>')
      font.family: Style.font.family
      font.pixelSize: Math.round(Style.font.heading * 1.45)
      font.weight: Font.Bold
      color: Commons.Color.popups.text
    }

    Text {
      Layout.fillWidth: true
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: stat.averageSec > 0 ? stat.averageLabel + " " + chart.view.formatDuration(stat.averageSec) : " "
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      color: Commons.Color.muted
    }
  }

  component NavButton: Rectangle {
    id: nav
    property string glyph: ""
    signal clicked()

    implicitWidth: Style.space(28)
    implicitHeight: implicitWidth
    radius: width / 2
    opacity: enabled ? 1.0 : 0.35
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b,
      navMouse.containsMouse ? 0.14 : 0.06)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: nav.glyph
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      color: Commons.Color.popups.text
    }

    MouseArea {
      id: navMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: nav.clicked()
    }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(12)

    Stat {
      label: chart.view.selectedDayLabel
      sec: Number(chart.view.selectedDay.sec) || 0
      averageLabel: chart.view.tr("average.day", "Average %1").arg(chart.view.formatDate(chart.view.selectedDay.date, "dddd"))
      averageSec: Number(chart.view.selectedDay.avgSec) || 0
    }

    Stat {
      label: chart.view.weekLabel
      sec: chart.view.weekTotalSec
      averageLabel: chart.view.tr("average.week", "Average Week")
      averageSec: chart.view.avgWeekSec
    }
  }

  Item {
    id: plot
    Layout.fillWidth: true
    implicitHeight: chart.plotHeight + topPad + labelRoom

    readonly property real topPad: Style.space(8)
    readonly property real labelRoom: Style.space(24)
    readonly property real scaleRoom: Style.space(32)

    readonly property int peakSec: {
      var peak = 3600
      for (var i = 0; i < chart.view.weekData.length; i++) {
        peak = Math.max(peak, Number(chart.view.weekData[i].sec) || 0)
      }
      return peak
    }
    // The finest step that needs at most four grid lines, up to 4h.
    readonly property int step: {
      var steps = [900, 1800, 3600, 7200, 10800]
      for (var i = 0; i < steps.length; i++) {
        if (peakSec <= steps[i] * 4) return steps[i]
      }
      return 14400
    }
    readonly property int lineCount: Math.ceil(peakSec / step)
    readonly property int maxSec: step * lineCount

    Repeater {
      model: plot.lineCount + 1

      delegate: Item {
        required property int index
        y: plot.topPad + chart.plotHeight * (1 - index / plot.lineCount)
        width: plot.width

        Rectangle {
          anchors.left: parent.left
          width: plot.width - plot.scaleRoom
          height: 1
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.top
          textFormat: Text.PlainText
          text: chart.view.formatScale(plot.step * parent.index)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          color: Commons.Color.muted
        }
      }
    }

    Row {
      id: columns
      anchors.left: parent.left
      width: plot.width - plot.scaleRoom
      height: plot.height

      Repeater {
        model: chart.view.weekData

        delegate: Item {
          id: day
          required property int index
          required property var modelData
          readonly property bool isSelected: chart.view.selectedIdx === index
          readonly property int sec: Number(modelData.sec) || 0

          width: columns.width / 7
          height: columns.height

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.96
            height: parent.height
            radius: Style.space(6)
            visible: dayMouse.containsMouse
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.07)
          }

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: plot.topPad + chart.plotHeight - height
            width: parent.width * 0.8
            height: day.sec > 0 ? Math.max(2, chart.plotHeight * day.sec / plot.maxSec) : 0
            radius: Math.min(Style.space(4), height / 2)
            color: Commons.Color.accent
            opacity: day.isSelected ? 1.0 : 0.5
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.space(3)
            textFormat: Text.PlainText
            text: chart.view.dayLabel(day.modelData.label)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.weight: day.isSelected ? Font.Bold : Font.Normal
            color: Commons.Color.popups.text
            opacity: day.modelData.isFuture ? 0.4 : 1.0
          }

          MouseArea {
            id: dayMouse
            anchors.fill: parent
            enabled: !day.modelData.isFuture
            hoverEnabled: enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: chart.view.selectDay(day.index)
          }

          PanelToolTip {
            visible: dayMouse.containsMouse
            text: chart.view.formatDate(day.modelData.date, "ddd d MMM") + " · " + chart.view.formatDuration(day.sec)
          }
        }
      }
    }

    Shape {
      anchors.left: parent.left
      visible: chart.view.weekAvgSec > 0
      y: Math.round(plot.topPad + chart.plotHeight * (1 - chart.view.weekAvgSec / plot.maxSec))
      width: columns.width
      height: 1

      ShapePath {
        strokeWidth: 1.5
        strokeColor: Commons.Color.popups.text
        strokeStyle: ShapePath.DashLine
        dashPattern: [4, 3]
        fillColor: "transparent"
        PathLine { x: columns.width; y: 0 }
      }
      opacity: 0.6
    }
  }

  Item {
    Layout.fillWidth: true
    implicitHeight: arrows.implicitHeight

    Text {
      anchors.left: parent.left
      anchors.right: arrows.left
      anchors.verticalCenter: parent.verticalCenter
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: "╌╌ " + chart.view.tr("average.line", "Avg") + " " + chart.view.formatDuration(chart.view.weekAvgSec)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      color: Commons.Color.muted
    }

    RowLayout {
      id: arrows
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(8)

      NavButton {
        glyph: Commons.I18n.rightToLeft ? "›" : "‹"
        enabled: chart.view.hasEarlier
        onClicked: chart.view.navigateWeek(-1)
      }

      NavButton {
        glyph: Commons.I18n.rightToLeft ? "‹" : "›"
        enabled: !chart.view.isCurrentWeek
        onClicked: chart.view.navigateWeek(1)
      }
    }
  }
}
