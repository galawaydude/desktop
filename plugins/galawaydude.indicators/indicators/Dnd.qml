import QtQuick
import Quickshell.Io
import qs.Ui

// Dnd, driven by Omarchy's own commands. A plugin's copy of the indicators
// cannot reach the shell's services, so the state is read with a command and
// changed with one, and every copy of the indicator (bar, control centre) is
// told to read it again afterwards.
BarIndicator {
  id: root

  property bool on: false

  active: on
  activeText: "󰂛"
  inactiveText: "󰂛"
  activeTooltipText: "Allow Notifications"
  inactiveTooltipText: "Silence Notifications"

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
    command: ["omarchy-shell", "notifications", "isDnd"]
    stdout: StdioCollector {
      onStreamFinished: {
        var out = String(text || "").trim()
        if (out === "on" || out === "off") root.on = out === "on"
      }
    }
  }

  Process {
    id: toggleProc
    command: ["bash", "-c", "omarchy-shell notifications toggleDnd >/dev/null 2>&1; omarchy-shell -q omarchy.indicators refresh"]
    onExited: root.refresh()
  }
}
