import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.indicators"

  readonly property var defaultIndicatorEntries: [ "Dictation", "ScreenRecording", "Reminder", "NightLight", "Dnd", "StayAwake" ]
  readonly property var indicatorEntries: indicatorEntriesFromSettings(settings)
  property var activeIndicatorIds: []
  property var indicatorActiveStates: ({})
  property bool indicatorAreaHovered: false
  property bool indicatorItemHovered: false
  readonly property bool alwaysShowIndicators: setting("alwaysShow", false) === true
  // Hovering the island slides the inactive indicators out, and a click on
  // it opens the control centre (below), which shows them all as tiles.
  // `hoverReveal: false` in the widget's settings keeps them to the tiles.
  readonly property bool hoverReveal: setting("hoverReveal", true) !== false
  // Only a pointer on the island itself opens the peek. The bar also offers
  // one for a pointer anywhere on its left half (centerSectionRevealHeld),
  // which is deliberately not listened to here: the island would open from
  // the far end of the bar.
  readonly property bool revealInactiveIndicators: alwaysShowIndicators || (hoverReveal && (indicatorAreaHovered || indicatorItemHovered))

  // ------------------------------------------------------ control centre
  // One card under the middle of the bar, in three columns: what is playing,
  // every indicator as a tile, and the date with a month grid. The
  // clock and the island's media face open it over IPC
  // (`omarchy-shell galawaydude.controls toggle`). It lives here because a
  // plugin can only reach its own services, and the tiles are this plugin's
  // own indicators: the same files the bar shows, so a tile and its bar
  // indicator cannot disagree.
  property bool controlsOpen: false

  function close() { controlsOpen = false }
  function openControls() { calendarToday(); controlsOpen = true }
  function toggleControls() {
    if (controlsOpen) controlsOpen = false
    else openControls()
  }

  readonly property var tileLabels: ({
    "Dictation": "Dictation", "ScreenRecording": "Record", "Reminder": "Reminder",
    "NightLight": "Night light", "Dnd": "Do not disturb", "StayAwake": "Stay awake",
    "Alarm": "Alarm", "Timer": "Timer", "Stopwatch": "Stopwatch"
  })

  // What the tiles' indicators see as their host: always revealed, and the
  // module's refresh passed on.
  readonly property QtObject tileHost: QtObject {
    readonly property bool revealInactiveIndicators: true
    signal refreshRequested()
  }

  Connections {
    target: root
    function onRefreshRequested() { root.tileHost.refreshRequested() }
  }

  // ---- calendar
  property date calToday: new Date()
  property int calYear: calToday.getFullYear()
  property int calMonth: calToday.getMonth()
  readonly property var calLocale: Qt.locale(I18n.formatLocale)
  readonly property int calWeekStart: calLocale.firstDayOfWeek
  // Local noon throughout, so a day lost to a clock change still lands on
  // its own date.
  readonly property var calCells: {
    var lead = (new Date(calYear, calMonth, 1, 12).getDay() - calWeekStart + 7) % 7
    var cells = []
    for (var i = 0; i < 42; i++) {
      var d = new Date(calYear, calMonth, 1 - lead + i, 12)
      cells.push({
        day: d.getDate(),
        inMonth: d.getMonth() === calMonth,
        today: d.getFullYear() === calToday.getFullYear() && d.getMonth() === calToday.getMonth() && d.getDate() === calToday.getDate()
      })
    }
    // A month that fits in five weeks does not show an empty sixth.
    return cells[35].inMonth ? cells : cells.slice(0, 35)
  }

  // How much of the year is gone, as the clock's own calendar shows it.
  readonly property real yearDone: {
    var start = new Date(calToday.getFullYear(), 0, 1).getTime()
    var end = new Date(calToday.getFullYear() + 1, 0, 1).getTime()
    return Math.max(0, Math.min(1, (calToday.getTime() - start) / (end - start)))
  }

  function calendarToday() {
    calToday = new Date()
    calYear = calToday.getFullYear()
    calMonth = calToday.getMonth()
  }

  function calendarStep(delta) {
    var target = new Date(calYear, calMonth + delta, 1, 12)
    calYear = target.getFullYear()
    calMonth = target.getMonth()
  }

  // ---- media
  readonly property var mediaPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var mediaPlayer: {
    var withTrack = null
    for (var i = 0; i < mediaPlayers.length; i++) {
      var p = mediaPlayers[i]
      if (!p) continue
      if (p.isPlaying) return p
      if (!withTrack && (p.trackTitle || p.trackArtist)) withTrack = p
    }
    return withTrack
  }
  readonly property bool hasMedia: mediaPlayer !== null && !!(mediaPlayer.trackTitle || mediaPlayer.trackArtist)
  readonly property real mediaLength: hasMedia && mediaPlayer.lengthSupported && mediaPlayer.length > 0 ? mediaPlayer.length : 0
  readonly property real mediaPosition: hasMedia && mediaPlayer.positionSupported ? Math.max(0, mediaPlayer.position) : 0

  function clockTime(seconds) {
    var total = Math.max(0, Math.floor(seconds))
    var h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), sec = total % 60
    function pad(n) { return n < 10 ? "0" + n : "" + n }
    return h > 0 ? h + ":" + pad(m) + ":" + pad(sec) : m + ":" + pad(sec)
  }

  signal refreshRequested()

  ListModel { id: activeIndicatorModel }

  function entryId(entry) {
    if (typeof entry === "string") return entry
    if (Util.isPlainObject(entry)) {
      var id = entry["id"]
      if (id !== undefined && id !== null && String(id) !== "") return String(id)
    }
    return ""
  }

  function entrySettings(entry) {
    if (!Util.isPlainObject(entry)) return {}
    var copy = {}
    for (var key in entry) {
      if (key === "id") continue
      copy[key] = entry[key]
    }
    return copy
  }

  function indicatorEntriesFromSettings(settings) {
    var source = defaultIndicatorEntries
    if (settings.items && typeof settings.items.length === "number" && settings.items.length > 0) source = settings.items
    else if (settings.indicators && typeof settings.indicators.length === "number" && settings.indicators.length > 0) source = settings.indicators

    var result = []
    for (var i = 0; i < source.length; i++) {
      var item = source[i]
      if (typeof item !== "string" && item !== null && typeof item === "object") {
        try {
          item = JSON.parse(JSON.stringify(item))
        } catch (error) {
        }
      }
      var id = entryId(item)
      if (id !== "") result.push(item)
    }
    return result
  }

  function setIndicatorAreaHovered(hovered) {
    indicatorAreaHovered = hovered
    if (hovered) indicatorHideTimer.stop()
    else indicatorHideTimer.restart()
  }

  function setIndicatorItemHovered(hovered) {
    if (hovered) {
      indicatorItemHovered = true
      indicatorHideTimer.stop()
    } else {
      indicatorHideTimer.restart()
    }
  }

  function hasIndicatorId(id) {
    for (var i = 0; i < indicatorEntries.length; i++) {
      if (entryId(indicatorEntries[i]) === id) return true
    }
    return false
  }

  function entryForId(id) {
    for (var i = 0; i < indicatorEntries.length; i++) {
      var entry = indicatorEntries[i]
      if (entryId(entry) === id) return entry
    }

    return { id: id }
  }

  function activeModelIndex(id) {
    for (var i = 0; i < activeIndicatorModel.count; i++) {
      if (activeIndicatorModel.get(i).activeId === id) return i
    }
    return -1
  }

  function copyActiveStates() {
    var states = {}
    for (var id in indicatorActiveStates) {
      if (indicatorActiveStates[id] === true) states[id] = true
    }
    return states
  }

  function orderedActiveIds(states, preferredOrder) {
    var ids = []

    for (var i = 0; i < preferredOrder.length; i++) {
      var id = preferredOrder[i]
      if (ids.indexOf(id) === -1 && hasIndicatorId(id) && states[id] === true) ids.push(id)
    }

    return ids
  }

  function syncActiveIndicatorModel() {
    for (var i = activeIndicatorModel.count - 1; i >= 0; i--) {
      if (activeIndicatorIds.indexOf(activeIndicatorModel.get(i).activeId) === -1)
        activeIndicatorModel.remove(i)
    }

    for (var j = 0; j < activeIndicatorIds.length; j++) {
      var id = activeIndicatorIds[j]
      var index = activeModelIndex(id)
      if (index === -1) activeIndicatorModel.insert(j, { activeId: id })
      else if (index !== j) activeIndicatorModel.move(index, j, 1)
    }
  }

  function setIndicatorActive(entry, active) {
    var id = entryId(entry)
    if (id === "") return

    var states = copyActiveStates()
    if (active) states[id] = true
    else delete states[id]

    indicatorActiveStates = states

    var ids = orderedActiveIds(states, activeIndicatorIds)
    // The active block sits closest to the clock, so newcomers go on the far
    // side of it. Appending would shove everything already showing sideways.
    if (active && ids.indexOf(id) === -1 && hasIndicatorId(id)) ids.unshift(id)
    activeIndicatorIds = ids
    syncActiveIndicatorModel()
  }

  function syncActiveIndicatorOrder() {
    activeIndicatorIds = orderedActiveIds(indicatorActiveStates, activeIndicatorIds)
    syncActiveIndicatorModel()
  }

  function refresh() { root.refreshRequested() }

  onIndicatorEntriesChanged: syncActiveIndicatorOrder()

  implicitWidth: root.vertical
    ? Math.max(activeVerticalBlock.implicitWidth, inactiveVerticalArea.implicitWidth)
    : activeHorizontalBlock.implicitWidth + inactiveHorizontalArea.implicitWidth
  implicitHeight: root.vertical
    ? activeVerticalBlock.implicitHeight + inactiveVerticalArea.implicitHeight
    : Math.max(activeHorizontalBlock.implicitHeight, inactiveHorizontalArea.implicitHeight)

  IpcHandler {
    target: "galawaydude.controls"

    function toggle(): void { root.toggleControls() }
    function open(): void { root.openControls() }
    function close(): void { root.close() }
  }

  IpcHandler {
    target: "omarchy.indicators"

    function refresh(): void {
      root.broadcast("refresh")
    }
  }

  Timer {
    id: indicatorHideTimer
    interval: 120
    onTriggered: {
      if (!root.indicatorAreaHovered)
        root.indicatorItemHovered = false
    }
  }

  Component.onCompleted: root.refreshRequested()

  Row {
    id: horizontalIndicators

    visible: !root.vertical
    spacing: 0

    HoverHandler {
      onHoveredChanged: root.setIndicatorAreaHovered(hovered)
    }

    Item {
      id: inactiveHorizontalArea

      implicitWidth: root.revealInactiveIndicators ? inactiveHorizontalBlock.implicitWidth : 0
      implicitHeight: Math.max(inactiveHorizontalBlock.implicitHeight, root.barSize)
      width: implicitWidth
      height: implicitHeight
      clip: true

      // The peek slides open and shut instead of jumping, and the island's
      // pill, which follows this width, stretches with it. Out is quicker
      // than in.
      Behavior on implicitWidth {
        NumberAnimation {
          duration: Style.duration(root.revealInactiveIndicators ? 320 : 240)
          easing.type: Easing.Bezier
          easing.bezierCurve: [0.2, 0.8, 0.2, 1.0, 1.0, 1.0]
        }
      }

      IndicatorBlock {
        id: inactiveHorizontalBlock
        anchors.verticalCenter: parent.verticalCenter
        indicatorsModule: root
        indicatorEntries: root.indicatorEntries
        indicatorBlock: "inactive"
        horizontal: true
        reportActiveState: !root.vertical
      }

      HoverHandler {
        onHoveredChanged: root.setIndicatorAreaHovered(hovered)
      }
    }

    ActiveIndicatorBlock {
      id: activeHorizontalBlock
      indicatorsModule: root
      indicatorModel: activeIndicatorModel
      horizontal: true
      reportActiveState: !root.vertical
    }
  }

  Column {
    id: verticalIndicators

    visible: root.vertical
    spacing: 0

    HoverHandler {
      onHoveredChanged: root.setIndicatorAreaHovered(hovered)
    }

    Item {
      id: inactiveVerticalArea

      implicitWidth: Math.max(inactiveVerticalBlock.implicitWidth, root.barSize)
      implicitHeight: root.revealInactiveIndicators ? inactiveVerticalBlock.implicitHeight : 0
      width: implicitWidth
      height: implicitHeight
      clip: true

      IndicatorBlock {
        id: inactiveVerticalBlock
        anchors.horizontalCenter: parent.horizontalCenter
        indicatorsModule: root
        indicatorEntries: root.indicatorEntries
        indicatorBlock: "inactive"
        horizontal: false
        reportActiveState: root.vertical
      }

      HoverHandler {
        onHoveredChanged: root.setIndicatorAreaHovered(hovered)
      }
    }

    ActiveIndicatorBlock {
      id: activeVerticalBlock
      indicatorsModule: root
      indicatorModel: activeIndicatorModel
      horizontal: false
      reportActiveState: root.vertical
    }
  }

  HoverHandler {
    onHoveredChanged: root.setIndicatorAreaHovered(hovered)
  }

  QtObject {
    id: controlsOwner
    function close() { root.close() }
  }

  PopupCard {
    id: controls
    anchorItem: root
    bar: root.bar
    // Its own owner rather than the widget: the bar underlines the widget
    // whose panel is open, and this widget has no width of its own, so the
    // mark landed as a stray tick at the end of the island.
    owner: controlsOwner
    open: root.controlsOpen
    centerOnBar: true
    // The card's width counts its padding and border; the row's does not.
    contentWidth: controls.fittedContentWidth((controlsLoader.item ? controlsLoader.item.implicitWidth : Style.space(860)) + controls.verticalContentInset)
    contentHeight: controls.fittedContentHeight(controlsLoader.item ? controlsLoader.item.implicitHeight : 0)

    readonly property color text: root.bar ? root.bar.foreground : Color.foreground
    readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family

    // Built when the card opens and dropped once it has closed, so the tiles'
    // indicators and their watchers only exist while the card is on screen.
    Loader {
      id: controlsLoader
      anchors.centerIn: parent
      active: controls.visible
      sourceComponent: controlsContent
    }
  }

  Component {
    id: controlsContent

    Row {
      id: controlsRow
      spacing: Style.space(16)

      // The calendar sets the card's height; the other two columns fill it.
      readonly property int columnHeight: calendarColumn.implicitHeight
      readonly property color rule: Qt.rgba(controls.text.r, controls.text.g, controls.text.b, 0.12)

      // A player only reports where it is when asked, so ask once a second
      // while the card is up and something is playing.
      Timer {
        interval: 1000
        repeat: true
        running: root.hasMedia && root.mediaPlayer.isPlaying && root.mediaLength > 0
        onTriggered: if (root.mediaPlayer) root.mediaPlayer.positionChanged()
      }

      // ================= left: what is playing =================
      Item {
        id: player
        width: Style.space(210)
        height: controlsRow.columnHeight
        readonly property string art: root.hasMedia && root.mediaPlayer.trackArtUrl ? root.mediaPlayer.trackArtUrl : ""
        readonly property int coverSize: Math.min(width - Style.space(40), Style.space(150))

        Column {
          anchors.centerIn: parent
          width: parent.width
          spacing: Style.space(8)

          Item {
            width: parent.width
            height: player.coverSize

            // A thin ring, with the cover sitting just inside it.
            Rectangle {
              anchors.centerIn: parent
              width: player.coverSize
              height: width
              radius: width / 2
              color: "transparent"
              border.width: Math.max(1, Style.space(2))
              border.color: Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, root.hasMedia ? 0.7 : 0.25)
            }

            ClippingRectangle {
              anchors.centerIn: parent
              width: player.coverSize - Style.space(10)
              height: width
              radius: width / 2
              color: Style.normalFillFor(controls.text, Color.accent)

              SizedImage {
                anchors.fill: parent
                crop: true
                url: player.art
                visible: player.art !== ""
              }

              Text {
                anchors.centerIn: parent
                visible: player.art === ""
                textFormat: Text.PlainText
                text: "󰝚"
                color: controls.text
                opacity: root.hasMedia ? 1 : 0.5
                font.family: controls.font
                font.pixelSize: Style.font.displayLarge
              }
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(2)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.hasMedia ? (root.mediaPlayer.trackTitle || "") : "Nothing playing"
              color: controls.text
              opacity: root.hasMedia ? 1 : 0.6
              font.family: controls.font
              font.pixelSize: Style.font.body
              font.bold: root.hasMedia
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.hasMedia ? (root.mediaPlayer.trackArtist || "") : ""
              visible: text !== ""
              color: controls.text
              opacity: 0.7
              font.family: controls.font
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
            }
          }

          // Where the track is, for players that say.
          Column {
            width: parent.width - Style.space(24)
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(3)
            visible: root.mediaLength > 0

            Rectangle {
              width: parent.width
              height: Style.space(3)
              radius: height / 2
              color: Style.normalFillFor(controls.text, Color.accent)

              Rectangle {
                width: Math.round(parent.width * Math.min(1, root.mediaLength > 0 ? root.mediaPosition / root.mediaLength : 0))
                height: parent.height
                radius: parent.radius
                color: Color.accent
              }
            }

            Item {
              width: parent.width
              height: elapsed.implicitHeight

              Text {
                id: elapsed
                anchors.left: parent.left
                textFormat: Text.PlainText
                text: root.clockTime(root.mediaPosition)
                color: controls.text
                opacity: 0.6
                font.family: controls.font
                font.pixelSize: Style.font.caption
              }

              Text {
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: root.clockTime(root.mediaLength)
                color: controls.text
                opacity: 0.6
                font.family: controls.font
                font.pixelSize: Style.font.caption
              }
            }
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)
            // Previous, play, next keep their order in every language.
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true

            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰒮"
              foreground: controls.text
              enabled: root.hasMedia && root.mediaPlayer.canGoPrevious
              opacity: enabled ? 1.0 : 0.35
              onClicked: if (root.mediaPlayer) root.mediaPlayer.previous()
            }

            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: root.hasMedia && root.mediaPlayer.isPlaying ? "󰏤" : "󰐊"
              foreground: controls.text
              iconSize: Style.font.iconLarge
              horizontalPadding: Style.spacing.panelGap
              bordered: true
              enabled: root.hasMedia && root.mediaPlayer.canTogglePlaying
              opacity: enabled ? 1.0 : 0.35
              onClicked: if (root.mediaPlayer) root.mediaPlayer.togglePlaying()
            }

            Button {
              anchors.verticalCenter: parent.verticalCenter
              iconText: "󰒭"
              foreground: controls.text
              enabled: root.hasMedia && root.mediaPlayer.canGoNext
              opacity: enabled ? 1.0 : 0.35
              onClicked: if (root.mediaPlayer) root.mediaPlayer.next()
            }
          }
        }
      }

      Rectangle { width: 1; height: controlsRow.columnHeight; color: controlsRow.rule }

      // ================= middle: the indicators, as tiles =================
      Grid {
        id: tiles
        width: Style.space(294)
        height: controlsRow.columnHeight
        columns: 3
        spacing: Style.space(6)
        readonly property int rows: Math.max(1, Math.ceil(root.indicatorEntries.length / columns))
        readonly property int tileWidth: Math.floor((width - spacing * (columns - 1)) / columns)
        readonly property int tileHeight: Math.floor((height - spacing * (rows - 1)) / rows)

        Repeater {
          model: root.indicatorEntries

          BorderSurface {
            id: tile
            required property var modelData
            readonly property string tileId: root.entryId(modelData)
            readonly property var indicator: tileSlot.item
            readonly property bool on: !!indicator && indicator.effectiveActive === true

            width: tiles.tileWidth
            height: tiles.tileHeight
            radius: Style.cornerRadius
            color: on ? Style.selectedFillFor(controls.text, Color.accent) : Style.normalFillFor(controls.text, Color.accent)
            borderSpec: on ? Border.controlSpec("normal", controls.text, Color.accent) : Border.none()

            // The whole tile is the button; a press on it is a press on the
            // indicator, whatever that indicator does with each button.
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
              onClicked: function(mouse) {
                if (tile.indicator && typeof tile.indicator.triggerPress === "function") tile.indicator.triggerPress(mouse.button)
              }
              onWheel: function(wheel) {
                if (tile.indicator && typeof tile.indicator.wheelMoved === "function") tile.indicator.wheelMoved(wheel.angleDelta.y)
              }
            }

            // The indicator itself: it keeps the state and takes the presses,
            // but is not drawn. Its glyph is sized for the bar, and scaling
            // that up to fit a tile blurred it, so the tile draws the same
            // glyph and digits itself at the size it wants.
            IndicatorLoader {
              id: tileSlot
              visible: false
              entry: tile.modelData
              indicatorsModule: root
              indicatorBlock: "tile"
              tileHost: root.tileHost
            }

            Column {
              anchors.centerIn: parent
              width: parent.width
              spacing: Style.space(10)

              Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(8)
                opacity: tile.on ? (tile.indicator && tile.indicator.dimmed === true ? 0.6 : 1) : 0.6

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: text !== ""
                  textFormat: Text.PlainText
                  text: tile.indicator && tile.indicator.labelText ? tile.indicator.labelText : ""
                  color: controls.text
                  font.family: controls.font
                  font.pixelSize: Style.font.subtitle
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: tile.indicator && tile.indicator.text ? tile.indicator.text : ""
                  color: controls.text
                  font.family: controls.font
                  font.pixelSize: Style.font.iconLarge
                }
              }

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - Style.space(8)
                textFormat: Text.PlainText
                text: root.tileLabels[tile.tileId] || tile.tileId
                color: controls.text
                opacity: tile.on ? 1 : 0.7
                font.family: controls.font
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
              }
            }
          }
        }
      }

      Rectangle { width: 1; height: controlsRow.columnHeight; color: controlsRow.rule }

      // ================= right: the date =================
      Column {
        id: calendarColumn
        width: Style.space(280)
        spacing: Style.space(12)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.calToday.toLocaleDateString(root.calLocale, "dddd d MMMM")
          color: controls.text
          font.family: controls.font
          font.pixelSize: Style.font.subtitle
          font.bold: true
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
        }

        Column {
          width: parent.width
          spacing: Style.space(4)

          Item {
            width: parent.width
            height: Math.max(monthTitle.implicitHeight, monthSteps.implicitHeight)

            Text {
              id: monthTitle
              anchors.left: parent.left
              anchors.leftMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.calLocale.standaloneMonthName(root.calMonth, Locale.LongFormat) + " " + root.calYear
              color: controls.text
              font.family: controls.font
              font.pixelSize: Style.font.body

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.calendarToday()
              }
            }

            Row {
              id: monthSteps
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)
              LayoutMirroring.enabled: false
              LayoutMirroring.childrenInherit: true

              Button {
                iconText: "󰅁"
                foreground: controls.text
                onClicked: root.calendarStep(-1)
              }

              Button {
                iconText: "󰅂"
                foreground: controls.text
                onClicked: root.calendarStep(1)
              }
            }
          }

          Grid {
            id: monthGrid
            width: parent.width
            columns: 7
            readonly property int cellWidth: Math.floor(width / 7)
            readonly property int cellHeight: Style.space(26)

            // The wheel steps the month anywhere over the grid.
            WheelHandler {
              onWheel: function(event) {
                if (event.angleDelta.y > 0) root.calendarStep(-1)
                else if (event.angleDelta.y < 0) root.calendarStep(1)
              }
            }

            Repeater {
              model: 7

              Text {
                required property int index
                width: monthGrid.cellWidth
                height: monthGrid.cellHeight
                textFormat: Text.PlainText
                text: String(root.calLocale.dayName((root.calWeekStart + index) % 7, Locale.ShortFormat)).toUpperCase()
                color: controls.text
                opacity: 0.5
                font.family: controls.font
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
              }
            }

            // Always six weeks, so the card keeps its height from month to
            // month; a week wholly outside the month is left blank.
            Repeater {
              model: 42

              Item {
                required property int index
                readonly property var cell: index < root.calCells.length ? root.calCells[index] : null
                width: monthGrid.cellWidth
                height: monthGrid.cellHeight

                Rectangle {
                  anchors.centerIn: parent
                  width: Math.min(parent.width, parent.height) - Style.space(2)
                  height: width
                  radius: width / 2
                  visible: !!parent.cell && parent.cell.today
                  color: Color.accent
                }

                Text {
                  anchors.centerIn: parent
                  visible: !!parent.cell
                  textFormat: Text.PlainText
                  text: parent.cell ? I18n.formatNumber(parent.cell.day) : ""
                  color: parent.cell && parent.cell.today ? Color.popups.background : controls.text
                  opacity: parent.cell && (parent.cell.inMonth || parent.cell.today) ? 1 : 0.3
                  font.family: controls.font
                  font.pixelSize: Style.font.bodySmall
                  font.bold: !!parent.cell && parent.cell.today
                }
              }
            }
          }
        }

        // ---- the year so far
        Row {
          width: parent.width
          spacing: Style.space(8)

          Text {
            id: yearLabel
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.calToday.toLocaleDateString(root.calLocale, "yyyy")
            color: controls.text
            opacity: 0.6
            font.family: controls.font
            font.pixelSize: Style.font.caption
          }

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - yearLabel.width - yearPercent.width - parent.spacing * 2
            height: Style.space(4)
            radius: height / 2
            color: Style.normalFillFor(controls.text, Color.accent)

            Rectangle {
              width: Math.round(parent.width * root.yearDone)
              height: parent.height
              radius: parent.radius
              color: Color.accent
            }
          }

          Text {
            id: yearPercent
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: I18n.formatNumber(Math.floor(root.yearDone * 100)) + "%"
            color: controls.text
            opacity: 0.6
            font.family: controls.font
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }

  component ActiveIndicatorBlock: Item {
    id: activeIndicatorBlockRoot

    property var indicatorModel: null
    property var indicatorsModule: null
    property bool horizontal: true
    property bool reportActiveState: false

    implicitWidth: blockLoader.item ? blockLoader.item.implicitWidth : 0
    implicitHeight: blockLoader.item ? blockLoader.item.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight

    Loader {
      id: blockLoader

      anchors.centerIn: parent
      sourceComponent: activeIndicatorBlockRoot.horizontal ? horizontalActiveIndicatorBlock : verticalActiveIndicatorBlock
    }

    Component {
      id: horizontalActiveIndicatorBlock

      Row {
        spacing: 0

        Repeater {
          model: activeIndicatorBlockRoot.indicatorModel

          IndicatorLoader {
            required property string activeId
            indicatorsModule: activeIndicatorBlockRoot.indicatorsModule
            entry: activeIndicatorBlockRoot.indicatorsModule.entryForId(activeId)
            indicatorBlock: "active"
            reportActiveState: activeIndicatorBlockRoot.reportActiveState
          }
        }
      }
    }

    Component {
      id: verticalActiveIndicatorBlock

      Column {
        spacing: 0

        Repeater {
          model: activeIndicatorBlockRoot.indicatorModel

          IndicatorLoader {
            required property string activeId
            indicatorsModule: activeIndicatorBlockRoot.indicatorsModule
            entry: activeIndicatorBlockRoot.indicatorsModule.entryForId(activeId)
            indicatorBlock: "active"
            reportActiveState: activeIndicatorBlockRoot.reportActiveState
          }
        }
      }
    }
  }

  component IndicatorBlock: Item {
    id: indicatorBlockRoot

    property var indicatorEntries: []
    property var indicatorsModule: null
    property string indicatorBlock: "active"
    property bool horizontal: true
    property bool reportActiveState: false

    implicitWidth: blockLoader.item ? blockLoader.item.implicitWidth : 0
    implicitHeight: blockLoader.item ? blockLoader.item.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight

    Loader {
      id: blockLoader

      anchors.centerIn: parent
      sourceComponent: indicatorBlockRoot.horizontal ? horizontalIndicatorBlock : verticalIndicatorBlock
    }

    Component {
      id: horizontalIndicatorBlock

      Row {
        spacing: 0

        Repeater {
          model: indicatorBlockRoot.indicatorEntries

          IndicatorLoader {
            required property var modelData
            indicatorsModule: indicatorBlockRoot.indicatorsModule
            entry: modelData
            indicatorBlock: indicatorBlockRoot.indicatorBlock
            reportActiveState: indicatorBlockRoot.reportActiveState
          }
        }
      }
    }

    Component {
      id: verticalIndicatorBlock

      Column {
        spacing: 0

        Repeater {
          model: indicatorBlockRoot.indicatorEntries

          IndicatorLoader {
            required property var modelData
            indicatorsModule: indicatorBlockRoot.indicatorsModule
            entry: modelData
            indicatorBlock: indicatorBlockRoot.indicatorBlock
            reportActiveState: indicatorBlockRoot.reportActiveState
          }
        }
      }
    }
  }

  component IndicatorLoader: Item {
    id: indicatorSlot

    required property var entry
    property var indicatorsModule: null
    required property string indicatorBlock
    property bool reportActiveState: false
    property bool activeStateObserved: false
    // Set for an indicator shown as a control-centre tile.
    property var tileHost: null
    readonly property var item: indicatorSource.item
    readonly property string indicatorId: root.entryId(entry)
    readonly property var indicatorSettings: root.entrySettings(entry)
    readonly property var barRef: root.bar

    implicitWidth: indicatorSource.item && indicatorSource.item.visible ? indicatorSource.item.implicitWidth : 0
    implicitHeight: indicatorSource.item && indicatorSource.item.visible ? indicatorSource.item.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight
    onEntryChanged: {
      activeStateObserved = false
      injectProps()
      syncActiveState()
    }
    onIndicatorBlockChanged: injectProps()
    onIndicatorSettingsChanged: injectProps()
    onIndicatorsModuleChanged: {
      injectProps()
      syncActiveState()
    }
    onReportActiveStateChanged: syncActiveState()
    onBarRefChanged: injectProps()

    Loader {
      id: indicatorSource

      anchors.fill: parent
      source: indicatorSlot.indicatorId ? Qt.resolvedUrl("indicators/" + indicatorSlot.indicatorId + ".qml") : ""
      onLoaded: {
        indicatorSlot.injectProps()
        indicatorSlot.syncActiveState()
      }
      onStatusChanged: if (status === Loader.Error) console.warn("Indicator loader error", indicatorSlot.indicatorId, source)
    }

    Connections {
      target: indicatorSource.item
      ignoreUnknownSignals: true
      function onActiveChanged() { indicatorSlot.syncActiveState() }
    }

    function injectProps() {
      var target = indicatorSource.item
      if (!target) return
      if ("bar" in target) target.bar = root.bar
      if ("moduleName" in target) target.moduleName = indicatorId
      if ("settings" in target) target.settings = indicatorSettings
      if ("indicatorBlock" in target) target.indicatorBlock = indicatorBlock
      if ("indicatorHost" in target) target.indicatorHost = indicatorSlot.tileHost || root
      if ("activeOverride" in target) target.activeOverride = indicatorBlock === "active" ? true : null
      if (indicatorSlot.tileHost) {
        // On the card, not on the bar: the card's text colour, and the tile
        // carries the label a tooltip would.
        if ("foreground" in target) target.foreground = Qt.binding(function() { return root.bar ? root.bar.foreground : Color.foreground })
        if ("activeTooltipText" in target) target.activeTooltipText = ""
        if ("inactiveTooltipText" in target) target.inactiveTooltipText = ""
      }
    }

    function syncActiveState() {
      if (!reportActiveState || !indicatorsModule || !indicatorsModule.setIndicatorActive) return

      var active = !!indicatorSource.item && indicatorSource.item.active === true
      if (indicatorBlock === "active") {
        if (active) activeStateObserved = true
        else if (!activeStateObserved) return
      }

      indicatorsModule.setIndicatorActive(entry, active)
    }
  }
}
