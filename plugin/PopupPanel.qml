import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: panel

  property var host: null
  property Item anchorItem: null

  property bool infoOpen: false
  property bool showAllApps: false

  // Weekday picked in the chart; -1 follows today.
  property int selectedDayIndex: -1

  readonly property var snapshot: host ? host.snapshot : ({})
  // The week on screen. It changes only once a fetched week has arrived, so
  // numbers and dates always belong to the same week.
  readonly property var viewData: host && host.weekViewData ? host.weekViewData : snapshot
  readonly property bool isCurrentWeek: (Number(viewData.offset) || 0) === 0
  readonly property bool hasEarlier: viewData.hasEarlier !== false
  readonly property var weekData: viewData.week && viewData.week.length === 7 ? viewData.week : []

  readonly property int selectedIdx: {
    var idx = selectedDayIndex
    if (idx < 0) {
      idx = 6
      for (var i = 0; i < weekData.length; i++) {
        if (weekData[i].isToday) idx = i
      }
    }
    while (idx > 0 && weekData[idx] && weekData[idx].isFuture) idx--
    return idx
  }
  readonly property var selectedDay: weekData[selectedIdx] || ({ sec: 0, isToday: true })

  readonly property string selectedDayLabel: selectedDay.isToday
    ? tr("day.today", "Today") : formatDate(selectedDay.date, "ddd d MMM")
  readonly property string weekLabel: isCurrentWeek ? tr("week.current", "This Week") : weekRangeLabel

  readonly property int weekTotalSec: Number(viewData.weekTotalSec) || 0
  // Averages over earlier weeks; 0 until there are any.
  readonly property int avgWeekSec: Number(viewData.avgWeekSec) || 0
  readonly property int weekAvgSec: Number(viewData.weekAvgSec) || 0
  readonly property int prevWeekTotalSec: Number(viewData.prevWeekTotalSec) || 0
  readonly property int activeDaysCount: Number(viewData.activeDays) || 0
  readonly property int elapsedDaysCount: Number(viewData.elapsedDays) || 7
  readonly property var peakDayData: viewData.peakDay || null
  readonly property int monthSec: Number(snapshot.monthSec) || 0

  // Apps of the selected day; the snapshot only carries today's.
  readonly property var appsList: selectedDay.apps || (selectedDay.isToday && snapshot.apps) || []
  readonly property var weekAppsList: viewData.apps || []
  readonly property bool isOpen: host ? host.popupOpen : false

  readonly property string weekRangeLabel: viewData.startDate && viewData.endDate
    ? formatDate(viewData.startDate, "d MMM") + " – " + formatDate(viewData.endDate, "d MMM")
    : tr("week.current", "This Week")

  onIsOpenChanged: {
    if (isOpen) selectedDayIndex = -1
    else infoOpen = false
  }

  // Details takes over from the popup, on the same week and day.
  function openDetails() {
    if (!host) return
    host.detailsOpen = true
    host.popupOpen = false
  }

  function closeDetails() {
    if (host) host.detailsOpen = false
  }

  function selectDay(index) {
    var day = weekData[index]
    if (day && !day.isFuture) selectedDayIndex = day.isToday ? -1 : index
  }

  function navigateWeek(delta) {
    if (!host) return
    selectedDayIndex = selectedIdx
    host.navigateWeek(delta)
  }

  function formatDate(isoDate, format) {
    var parts = String(isoDate || "").split("-")
    if (parts.length !== 3) return ""
    var date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
    return date.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), format)
  }

  function formatShare(sec, total) {
    var pct = total > 0 ? sec / total * 100 : 0
    return pct > 0 && pct < 1 ? "<" + fmtNum(1) + "%" : fmtNum(Math.round(pct)) + "%"
  }

  function formatPctDelta(curr, prev) {
    var c = Number(curr) || 0
    var p = Number(prev) || 0
    if (p <= 0) return ""
    var pct = Math.round(((c - p) / p) * 100)
    return (pct >= 0 ? "+" : "") + fmtNum(pct) + "%"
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
    if (totalMins === 0) return fmtNum(0) + "h"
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
    contentWidth: fittedContentWidth(Style.space(320))
    contentHeight: fittedContentHeight(cardContent.implicitHeight)

    ColumnLayout {
      id: cardContent
      width: parent.width
      spacing: Style.space(10)

      // Header: hourglass, title, info and details
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)

        Hourglass {
          Layout.alignment: Qt.AlignVCenter
          Layout.rightMargin: Style.space(2)
          color: Commons.Color.accent
          flowing: panel.isOpen
        }

        Text {
          id: titleText
          Layout.alignment: Qt.AlignVCenter
          verticalAlignment: Text.AlignVCenter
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
            onClicked: {
              panel.infoOpen = !panel.infoOpen
            }
          }
        }

        Rectangle {
          id: insightsBadge
          Layout.alignment: Qt.AlignVCenter
          implicitWidth: insightsBadgeText.implicitWidth + Style.space(12)
          height: Style.space(22)
          radius: Style.cornerRadius
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b,
            insightsBadgeMouse.containsMouse ? 0.12 : 0.06)

          Text {
            id: insightsBadgeText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "󰄨 " + panel.tr("insights.open", "Details")
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.weight: Font.Medium
            color: Commons.Color.popups.text
          }

          MouseArea {
            id: insightsBadgeMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: panel.openDetails()
          }
        }

        Item { Layout.fillWidth: true }
      }

      ScreenTimeChart {
        Layout.fillWidth: true
        view: panel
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

      AppList {
        Layout.fillWidth: true
        Layout.preferredHeight: panel.showAllApps ? Math.min(Style.space(220), implicitHeight) : implicitHeight
        view: panel
        apps: panel.showAllApps ? panel.appsList : panel.appsList.slice(0, 5)
        totalSec: Number(panel.selectedDay.sec) || 0
      }
    }
  }

  DetailsModal {
    view: panel
    shown: panel.host ? panel.host.detailsOpen : false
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
        text: panel.tr("info.body", "Tracks active screen time via Wayland idle & appId. Excludes idle, lock, and sleep. Stored locally in SQLite3. No window titles or keystrokes.")
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        color: Commons.Color.popups.text
      }
    }
  }
}
