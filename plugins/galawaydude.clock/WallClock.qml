import QtQuick
import "Model.js" as Model

// Stands in for Quickshell's SystemClock, which schedules its next tick from
// local wall time. In the hour repeated when daylight saving ends, that target
// resolves to the first pass through the hour, so the delay comes out negative,
// QTimer rearms at 1 ms with a warning, and the log floods for the whole hour.
// Epoch milliseconds never repeat, so every delay here stays within one step.
Timer {
  id: root

  // Milliseconds between ticks: 1000 to show seconds, 60000 for minutes.
  property int step: 60000
  property date date: new Date()
  // Epoch ms the pending tick is meant to land on.
  property real dueAt: 0

  function arm() {
    var now = Date.now()
    interval = Model.msUntilNextTick(now, step)
    dueAt = now + interval
    restart()
  }

  function tick() {
    date = new Date()
    arm()
  }

  onStepChanged: arm()
  onTriggered: tick()
  Component.onCompleted: arm()

  // QTimer runs on the monotonic clock, which stops during suspend, so after
  // resume the pending tick would still be up to a full step away. Check the
  // wall clock every couple of seconds and tick at once if the due time has
  // already passed (resume, NTP step, manual clock change).
  property Timer watchdog: Timer {
    interval: 2000
    repeat: true
    running: root.step > 2000
    onTriggered: if (Date.now() >= root.dueAt || Date.now() < root.dueAt - root.step) root.tick()
  }
}
