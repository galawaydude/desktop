import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Stopwatch from galawaydude.timer, wired like Timer.qml: watch the state
// file, drive it over `omarchy-shell stopwatch`. Stays out while it has time
// on it (running or paused); click start/pause, right click reset.
BarIndicator {
  id: root

  property var st: ({})
  property double nowMs: Date.now()

  readonly property bool running: st.running === true
  readonly property double elapsedMs: (st.elapsedMs || 0) + (running ? nowMs - st.startAt : 0)

  function format(ms) {
    var total = Math.floor(ms / 1000)
    var h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), s = total % 60
    function pad(n) { return n < 10 ? "0" + n : "" + n }
    return h > 0 ? h + ":" + pad(m) + ":" + pad(s) : pad(m) + ":" + pad(s)
  }

  function stopwatch(cmd) {
    Quickshell.execDetached(["omarchy-shell", "-q", "stopwatch", cmd])
  }

  active: running || (st.elapsedMs || 0) > 0
  // The icon and the digits are separate: the button fits its `text` into
  // the bar's icon size, so digits put there with the icon came out a few
  // pixels tall. The digits go in the label beside it instead.
  activeText: "󱎫"
  labelText: effectiveActive && !vertical ? format(elapsedMs) : ""
  inactiveText: "󱎫"
  activeTooltipText: ""
  inactiveTooltipText: "Stopwatch"

  fixedWidth: vertical ? -1 : Style.bar.statusSlot + (labelText !== "" ? Math.ceil(digits.advanceWidth) + Style.space(4) : 0)

  TextMetrics {
    id: digits
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    text: root.labelText
  }
  fontSize: effectiveActive ? Style.font.body : Style.font.caption
  dimmed: !effectiveActive || !running

  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omarchy-stopwatch.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.st = JSON.parse(text()) } catch (e) { root.st = ({}) }
      root.nowMs = Date.now()
    }
  }

  Timer {
    interval: 250
    repeat: true
    running: root.running
    onTriggered: root.nowMs = Date.now()
  }

  onPressed: function(b) {
    if (b === Qt.RightButton) stopwatch("reset")
    else stopwatch("toggle")
  }
}
