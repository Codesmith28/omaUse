import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Apps by time used, each with its share of the total; `view` is the PopupPanel.
ListView {
  id: list

  required property var view
  property var apps: []
  // Shares are of this list unless a longer one was cut to make it.
  property int totalSec: {
    var total = 0
    for (var i = 0; i < apps.length; i++) total += Number(apps[i].sec) || 0
    return total
  }
  readonly property int maxSec: apps.length > 0 ? Math.max(1, Number(apps[0].sec) || 1) : 1

  implicitHeight: Math.max(contentHeight, emptyText.visible ? emptyText.implicitHeight : 0)
  interactive: contentHeight > height
  boundsBehavior: Flickable.StopAtBounds
  clip: true
  spacing: Style.space(8)
  model: apps

  WheelScroll { flickable: list }

  Text {
    id: emptyText
    visible: list.apps.length === 0
    textFormat: Text.PlainText
    text: list.view.tr("apps.empty", "No app activity recorded")
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    color: Commons.Color.muted
  }

  delegate: ColumnLayout {
    id: row
    required property var modelData
    readonly property int sec: Number(modelData.sec) || 0
    width: ListView.view.width
    spacing: Style.space(4)

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: String(row.modelData.name || row.modelData.id || "")
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        color: Commons.Color.popups.text
      }

      Text {
        textFormat: Text.PlainText
        text: list.view.formatShare(row.sec, list.totalSec)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.features: ({ "tnum": 1 })
        color: Commons.Color.muted
      }

      Text {
        Layout.minimumWidth: Style.space(52)
        horizontalAlignment: Text.AlignRight
        textFormat: Text.PlainText
        text: list.view.formatDuration(row.sec)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: ({ "tnum": 1 })
        color: Commons.Color.popups.text
      }
    }

    Rectangle {
      Layout.fillWidth: true
      implicitHeight: Style.space(4)
      radius: height / 2
      color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

      Rectangle {
        anchors.left: parent.left
        height: parent.height
        radius: parent.radius
        width: Math.max(Style.space(4), parent.width * row.sec / list.maxSec)
        color: Commons.Color.accent
      }
    }
  }
}
