import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Timer from galawaydude.timer. Plugins can only reach their own service, so
// this reads the timer's state file and drives it over `omarchy-shell timer`.
// Hidden with the other indicators until revealed; stays out while live.
BarIndicator {
  id: root

  property var st: ({ mode: "idle" })
  property double nowMs: Date.now()
  property bool blink: false
  property real wheelAccumulator: 0

  readonly property string mode: st.mode || "idle"
  readonly property bool running: st.running === true
  readonly property bool ringing: st.ringing === true
  readonly property string icon: mode === "stopwatch" ? "󱎫" : "󰔛"
  readonly property double displayMs: mode === "countdown"
    ? (running ? Math.max(0, st.endAt - nowMs) : (st.remainingMs || 0))
    : (running ? (st.elapsedMs || 0) + (nowMs - st.startAt) : (st.elapsedMs || 0))

  function format(ms) {
    var total = mode === "stopwatch" ? Math.floor(ms / 1000) : Math.ceil(ms / 1000)
    var h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), s = total % 60
    function pad(n) { return n < 10 ? "0" + n : "" + n }
    return h > 0 ? h + ":" + pad(m) + ":" + pad(s) : pad(m) + ":" + pad(s)
  }

  function timer(args) {
    Quickshell.execDetached(["omarchy-shell", "-q", "timer"].concat(args))
  }

  active: mode !== "idle"
  // The icon and the digits are separate: the button fits its `text` into
  // the bar's icon size, so digits put there with the icon came out a few
  // pixels tall. The digits go in the label beside it instead.
  activeText: icon
  labelText: effectiveActive && !vertical ? format(displayMs) : ""
  inactiveText: "󰔛"
  activeTooltipText: st.label || ""
  inactiveTooltipText: "Timer"

  // Room for the digits once running; the stock slot only fits a glyph.
  fixedWidth: vertical ? -1 : Style.bar.statusSlot + (labelText !== "" ? Math.ceil(digits.advanceWidth) + Style.space(4) : 0)

  TextMetrics {
    id: digits
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    text: root.labelText
  }
  fontSize: effectiveActive ? Style.font.body : Style.font.caption
  dimmed: !effectiveActive || (!running && !ringing) || (ringing && blink)

  FileView {
    id: stateFile
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omarchy-timer.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.st = JSON.parse(text()) } catch (e) { root.st = { mode: "idle" } }
      root.nowMs = Date.now()
    }
  }

  Timer {
    interval: 250
    repeat: true
    running: root.running
    onTriggered: root.nowMs = Date.now()
  }

  Timer {
    interval: 500
    repeat: true
    running: root.ringing
    onTriggered: root.blink = !root.blink
    onRunningChanged: if (!running) root.blink = false
  }

  onPressed: function(b) {
    if (b === Qt.RightButton) timer(["reset"])
    else if (b === Qt.MiddleButton) Quickshell.execDetached(["omarchy-shell", "-q", "stopwatch", "toggle"])
    else if (mode === "idle") timer(["prompt"])
    else timer(["toggle"])
  }

  onWheelMoved: function(delta) {
    if (mode !== "countdown") return
    wheelAccumulator += delta
    var steps = wheelAccumulator > 0 ? Math.floor(wheelAccumulator / 120) : Math.ceil(wheelAccumulator / 120)
    if (steps === 0) return
    wheelAccumulator -= steps * 120
    timer(["add", String(steps)])
  }
}
