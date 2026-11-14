import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

// Which player, if any, counts as "what is playing".
//
// A browser announces every video it starts as media, including the silent
// preview a site plays when the pointer rests on a thumbnail, and it goes on
// announcing that preview, paused, long after the pointer has left. Shown as
// it comes, the island fills with a video nobody chose and the play button
// plays it.
//
// So a track only counts once it has been heard: its player is playing and
// its app has an audio stream open, for a second or so. From then on that
// track is shown, playing or paused. A silent preview opens no stream, so it
// never counts, and neither does whatever it leaves behind.
Item {
  id: root
  visible: false

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []

  // Apps' playback streams. Told by shape, not by reading node.properties:
  // those are only valid on a bound node.
  readonly property var streamNames: {
    var out = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isStream && n.isSink === true)
        out.push((String(n.name || "") + " " + String(n.description || "") + " " + String(n.nickname || "")).toLowerCase())
    }
    return out
  }

  // Words that name a player's app: "firefox", "spotify", "mpv".
  function appWords(player) {
    var words = []
    var bus = String(player.dbusName || "").split(".")
    if (bus.length > 3 && bus[3]) words.push(bus[3].toLowerCase())
    if (player.desktopEntry) words.push(String(player.desktopEntry).toLowerCase())
    var identity = String(player.identity || "").toLowerCase().split(/\s+/)
    for (var i = 0; i < identity.length; i++) if (identity[i].length > 2) words.push(identity[i])
    return words
  }

  function audible(player) {
    if (!player || !player.isPlaying) return false
    var words = appWords(player)
    // An app that cannot be matched by name is taken at its word while any
    // stream is open.
    if (words.length === 0) return streamNames.length > 0
    for (var s = 0; s < streamNames.length; s++)
      for (var w = 0; w < words.length; w++)
        if (streamNames[s].indexOf(words[w]) !== -1) return true
    return false
  }

  function busOf(player) { return String(player.dbusName || player.identity || "") }
  function keyOf(player) { return busOf(player) + "|" + String(player.trackTitle || "") }

  // Tracks that have been heard, by player and title.
  property var heard: ({})
  // The player last shown as playing, and when: a track that follows straight
  // on from it (the next song) is shown at once rather than after the wait.
  property string lastBus: ""
  property double lastPlayingAt: 0

  // Playing and audible, but not heard for long enough yet.
  readonly property var pending: {
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (p && audible(p) && heard[keyOf(p)] !== true) return p
    }
    return null
  }
  readonly property string pendingKey: pending ? keyOf(pending) : ""
  onPendingKeyChanged: {
    if (pendingKey !== "") confirm.restart()
    else confirm.stop()
  }

  Timer {
    id: confirm
    interval: 1200
    onTriggered: {
      var p = root.pending
      if (!p) return
      var next = {}
      var keys = Object.keys(root.heard)
      // Only the most recent few are worth remembering.
      for (var i = Math.max(0, keys.length - 30); i < keys.length; i++) next[keys[i]] = true
      next[root.keyOf(p)] = true
      root.heard = next
    }
  }

  readonly property var player: {
    var paused = null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (!p || !(p.trackTitle || p.trackArtist)) continue
      var known = heard[keyOf(p)] === true
      if (p.isPlaying && known) return p
      if (p.isPlaying && audible(p) && busOf(p) === lastBus && Date.now() - lastPlayingAt < 2500) return p
      if (!paused && known) paused = p
    }
    return paused
  }

  readonly property bool hasMedia: player !== null
  readonly property bool isPlaying: hasMedia && !!player.isPlaying

  onPlayerChanged: stamp()
  onIsPlayingChanged: stamp()
  function stamp() {
    if (!isPlaying) return
    lastBus = busOf(player)
    lastPlayingAt = Date.now()
  }

  // Keeps "when it was last playing" fresh while something is.
  Timer {
    interval: 1000
    repeat: true
    running: root.isPlaying
    onTriggered: root.lastPlayingAt = Date.now()
  }
}
