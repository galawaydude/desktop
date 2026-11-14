import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The centre of the bar as a floating island.
//
// Two jobs in one widget:
//
//   1. The pill. Everything in the middle of the bar (centerBegin, center,
//      centerEnd) keeps being its own widget, exactly as before; this only
//      paints one rounded shape behind the whole group, so the group reads as
//      a single island on a clear bar. The shape follows the group as it
//      grows, so the indicators sliding out on hover stretch it.
//
//   2. Now playing. A small cover and a few moving bars while something
//      plays, nothing at all otherwise. A click opens the control centre.
//
// Place it last in centerEnd. The look is after pocket-dots' notch
// (https://github.com/diegoMalagrida/pocket-dots); none of its code is here.
BarWidget {
  id: root
  moduleName: "galawaydude.island"

  // ------------------------------------------------------------- settings
  // Gap between the pill and the bar's edges, and how far the pill reaches
  // past the first and last widget of the group.
  readonly property int inset: Math.max(0, Number(setting("inset", 2)))
  readonly property int pad: Math.max(0, Number(setting("padding", 10)))
  // Keep the island as a whole in the middle of the bar, so it grows both
  // ways when something slides out of it. Off, the clock stays put and the
  // island grows away from it instead.
  readonly property bool centred: setting("centred", true) === true
  // The same pill behind the left and right ends of the bar. On a clear bar
  // their icons sit straight on the wallpaper, and a red icon on a red
  // wallpaper is not there at all; on a pill every state colour reads.
  readonly property bool sidePills: setting("sidePills", true) !== false

  // ---------------------------------------------------------------- media
  // Only media that has actually been heard counts (MediaSource.qml).
  MediaSource { id: media }
  readonly property var activePlayer: media.player
  readonly property bool hasMedia: media.hasMedia
  readonly property bool isPlaying: media.isPlaying
  readonly property string title: activePlayer ? (activePlayer.trackTitle || "") : ""
  readonly property string artist: activePlayer ? (activePlayer.trackArtist || "") : ""
  readonly property string artUrl: activePlayer && activePlayer.trackArtUrl ? activePlayer.trackArtUrl : ""

  readonly property string analyserConfig: Qt.resolvedUrl("cava.conf").toString().replace(/^file:\/\//, "")

  readonly property color foreground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // The controls live in the control centre the indicators widget owns.
  function openControls() {
    Quickshell.execDetached(["omarchy-shell", "-q", "galawaydude.controls", "toggle"])
  }

  function playPause() { if (activePlayer && activePlayer.canTogglePlaying) activePlayer.togglePlaying() }
  function next() { if (activePlayer && activePlayer.canGoNext) activePlayer.next() }
  function previous() { if (activePlayer && activePlayer.canGoPrevious) activePlayer.previous() }

  implicitWidth: hasMedia && !vertical ? face.implicitWidth + Style.space(12) : 0
  implicitHeight: barSize
  clip: true

  // The media face slides in and out, and the pill stretches with it.
  Behavior on implicitWidth {
    NumberAnimation {
      duration: Style.duration(root.hasMedia ? 320 : 240)
      easing.type: Easing.Bezier
      easing.bezierCurve: [0.2, 0.8, 0.2, 1.0, 1.0, 1.0]
    }
  }

  // ----------------------------------------------------------------- pill
  // The item that lays out the centre of the bar: the nearest ancestor that
  // has the three centre lists as its children. Found by its shape rather
  // than by name, and if a future bar no longer has it the pill simply is
  // not drawn; the widgets themselves are untouched either way.
  property Item sections: null
  property var watched: []

  function findSections() {
    for (var w = 0; w < watched.length; w++) {
      try { watched[w].parentChanged.disconnect(root.scheduleFind) } catch (e) {}
    }
    var chain = []
    var found = null
    var p = root
    for (var i = 0; p && i < 16; i++) {
      chain.push(p)
      if (p !== root && p.boxStart !== undefined && p.besideRight !== undefined) { found = p; break }
      p = p.parent
    }
    // The widget is lent from slot to slot as the layout changes, which
    // reparents an ancestor, not the widget: watch the whole way up.
    for (var c = 0; c < chain.length; c++) chain[c].parentChanged.connect(root.scheduleFind)
    watched = chain
    if (sections !== found) releaseSections()
    sections = found
    findSides(found)
    if (found) {
      try { found.transform = [centring] } catch (e) {}
    }
    if (!found && retries < 20) { retries += 1; retryTimer.restart() }
    else if (found) retries = 0
  }
  property bool alive: true
  function scheduleFind() { if (root.alive) Qt.callLater(function() { if (root.alive) root.findSections() }) }
  // The bar's left and right lists are a couple of levels up from the centre
  // sections, as children of the item the whole bar is laid out in.
  property Item barItem: null
  property Item leftList: null
  property Item rightList: null

  function findSides(from) {
    var holder = null, left = null, right = null
    var p = from ? from.parent : null
    for (var i = 0; p && i < 4 && !holder; i++, p = p.parent) {
      var kids = p.children || []
      for (var k = 0; k < kids.length; k++) {
        var c = kids[k]
        if (c.keys === undefined || c.region === undefined) continue
        if (c.region === "left") left = c
        else if (c.region === "right") right = c
      }
      if (left || right) holder = p
    }
    barItem = holder
    leftList = left
    rightList = right
  }

  function releaseSections() {
    if (!sections) return
    try { sections.transform = [] } catch (e) {}
  }

  Component.onDestruction: {
    alive = false
    releaseSections()
    for (var w = 0; w < watched.length; w++) {
      try { watched[w].parentChanged.disconnect(root.scheduleFind) } catch (e) {}
    }
  }

  property int retries: 0
  Timer { id: retryTimer; interval: 500; onTriggered: root.findSections() }
  Component.onCompleted: scheduleFind()

  // Where the centre group starts and ends inside `sections`.
  readonly property var groupBounds: {
    var s = sections
    if (!s) return null
    var kids = s.children
    var min = Infinity, max = -Infinity
    for (var i = 0; i < kids.length; i++) {
      var c = kids[i]
      if (c === pill || c === hoverZone || !c.visible || c.width <= 0) continue
      min = Math.min(min, c.x)
      max = Math.max(max, c.x + c.width)
    }
    return max > min ? { x: min, width: max - min } : null
  }

  // The bar centres the clock and hangs the rest off its two sides, so the
  // group as a whole sits off-centre by half the difference between them.
  // This slides the whole group back by that much; it follows the widths as
  // they animate, which is what makes the island open from its middle.
  readonly property real centreOffset: {
    var s = sections
    if (!centred || !s || !groupBounds || vertical || s.besideRight === true) return 0
    return Math.round(s.width / 2 - (groupBounds.x + groupBounds.width / 2))
  }

  Translate {
    id: centring
    x: root.centreOffset
  }

  function luminance(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
  // On a clear bar the text is whichever of the theme's two tones reads on
  // the wallpaper, so the pill takes the other one. On a solid bar it is a
  // faint lift of the bar's own colour.
  readonly property color pillColor: {
    if (bar && !bar.transparent) return Qt.tint(bar.background, Qt.rgba(foreground.r, foreground.g, foreground.b, 0.08))
    return luminance(foreground) > 0.5 ? Commons.Color.background : Commons.Color.foreground
  }

  Rectangle {
    id: pill
    parent: root.sections
    z: -1
    visible: root.sections !== null && root.groupBounds !== null && !root.vertical
      && (root.sections.active === undefined || root.sections.active === true)
    x: root.groupBounds ? root.groupBounds.x - root.pad : 0
    width: root.groupBounds ? root.groupBounds.width + root.pad * 2 : 0
    height: Math.max(0, root.barSize - root.inset * 2)
    y: root.sections ? Math.round((root.sections.height - height) / 2) : 0
    radius: height / 2
    color: root.pillColor
    Behavior on color { ColorAnimation { duration: Style.duration(250); easing.type: Easing.OutCubic } }
  }

  component SidePill: Rectangle {
    id: side
    property Item list: null
    parent: root.barItem
    z: -1
    visible: root.sidePills && root.barItem !== null && list !== null && list.visible && list.width > 0 && !root.vertical
    // Up to the pad past the list on both sides, but never off the bar.
    readonly property real start: list ? Math.max(root.inset, list.x - root.pad) : 0
    readonly property real end: list && root.barItem ? Math.min(root.barItem.width - root.inset, list.x + list.width + root.pad) : 0
    x: start
    width: Math.max(0, end - start)
    height: Math.max(0, root.barSize - root.inset * 2)
    y: root.barItem ? Math.round((root.barItem.height - height) / 2) : 0
    radius: height / 2
    color: root.pillColor
    Behavior on color { ColorAnimation { duration: Style.duration(250); easing.type: Easing.OutCubic } }
  }

  SidePill { list: root.leftList }
  SidePill { list: root.rightList }

  // Hovering anywhere on the island slides the inactive indicators out, not
  // only the stretch of bar the bar itself watches. The zone sits over the
  // group and only watches the pointer, so clicks and each widget's own
  // hover still reach the widgets under it. The island only ever grows when
  // they come out, so a still pointer cannot open and close it in a loop.
  function indicatorWidgets(item, depth, out) {
    if (!item || depth > 10) return out
    if (typeof item.setIndicatorAreaHovered === "function") { out.push(item); return out }
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) if (kids[i] !== pill && kids[i] !== hoverZone) indicatorWidgets(kids[i], depth + 1, out)
    return out
  }

  function setIslandHovered(hovered) {
    var widgets = indicatorWidgets(sections, 0, [])
    for (var i = 0; i < widgets.length; i++) widgets[i].setIndicatorAreaHovered(hovered)
  }

  Item {
    id: hoverZone
    parent: root.sections
    z: 1000
    visible: pill.visible
    x: pill.x
    y: 0
    width: pill.width
    height: root.sections ? root.sections.height : 0

    HoverHandler {
      onHoveredChanged: root.setIslandHovered(hovered)
    }
  }

  // ----------------------------------------------------------------- face
  Row {
    id: face
    anchors.centerIn: parent
    visible: root.hasMedia && !root.vertical
    spacing: Style.space(6)

    Item {
      width: Style.space(14)
      height: Style.space(14)
      anchors.verticalCenter: parent.verticalCenter

      SizedImage {
        anchors.fill: parent
        crop: true
        url: root.artUrl
        visible: root.artUrl !== ""
      }

      Text {
        anchors.centerIn: parent
        visible: root.artUrl === ""
        textFormat: Text.PlainText
        text: "󰝚"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
    }

    // Moving bars. With cava installed they follow the sound: it runs only
    // while something plays, at twenty frames a second. Without it, or if it
    // stops, they step to new heights a few times a second instead. Either
    // way nothing runs while paused or with animations turned off.
    Row {
      id: bars
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      readonly property int count: 7
      readonly property real maxHeight: Style.space(12)
      readonly property var rest: [0.25, 0.4, 0.3, 0.5, 0.3, 0.4, 0.25]
      property var levels: rest
      readonly property bool wanted: root.isPlaying && face.visible && !Style.reduceMotion
      // True once cava has sent a frame; false again when it stops.
      property bool live: false
      onWantedChanged: {
        if (wanted) analyser.running = true
        else { analyser.running = false; live = false; levels = rest }
      }

      Process {
        id: analyser
        command: ["cava", "-p", root.analyserConfig]
        stdout: SplitParser {
          onRead: function(line) {
            var parts = String(line).split(";")
            if (parts.length < bars.count) return
            var next = []
            for (var i = 0; i < bars.count; i++) {
              var v = parseInt(parts[i], 10)
              next.push(Math.max(0.12, Math.min(1, (isFinite(v) ? v : 0) / 100)))
            }
            bars.levels = next
            bars.live = true
          }
        }
        onExited: bars.live = false
      }

      Timer {
        interval: 110
        repeat: true
        running: bars.wanted && !bars.live
        onTriggered: {
          var next = []
          for (var i = 0; i < bars.count; i++) next.push(0.2 + Math.random() * 0.8)
          bars.levels = next
        }
      }

      Repeater {
        model: bars.count

        Item {
          required property int index
          width: Math.max(1, Style.space(2))
          height: bars.maxHeight

          Rectangle {
            width: parent.width
            height: Math.max(2, Math.round(bars.maxHeight * bars.levels[parent.index]))
            anchors.verticalCenter: parent.verticalCenter
            radius: width / 2
            color: root.foreground
            opacity: root.isPlaying ? 1 : 0.55
          }
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.hasMedia
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (mouse.button === Qt.MiddleButton) root.next()
      else if (mouse.button === Qt.RightButton) root.playPause()
      else root.openControls()
    }
    onWheel: function(wheel) {
      if (wheel.angleDelta.y > 0) root.previous()
      else if (wheel.angleDelta.y < 0) root.next()
    }
    onEntered: if (root.bar) root.bar.showTooltip(root, root.title + (root.artist ? " — " + root.artist : ""))
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }
}
