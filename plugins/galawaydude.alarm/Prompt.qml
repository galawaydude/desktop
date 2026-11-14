import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Ui
import "Parse.js" as Parse

// "Wake me at?" prompt, styled after galawaydude.timer's Prompt.
// Summon: omarchy-shell shell summon galawaydude.alarm '{}'
// Writes through ~/.local/bin/alarm; a root path unit applies the time to alarm.timer.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property string filterText: ""
  property string fontFamily: Style.font.menuFamily

  readonly property string home: Quickshell.env("HOME")
  property string current: ""
  readonly property bool enabled: /^\d\d:\d\d$/.test(current)
  readonly property string currentTime: current.replace("#", "")
  readonly property string command: filterText.trim().toLowerCase()
  readonly property string parsed: Parse.parse(filterText) || ""

  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color border: Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Color.menu.scrim
  readonly property int cornerRadius: Style.cornerRadius
  property int contentMargin: Style.spacing.panelPadding
  property int headerHeight: Math.max(Style.space(34), Style.font.title + Style.spacing.controlPaddingY * 2)
  property int hintHeight: Style.font.bodySmall + Style.space(10)
  property int cardWidth: Math.min(Style.space(300), panel.width - Style.gapsOut * 2)
  property int cardHeight: Math.min(contentMargin * 2 + headerHeight + hintHeight, panel.height - Style.gapsOut * 2)

  readonly property string hint: {
    if (command === "") return enabled ? currentTime + " · " + Parse.describeIn(Parse.minutesUntil(currentTime)) : "off"
    if (command === "off") return "turn off"
    if (command === "on") return currentTime ? "on · " + currentTime : "?"
    if (!parsed) return "?"
    return parsed + " · " + Parse.describeIn(Parse.minutesUntil(parsed))
  }
  readonly property bool valid: command === "" || command === "off" || (command === "on" && currentTime !== "") || parsed !== ""

  FileView {
    id: confFile
    path: root.home + "/.config/alarm/time"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.current = text().trim()
    onLoadFailed: root.current = ""
  }

  function alarm(args) {
    Quickshell.execDetached([root.home + "/.local/bin/alarm"].concat(args))
  }

  function notify(title) {
    Quickshell.execDetached(["omarchy-notification-send", "-g", "󰀠", title])
  }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    if (payload.fontFamily) root.fontFamily = payload.fontFamily
    confFile.reload()
    root.opened = true
    root.filterText = ""
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "galawaydude.alarm")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function submit() {
    if (root.command === "") { root.dismiss(); return }
    if (!root.valid) return
    var c = root.command, t = root.parsed, cur = root.currentTime
    // Act first, close after: hiding the prompt unloads it, and nothing of
    // it can be called once that has happened. Closing first left the alarm
    // unset with no word of it.
    if (c === "off") { alarm(["off"]); notify("Alarm off") }
    else if (c === "on") { alarm(["on"]); notify("Alarm " + cur) }
    else { alarm(["set", t]); notify("Alarm " + t + " · " + Parse.describeIn(Parse.minutesUntil(t))) }
    root.dismiss()
  }

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-alarm"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.filterText = ""
            else root.dismiss()
            event.accepted = true
          } else if (Util.editsFilter(event, root.filterText)) {
            root.filterText = Util.editedFilter(event, root.filterText)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.submit()
            event.accepted = true
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.filterText = root.filterText + event.text
            event.accepted = true
          }
        }
      }

      Column {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset

        Item {
          width: parent.width
          height: root.headerHeight

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.filterText || "Wake me at..."
            color: root.foreground
            opacity: root.filterText ? 1 : 0.58
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideRight
          }
        }

        Text {
          width: parent.width
          height: root.hintHeight
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.hint
          color: root.valid ? root.foreground : Color.urgent
          opacity: root.command !== "" && root.valid ? 0.85 : 0.5
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
        }
      }
    }
  }
}
