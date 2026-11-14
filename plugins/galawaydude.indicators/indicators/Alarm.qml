import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Daily wake alarm. Reads ~/.config/alarm/time ("HH:MM", "#HH:MM" when off).
// Click to set the time, right click to turn on/off.
BarIndicator {
  id: root

  readonly property string home: Quickshell.env("HOME")
  property string current: ""
  readonly property bool on: /^\d\d:\d\d$/.test(current)
  readonly property string time: current.replace("#", "")

  active: on
  // The icon and the digits are separate: the button fits its `text` into
  // the bar's icon size, so digits put there with the icon came out a few
  // pixels tall. The digits go in the label beside it instead.
  activeText: "󰀠"
  labelText: effectiveActive && !vertical ? time : ""
  inactiveText: "󰀠"
  activeTooltipText: "Alarm " + time
  inactiveTooltipText: "Alarm"

  fixedWidth: vertical ? -1 : Style.bar.statusSlot + (labelText !== "" ? Math.ceil(digits.advanceWidth) + Style.space(4) : 0)

  TextMetrics {
    id: digits
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    text: root.labelText
  }
  fontSize: effectiveActive ? Style.font.body : Style.font.caption

  FileView {
    path: root.home + "/.config/alarm/time"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.current = text().trim()
    onLoadFailed: root.current = ""
  }

  onPressed: function(b) {
    if (b === Qt.RightButton && root.time)
      Quickshell.execDetached([root.home + "/.local/bin/alarm", root.on ? "off" : "on"])
    else
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "galawaydude.alarm", "{}"])
  }
}
