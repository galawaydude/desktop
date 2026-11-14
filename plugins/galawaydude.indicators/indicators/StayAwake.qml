import QtQuick
import Quickshell.Io
import qs.Ui

// StayAwake, driven by Omarchy's own commands. A plugin's copy of the indicators
// cannot reach the shell's services, so the state is read with a command and
// changed with one, and every copy of the indicator (bar, control centre) is
// told to read it again afterwards.
BarIndicator {
  id: root

  property bool on: false

  active: on
  activeText: "󰅶"
  inactiveText: "󰅶"
  activeTooltipText: "Allow Idle Lock & Screensaver"
  inactiveTooltipText: "Stay Awake"

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function toggle() {
    if (!toggleProc.running) toggleProc.running = true
  }

  Component.onCompleted: refresh()
  onPressed: function() { root.toggle() }

  Connections {
    target: root.indicatorHost
    ignoreUnknownSignals: true
    function onRefreshRequested() { root.refresh() }
  }

  Process {
    id: statusProc
    command: ["omarchy-toggle-idle", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        var out = String(text || "").trim()
        try { root.on = JSON.parse(out).enabled === true } catch (e) {}
      }
    }
  }

  Process {
    id: toggleProc
    command: ["bash", "-c", "omarchy-toggle-idle toggle >/dev/null 2>&1; omarchy-shell -q omarchy.indicators refresh"]
    onExited: root.refresh()
  }
}
