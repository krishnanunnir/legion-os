import QtQuick
import qs.Commons
import qs.Commons as Commons

// Pure circular frosted-glass Material You PIN keypad for Legion OS (Android 16 style).
Item {
  id: root

  signal digit(string value)
  signal backspace()
  signal enter()

  property real maxHeight: Infinity
  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"

  // Four rows of circular keys and three gaps of 0.24 keys: 4.72 keys tall.
  readonly property int key: Math.round(Math.min(Style.space(76), (parent ? parent.width : 420) * 0.20, maxHeight / 4.72))
  readonly property int gap: Math.round(key * 0.24)
  readonly property var keys: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "back", "0", "enter"]

  implicitWidth: key * 3 + gap * 2
  implicitHeight: key * 4 + gap * 3
  width: implicitWidth
  height: implicitHeight
  opacity: enabled ? 1 : 0.5

  Grid {
    anchors.fill: parent
    columns: 3
    spacing: root.gap

    Repeater {
      model: root.keys

      delegate: Rectangle {
        id: keyCap
        required property string modelData
        readonly property bool isEnter: modelData === "enter"
        readonly property bool isBack: modelData === "back"

        width: root.key
        height: root.key
        radius: width / 2
        color: {
          if (isEnter) return tap.pressed ? Qt.darker(Commons.Color.accent, 1.15) : Commons.Color.accent
          if (tap.pressed) return Qt.rgba(0.66, 0.78, 0.98, 0.42)
          if (isBack) return Qt.rgba(1, 1, 1, 0.08)
          return Qt.rgba(1, 1, 1, 0.14)
        }
        border.width: isEnter ? 0 : 1
        border.color: tap.pressed ? Qt.rgba(0.66, 0.78, 0.98, 0.55) : Qt.rgba(1, 1, 1, 0.14)
        scale: tap.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 100 } }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: keyCap.isBack ? "󰁮" : (keyCap.isEnter ? "󰁔" : keyCap.modelData)
          color: keyCap.isEnter ? "#09162b" : "#ffffff"
          font.family: (keyCap.isBack || keyCap.isEnter) ? Style.font.family : root.uiFont
          font.weight: (keyCap.isBack || keyCap.isEnter) ? Font.Normal : Font.Light
          font.pixelSize: (keyCap.isBack || keyCap.isEnter) ? Math.round(root.key * 0.34) : Math.round(root.key * 0.40)
        }

        MouseArea {
          id: tap
          anchors.fill: parent
          enabled: root.enabled
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (keyCap.isBack) root.backspace()
            else if (keyCap.isEnter) root.enter()
            else root.digit(keyCap.modelData)
          }
        }
      }
    }
  }
}
