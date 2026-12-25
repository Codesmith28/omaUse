import QtQuick
import QtQuick.Shapes
import qs.Commons

// Hourglass drawn from curves. While flowing it turns over, runs through and
// turns again; at rest the sand lies in the lower bulb. A full lower bulb turned over
// is a full upper one, so the reset after the flip cannot be seen.
Item {
  id: glass

  property color color
  property bool flowing: false
  readonly property bool turning: flowing && !Style.reduceMotion
  // How far the sand still has to fall: 1 is all above, 0 all below.
  property real level: 0

  readonly property real stroke: Math.max(1.1, width * 0.085)
  readonly property real cx: width / 2
  readonly property real cy: height / 2
  readonly property real capY: stroke / 2
  readonly property real bulb: cy - capY
  readonly property real capHalf: width * 0.36
  readonly property real neckHalf: Math.max(1.5, width * 0.14)

  implicitHeight: Style.space(20)
  implicitWidth: implicitHeight * 0.8

  // Moves the sand half a pixel at a time instead of on every frame: a running
  // animation redraws the whole bar at the display's rate, a timer does not.
  Timer {
    interval: 3200 / Math.ceil(glass.bulb * 2)
    repeat: true
    running: glass.turning && !turn.running
    onTriggered: {
      if (glass.level > 0) glass.level = Math.max(0, glass.level - 1 / Math.ceil(glass.bulb * 2))
      else turn.start()
    }
  }

  NumberAnimation {
    id: turn
    target: spin
    property: "angle"
    from: 0
    to: 180
    duration: 700
    easing.type: Easing.InOutCubic
    onFinished: {
      spin.angle = 0
      glass.level = 1
    }
  }

  onTurningChanged: {
    if (turning) return
    turn.stop()
    spin.angle = 0
    level = 0
  }

  // The bulbs' silhouette, filled as glass or as sand.
  component Bulbs: Shape {
    id: bulbs
    property color fill: "transparent"
    property color line: "transparent"

    width: glass.width
    height: glass.height
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: bulbs.line.a > 0 ? glass.stroke : -1
      strokeColor: bulbs.line
      fillColor: bulbs.fill
      joinStyle: ShapePath.RoundJoin
      startX: glass.cx - glass.capHalf
      startY: glass.capY
      PathCubic {
        control1X: glass.cx - glass.capHalf; control1Y: glass.capY + glass.bulb * 0.6
        control2X: glass.cx - glass.neckHalf; control2Y: glass.cy - glass.bulb * 0.4
        x: glass.cx - glass.neckHalf; y: glass.cy
      }
      PathCubic {
        control1X: glass.cx - glass.neckHalf; control1Y: glass.cy + glass.bulb * 0.4
        control2X: glass.cx - glass.capHalf; control2Y: glass.height - glass.capY - glass.bulb * 0.6
        x: glass.cx - glass.capHalf; y: glass.height - glass.capY
      }
      PathLine { x: glass.cx + glass.capHalf; y: glass.height - glass.capY }
      PathCubic {
        control1X: glass.cx + glass.capHalf; control1Y: glass.height - glass.capY - glass.bulb * 0.6
        control2X: glass.cx + glass.neckHalf; control2Y: glass.cy + glass.bulb * 0.4
        x: glass.cx + glass.neckHalf; y: glass.cy
      }
      PathCubic {
        control1X: glass.cx + glass.neckHalf; control1Y: glass.cy - glass.bulb * 0.4
        control2X: glass.cx + glass.capHalf; control2Y: glass.capY + glass.bulb * 0.6
        x: glass.cx + glass.capHalf; y: glass.capY
      }
      PathLine { x: glass.cx - glass.capHalf; y: glass.capY }
    }
  }

  Item {
    id: body
    width: glass.width
    height: glass.height
    // Not `rotation`: the bar refits an icon whenever that changes, so it would wobble.
    transform: Rotation { id: spin; origin.x: glass.cx; origin.y: glass.cy }

    // Upper sand, from its falling surface to the neck
    Item {
      clip: true
      y: glass.cy - height
      width: glass.width
      height: glass.bulb * glass.level
      Bulbs { y: -parent.y; fill: glass.color; opacity: 0.75 }
    }

    // Lower sand, from its rising surface to the base
    Item {
      clip: true
      y: glass.cy + glass.bulb * glass.level
      width: glass.width
      height: glass.height - y
      Bulbs { y: -parent.y; fill: glass.color; opacity: 0.75 }
    }

    Rectangle {
      x: glass.cx - width / 2
      y: glass.cy
      width: glass.neckHalf
      height: glass.bulb * glass.level
      color: glass.color
      opacity: glass.level > 0 && !turn.running ? 0.75 : 0
    }

    Bulbs { line: glass.color; fill: Qt.rgba(glass.color.r, glass.color.g, glass.color.b, 0.1) }

    // Caps, a little wider than the bulbs
    Repeater {
      model: [0, glass.height - glass.stroke]
      Rectangle {
        required property real modelData
        x: glass.width * 0.04
        y: modelData
        width: glass.width * 0.92
        height: glass.stroke
        radius: height / 2
        color: glass.color
      }
    }
  }
}
