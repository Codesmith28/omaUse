import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Every statistic for one week, centered on the screen; `view` is the PopupPanel.
OverlayWindow {
  id: modal

  required property var view
  // "day" follows the selected bar, "week" sums the whole week.
  property string appScope: "day"

  readonly property var shownApps: appScope === "week" ? view.weekAppsList : view.appsList
  readonly property var topApp: view.weekAppsList[0] || null
  readonly property var peakDay: view.peakDayData && view.peakDayData.sec > 0 ? view.peakDayData : null

  WlrLayershell.namespace: "omause-details"

  onShownChanged: {
    if (shown) {
      appScope = "day"
      keys.forceActiveFocus()
    }
  }

  component Tile: Rectangle {
    id: tile
    property string label: ""
    property string value: ""
    property string note: ""

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    implicitHeight: tileColumn.implicitHeight + Style.space(18)
    radius: Style.cornerRadius
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)

    ColumnLayout {
      id: tileColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(10)
      spacing: Style.space(2)

      Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: tile.label
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: Commons.Color.muted
      }

      Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: tile.value
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.weight: Font.DemiBold
        color: Commons.Color.popups.text
      }

      // Always takes its line, so every tile is the same height.
      Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: tile.note || " "
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: Commons.Color.muted
      }
    }
  }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Commons.Color.background, 0.6)
  }

  MouseArea {
    anchors.fill: parent
    onClicked: modal.view.closeDetails()
  }

  BorderSurface {
    id: card
    anchors.centerIn: parent
    width: Math.min(modal.width - Style.space(48), Style.space(760))
    height: Math.min(modal.height - Style.space(48), body.implicitHeight + contentTopInset + contentBottomInset)
    padding: Style.space(24)
    radius: Style.cornerRadius
    color: Commons.Color.popups.background
    borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border,
      Commons.Color.popups.border, Math.max(1, Style.space(2)))

    MouseArea { anchors.fill: parent }

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      Keys.onPressed: function(event) {
        var key = Util.readingKey(event)
        if (key === Qt.Key_Escape) modal.view.closeDetails()
        else if (key === Qt.Key_Left) modal.view.selectDay(modal.view.selectedIdx - 1)
        else if (key === Qt.Key_Right) modal.view.selectDay(modal.view.selectedIdx + 1)
        else if (key === Qt.Key_PageUp) { if (modal.view.hasEarlier) modal.view.navigateWeek(-1) }
        else if (key === Qt.Key_PageDown) { if (!modal.view.isCurrentWeek) modal.view.navigateWeek(1) }
        else return
        event.accepted = true
      }
    }

    ColumnLayout {
      id: body
      anchors.fill: parent
      anchors.topMargin: card.contentTopInset
      anchors.rightMargin: card.contentRightInset
      anchors.bottomMargin: card.contentBottomInset
      anchors.leftMargin: card.contentLeftInset
      spacing: Style.space(18)

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)

        Hourglass {
          Layout.alignment: Qt.AlignVCenter
          implicitHeight: Style.space(24)
          color: Commons.Color.accent
          flowing: modal.shown
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: modal.view.tr("title", "omaUse")
          font.family: Style.font.family
          font.pixelSize: Math.round(Style.font.heading * 1.2)
          font.weight: Font.Bold
          color: Commons.Color.popups.text
        }

        PanelActionButton {
          iconText: "✕"
          foreground: Commons.Color.popups.text
          onClicked: modal.view.closeDetails()
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Style.space(24)

        // Scrolls only when the screen is too short for it.
        Flickable {
          id: statsFlick
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredWidth: 3
          implicitHeight: stats.implicitHeight
          contentHeight: stats.implicitHeight
          interactive: contentHeight > height
          boundsBehavior: Flickable.StopAtBounds
          clip: true

          WheelScroll { flickable: statsFlick }

          ColumnLayout {
            id: stats
            width: statsFlick.width
            spacing: Style.space(18)

            ScreenTimeChart {
              Layout.fillWidth: true
              view: modal.view
              plotHeight: Style.space(190)
            }

            GridLayout {
              Layout.fillWidth: true
              columns: 3
              rowSpacing: Style.space(8)
              columnSpacing: Style.space(8)

              Tile {
                label: modal.view.tr("insights.avg", "Daily Average")
                value: modal.view.formatDuration(modal.view.weekAvgSec)
              }

              Tile {
                label: modal.view.tr("insights.peak", "Peak Day")
                value: modal.peakDay ? modal.view.formatDuration(modal.peakDay.sec) : "—"
                note: modal.peakDay ? modal.view.formatDate(modal.peakDay.date, "ddd d MMM") : ""
              }

              Tile {
                label: modal.view.tr("insights.activeDays", "Active Days")
                value: modal.view.fmtNum(modal.view.activeDaysCount) + " / " + modal.view.fmtNum(modal.view.elapsedDaysCount)
              }

              Tile {
                label: modal.view.tr("insights.wow", "vs Previous Week")
                value: modal.view.formatPctDelta(modal.view.weekTotalSec, modal.view.prevWeekTotalSec) || "—"
                note: modal.view.prevWeekTotalSec > 0
                  ? modal.view.tr("insights.prevWeek", "from %1").arg(modal.view.formatDuration(modal.view.prevWeekTotalSec))
                  : modal.view.tr("insights.noPrev", "No earlier data")
              }

              Tile {
                label: modal.view.tr("insights.topApp", "Top App")
                value: modal.topApp ? String(modal.topApp.name || modal.topApp.id) : "—"
                note: modal.topApp ? modal.view.formatDuration(modal.topApp.sec) : ""
              }

              Tile {
                label: modal.view.tr("stats.month", "This Month")
                value: modal.view.formatDuration(modal.view.monthSec)
              }
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredWidth: 2
          spacing: Style.space(14)

          RowLayout {
            Layout.fillWidth: true

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: modal.view.tr("details.apps", "Apps")
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.weight: Font.DemiBold
              color: Commons.Color.popups.text
            }

            ButtonGroup {
              focusable: false
              fontSize: Style.font.caption
              foreground: Commons.Color.popups.text
              background: "transparent"
              options: [
                { value: "day", label: modal.view.selectedDayLabel },
                { value: "week", label: modal.view.tr("details.week", "Week") }
              ]
              value: modal.appScope
              onChanged: function(scope) { modal.appScope = scope }
            }
          }

          AppList {
            Layout.fillWidth: true
            Layout.fillHeight: true
            // The left side sets the height; a long list scrolls.
            Layout.preferredHeight: 0
            view: modal.view
            apps: modal.shownApps
          }
        }
      }
    }
  }

  // Picking a day shows that day's apps.
  Connections {
    target: modal.view
    function onSelectedIdxChanged() { modal.appScope = "day" }
  }
}
