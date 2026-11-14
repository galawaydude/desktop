import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property bool suspended: false
  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string currentBackgroundLink: stateHome + "/omarchy/current/background"
  readonly property string currentThemeBackgrounds: stateHome + "/omarchy/current/theme/backgrounds"

  property string currentBackground: ""
  property string displayedBackground: ""
  property string incomingBackground: ""
  property string oldBackground: ""
  // A theme switch names its next background before it has staged the rest of
  // the theme, so the incoming frame can decode while that work runs. A large
  // WebP takes ~130ms to decode at any sourceSize, which the reveal would
  // otherwise wait out after the transition arrives.
  property string preparedBackground: ""
  // The prepare and transition calls travel as separate IPC clients, so a
  // prepare can land after its transition. The path it names then must not be
  // decoded again.
  property string lastTransitionPath: ""
  // Native pixel size per wallpaper path, read from the file header before
  // the image loads. Decoding at screen size only saves memory for wallpapers
  // at least as large as the screen: with PreserveAspectCrop Qt scales the
  // decode up to cover sourceSize, so a smaller wallpaper would cost the
  // screen's worth of pixels instead of its own.
  property var nativeSizes: ({})
  property var sizeQueue: []
  property bool finishingTransition: false
  property int backgroundVersion: 0
  property int reloadVersion: 0
  property int revealStartedVersion: -1
  property int pendingThemeVersion: -1
  property string pendingColorsRaw: ""
  property string pendingShellRaw: ""
  property real revealProgress: 1

  // The reveal is pocket-dots' "contagion" transition (shaders/wallfx.frag,
  // GPL-3.0, https://github.com/diegoMalagrida/pocket-dots): colonies land at
  // random places and eat through the old wallpaper in crisp 4 px cells, each
  // one burning for an instant in the theme's accent. WHEN each cell flips
  // comes from a map pair in maps/ (make-maps.py makes more); one is picked
  // per change.
  //
  // A wallpaper with a character gets the "outline" transition instead: a
  // thin line draws the character's outline, it fills in, and the rest
  // spreads out of it. Those maps are per wallpaper (make-outline.py) and are
  // found by file name through outline/index.json.
  readonly property int fxMaps: 12
  property int fxMap: 0
  property int fxDuration: 1800
  property int fxOutlineDuration: 2000
  property var fxOutlineIndex: ({})
  property string fxOutlineId: ""
  readonly property bool fxOutline: fxOutlineId !== ""
  readonly property string fxDir: Qt.resolvedUrl(".").toString()

  property FileView fxOutlineFile: FileView {
    path: root.fxDir.replace(/^file:\/\//, "") + "outline/index.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.fxOutlineIndex = JSON.parse(text()) || ({}) } catch (e) { root.fxOutlineIndex = ({}) }
    }
    onLoadFailed: root.fxOutlineIndex = ({})
  }

  // The shader's maps for this change: (arrival, smooth) for contagion,
  // (field, line) for an outline.
  function fxMapUrl(second) {
    if (incomingBackground === "") return ""
    if (fxOutline) return fxDir + "outline/" + fxOutlineId + (second ? "-linea.png" : "-campo.png")
    return fxDir + "maps/spread-" + fxMap + (second ? "-liso.png" : ".png")
  }

  // The wallpaper must change even if the effect cannot be shown: a reveal
  // that has not started by now starts anyway, as a plain fade if need be.
  property Timer fxWatchdog: Timer {
    interval: 2500
    onTriggered: {
      if (!root.incomingBackground || root.revealStartedVersion === root.backgroundVersion) return
      for (var i = 0; i < backgrounds.instances.length; i++) root.startReveal(backgrounds.instances[i])
    }
  }
  property real fxGlow: 0.9
  property real fxSeed: 0
  property color fxEmber: "orange"
  property color fxInk: "white"

  // Captured when the reveal starts, not bound: the front must not change
  // colour halfway through.
  function captureFxColors() {
    function chroma(c) { return c.hslSaturation * (1 - Math.abs(2 * c.hslLightness - 1)) }
    function light(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
    var pal = [Commons.Color.accent, Commons.Color.urgent, Commons.Color.foreground, Commons.Color.muted]
    var vivid = pal[0]
    // A grey accent would vanish on the wallpaper, so the most vivid colour
    // of the theme stands in for it.
    if (chroma(vivid) < 0.12) {
      for (var i = 1; i < pal.length; i++) if (chroma(pal[i]) > chroma(vivid)) vivid = pal[i]
    }
    // A theme colour can be dark; the burning edge has to light up.
    fxEmber = Qt.hsla(vivid.hslHue, Math.max(vivid.hslSaturation, 0.55),
                      Math.min(Math.max(vivid.hslLightness, 0.62), 0.82), 1)
    var ink = pal[0]
    for (var j = 1; j < pal.length; j++) if (light(pal[j]) > light(ink)) ink = pal[j]
    fxInk = ink
    fxSeed = Math.random() * 100
  }
  readonly property bool ready: {
    if (isVideo(displayedBackground)) return true
    if (backgrounds.instances.length === 0) return false
    for (var panel of backgrounds.instances) {
      if (!panel.backgroundReady) return false
    }
    return true
  }

  function isVideo(path) {
    return Util.isVideoPath(path)
  }

  function imageUrl(path) {
    return Util.fileUrl(path)
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  // The desktop must never be left without a wallpaper. A path that stops
  // loading, say one that ran through a theme since replaced, is resolved
  // again from the background link, which a theme switch always repoints.
  // Only a different path is taken, so a file that is there but unreadable
  // cannot loop. Resolving runs out of process, so a background chosen in the
  // meantime wins over what it finds; if that one fails too, it is resolved
  // in turn once the running lookup is done.
  property string failedBackground: ""
  property int recoverVersion: -1

  function recoverBackground(failedPath) {
    if (!failedPath || failedPath !== displayedBackground) return
    failedBackground = failedPath
    if (recoverProc.running) return
    recoverVersion = backgroundVersion
    recoverProc.running = true
  }

  function finishRecovery(path) {
    path = String(path || "").trim()
    var failedPath = failedBackground
    failedBackground = ""
    if (recoverVersion !== backgroundVersion) {
      recoverBackground(failedPath)
      return
    }
    if (!path || path === failedPath) return
    setBackground(path, true)
  }

  function setBackground(path, instant) {
    if (instant) reloadVersion += 1
    transitionBackground("", path, path, instant, instant)
  }

  function transitionBackground(fromPath, path, finalPath, instant, force) {
    path = String(path || "").trim()
    finalPath = String(finalPath || path).trim()
    fromPath = String(fromPath || "").trim()
    if (!path || (!force && finalPath === currentBackground)) return
    if (path !== preparedBackground) preparedBackground = ""
    preparedBackgroundTimer.stop()
    lastTransitionPath = path
    // The incoming frame gates the reveal, so its size is read first.
    requestNativeSize(path)
    requestNativeSize(fromPath || displayedBackground)
    requestNativeSize(finalPath)
    currentBackground = finalPath
    backgroundVersion += 1
    failedBackground = ""
    revealStartedVersion = -1

    // OWE draws a video background and fades the last still into it. That
    // still stays on screen until OWE has the first frame and suspends this
    // layer, so the desktop does not show an empty background meanwhile. A
    // running reveal finishes on its incoming still, which OWE fades from.
    if (!instant && !root.suspended && displayedBackground && isVideo(path) && !isVideo(displayedBackground)) return

    revealAnimation.stop()
    finishingTransition = false

    // Video frames are not fed through the image-only reveal stack. Switching
    // instantly also avoids decoding two full videos during a transition.
    if (instant || !displayedBackground || isVideo(path) || isVideo(displayedBackground)) {
      fxWatchdog.stop()
      oldBackground = ""
      incomingBackground = ""
      preparedBackground = ""
      displayedBackground = finalPath
      revealProgress = 1
      return
    }

    oldBackground = fromPath || displayedBackground
    fxMap = Math.floor(Math.random() * fxMaps)
    var outlineId = fxOutlineIndex[path.substring(path.lastIndexOf("/") + 1)]
    fxOutlineId = typeof outlineId === "string" && /^[0-9a-f]+$/.test(outlineId) ? outlineId : ""
    incomingBackground = path
    fxWatchdog.restart()
    revealProgress = 0
  }

  function setPendingTheme(colorsB64, shellB64) {
    pendingColorsRaw = Util.decodeBase64(colorsB64)
    pendingShellRaw = Util.decodeBase64(shellB64)
    pendingThemeVersion = backgroundVersion
    pendingThemeFallbackTimer.restart()
  }

  function applyPendingTheme() {
    // Background polling can advance backgroundVersion while a theme switch is
    // pending; the latest theme payload should still apply.
    if (pendingThemeVersion < 0) return
    pendingThemeFallbackTimer.stop()
    Commons.Color.loadColors(pendingColorsRaw)
    // Commons.Color.loadShell also refreshes Style so the type scale flips with the
    // background reveal instead of waiting for a separate reload path.
    Commons.Color.loadShell(pendingShellRaw)
    Style.scheduleRefresh()
    pendingThemeVersion = -1
    pendingColorsRaw = ""
    pendingShellRaw = ""
  }

  function transitionBackgroundWithTheme(fromPath, path, finalPath, colorsB64, shellB64) {
    transitionBackground(fromPath, path, finalPath, false, true)
    setPendingTheme(colorsB64, shellB64)
    if (!incomingBackground || revealProgress >= 1) applyPendingTheme()
  }

  function startReveal(panel) {
    if (!incomingBackground) return
    panel.maskReady = true
    if (revealStartedVersion === backgroundVersion) return
    revealStartedVersion = backgroundVersion
    applyPendingTheme()
    captureFxColors()
    revealAnimation.restart()
  }

  function prepareBackground(path) {
    path = String(path || "").trim()
    // Only a still that is not already on screen is worth decoding ahead.
    if (!path || isVideo(path) || path === lastTransitionPath || path === displayedBackground) return
    requestNativeSize(path)
    preparedBackground = path
    preparedBackgroundTimer.restart()
  }

  function requestNativeSize(path) {
    if (!path || isVideo(path) || nativeSizes[path] !== undefined || sizeQueue.indexOf(path) !== -1) return
    sizeQueue = sizeQueue.concat([path])
    probeNextSize()
  }

  function probeNextSize() {
    if (sizeProbe.running || sizeQueue.length === 0) return
    sizeProbe.path = sizeQueue[0]
    sizeProbe.command = ["magick", "identify", "-ping", "-format", "%w %h", sizeProbe.path]
    sizeProbe.running = true
  }

  // Each theme switch names fresh snapshot paths, so keep only the sizes of
  // the wallpapers still in play.
  function pruneNativeSizes() {
    var kept = {}
    var paths = [displayedBackground, incomingBackground, oldBackground, preparedBackground]
    for (var i = 0; i < paths.length; i++) {
      if (paths[i] && nativeSizes[paths[i]] !== undefined) kept[paths[i]] = nativeSizes[paths[i]]
    }
    nativeSizes = kept
  }

  function openSelector() {
    if (!bgSwitchProc.running) bgSwitchProc.running = true
  }

  function openThemeSwitcher() {
    var payload = JSON.stringify({ source: "themes" })

    // A cloned background may not summon the picker in-process, so it takes
    // the IPC route instead.
    if (!root.shell || !root.shell.summon("omarchy.image-picker", payload))
      Util.execArgv(["omarchy-shell", "shell", "summon", "omarchy.image-picker", payload])
  }

  Process {
    id: bgSwitchProc
    command: ["bash", "-c", "background=$(omarchy-theme-bg-switcher); [[ -n $background ]] && omarchy-theme-bg-set \"$background\""]
    onExited: root.refreshBackground()
  }

  Process {
    id: sizeProbe
    property string path: ""
    stdout: StdioCollector { id: sizeProbeOut }
    onExited: function(exitCode) {
      var parts = String(sizeProbeOut.text || "").trim().split(/\s+/)
      var width = exitCode === 0 ? parseInt(parts[0], 10) : 0
      var height = exitCode === 0 ? parseInt(parts[1], 10) : 0
      var known = Object.assign({}, root.nativeSizes)
      // An unreadable header records 0x0, which decodes at screen size.
      known[path] = { width: width > 0 ? width : 0, height: height > 0 ? height : 0 }
      root.nativeSizes = known
      root.sizeQueue = root.sizeQueue.filter(function(queued) { return queued !== sizeProbe.path })
      root.probeNextSize()
    }
  }

  Process {
    id: readlinkProc
    command: ["readlink", "-f", root.currentBackgroundLink]
    stdout: StdioCollector {
      onStreamFinished: root.setBackground(String(text || "").trim(), false)
    }
  }

  // The link's target when it exists, or else the theme's first background,
  // so a link left dangling still finds a wallpaper.
  Process {
    id: recoverProc
    command: [
      "bash", "-c",
      'target=$(readlink -f "$1"); if [[ -e $target ]]; then echo "$target"; else ' +
      'find "$2" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) | sort | head -n 1; fi',
      "resolve", root.currentBackgroundLink, root.currentThemeBackgrounds
    ]
    stdout: StdioCollector {
      onStreamFinished: root.finishRecovery(text)
    }
  }

  ShellIpc {
    target: "background"

    function refresh(): void {
      root.refreshBackground()
    }

    function set(path: string): void {
      root.setBackground(path, false)
    }

    function setInstant(path: string): void {
      root.setBackground(path, true)
    }

    function setSuspended(value: string): void {
      root.suspended = value === "true"
    }

    function transition(fromPath: string, path: string): void {
      root.transitionBackground(fromPath, path, path, false, false)
    }

    function themeTransition(fromPath: string, path: string, finalPath: string, colorsB64: string, shellB64: string): void {
      root.transitionBackgroundWithTheme(fromPath, path, finalPath, colorsB64, shellB64)
    }

    function prepare(path: string): void {
      root.prepareBackground(path)
    }
  }

  // A prepared frame that no transition claims, say from a theme switch that
  // failed after naming it, must not hold its decoded texture indefinitely.
  Timer {
    id: preparedBackgroundTimer
    interval: 5000
    repeat: false
    onTriggered: root.preparedBackground = ""
  }

  Timer {
    id: pendingThemeFallbackTimer
    interval: 300
    repeat: false
    onTriggered: root.applyPendingTheme()
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    from: 0
    to: 1
    // The progress is TIME: the shader eases the spread itself.
    duration: Style.duration(root.fxOutline ? root.fxOutlineDuration : root.fxDuration)
    easing.type: Easing.Linear
    onFinished: {
      if (root.incomingBackground) {
        // After a video was chosen during the reveal, the incoming still
        // stays until OWE takes the background.
        root.displayedBackground = root.currentBackground && !root.isVideo(root.currentBackground)
          ? root.currentBackground : root.incomingBackground
        root.finishingTransition = true
      }
      root.revealProgress = 1
    }
  }

  Component.onCompleted: refreshBackground()

  Variants {
    id: backgrounds
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData

      screen: modelData
      visible: !remapGuard.remapping && !root.suspended
      anchors { top: true; bottom: true; left: true; right: true }

      ScreenMoveRemap {
        id: remapGuard
        window: panel
      }
      color: "transparent"
      // Keep render updates enabled. The background layer has been observed to
      // lose its committed buffer while parked with updatesEnabled=false,
      // leaving a black desktop until omarchy-shell is restarted. A still
      // wallpaper costs nothing to keep enabled. OWE manages video layers.
      updatesEnabled: true

      property bool maskReady: false
      property int readyFrames: 0
      readonly property bool backgroundReady: base.ready && readyFrames >= 2

      FrameAnimation {
        running: base.ready && panel.readyFrames < 2
        onTriggered: panel.readyFrames += 1
      }

      // Decode the wallpaper at the size this screen can show, not the size
      // it was shipped at. With PreserveAspectCrop Qt takes sourceSize as the
      // area to cover, so this is the smallest decode that still fills the
      // screen. Stock wallpapers go up to 10456x3455 (144 MB as RGBA); a
      // 1080p laptop paid all of that for the 8 MB it can display, and paid
      // it up to three times over during a transition. The images wait for
      // the window's size and the wallpaper's native size so nothing is ever
      // decoded at native size first, and a wallpaper smaller than the screen
      // is decoded at its own size rather than scaled up to cover the screen.
      readonly property bool sized: width > 0 && height > 0
      readonly property int decodeWidth: sized ? Math.ceil(width * screen.devicePixelRatio) : 0
      readonly property int decodeHeight: sized ? Math.ceil(height * screen.devicePixelRatio) : 0

      function decodeSize(path) {
        if (!sized || !path) return Qt.size(0, 0)
        var native = root.nativeSizes[path]
        if (native === undefined) return Qt.size(0, 0)
        if (native.width > 0 && (native.width < decodeWidth || native.height < decodeHeight)) return Qt.size(native.width, native.height)
        return Qt.size(decodeWidth, decodeHeight)
      }

      // The shader needs the old frame and both maps. Once each has either
      // loaded or failed the reveal may start; if any failed, the incoming
      // frame simply fades in, so the wallpaper changes either way.
      function settled(img) { return img.status === Image.Ready || img.status === Image.Error }
      // Asked from the images' own status handlers, so it reads the statuses
      // themselves: a binding over them may not have caught up yet there.
      function fxSettled() { return settled(oldFrame) && settled(fieldImg) && settled(lineImg) }
      readonly property bool fxOk: oldFrame.status === Image.Ready && fieldImg.status === Image.Ready
        && lineImg.status === Image.Ready

      // Scale to cover the screen, centred: what PreserveAspectCrop draws.
      function crop(img) {
        var iw = Math.max(img.implicitWidth, 1), ih = Math.max(img.implicitHeight, 1)
        var s = Math.max(width / iw, height / ih)
        var w = width / (iw * s), h = height / (ih * s)
        return Qt.vector4d((1 - w) / 2, (1 - h) / 2, w, h)
      }

      function maybeStartReveal() {
        if (!root.incomingBackground || root.revealProgress !== 0 || maskReady) return
        if (incomingFrame.status !== Image.Ready || !fxSettled()) return
        Qt.callLater(function() {
          if (!root.incomingBackground || root.revealProgress !== 0 || maskReady) return
          if (incomingFrame.status !== Image.Ready || !fxSettled()) return
          root.startReveal(panel)
        })
      }

      WlrLayershell.namespace: "omarchy-background"
      WlrLayershell.layer: WlrLayer.Background
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      // OWE owns video backgrounds. This layer draws stills, and stays empty
      // behind a video so OWE's own layer shows through.
      BackgroundMedia {
        id: base
        anchors.fill: parent
        path: root.displayedBackground
        version: root.reloadVersion
        cached: true
        constrainDecode: true
        decodeSize: panel.decodeSize(root.displayedBackground)
        onFailedChanged: if (failed) root.recoverBackground(path)
        onReadyChanged: {
          panel.readyFrames = 0
          if (ready && root.finishingTransition) {
            root.incomingBackground = ""
            root.oldBackground = ""
            root.preparedBackground = ""
            root.finishingTransition = false
            root.pruneNativeSizes()
          }
        }
      }

      Image {
        id: oldFrame
        anchors.fill: parent
        readonly property size decode: panel.decodeSize(root.oldBackground)
        source: decode.width > 0 ? root.imageUrl(root.oldBackground) : ""
        sourceSize.width: decode.width
        sourceSize.height: decode.height
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        // Never drawn itself: it is the shader's old texture.
        visible: false
        onStatusChanged: panel.maybeStartReveal()
      }

      // The maps hold numbers, not colours: the arrival map is read cell by
      // cell, unfiltered. They are loaded only for the length of a change, so
      // the effect holds no texture while the desktop is at rest.
      Image {
        id: fieldImg
        visible: false
        asynchronous: true
        cache: false
        // Contagion reads its cells unfiltered; the outline's field is
        // interpolated on purpose.
        smooth: root.fxOutline
        source: root.fxMapUrl(false)
        onStatusChanged: panel.maybeStartReveal()
      }

      Image {
        id: lineImg
        visible: false
        asynchronous: true
        cache: false
        source: root.fxMapUrl(true)
        onStatusChanged: panel.maybeStartReveal()
      }

      Item {
        id: incomingLayer
        anchors.fill: parent
        // While the shader runs this only feeds it the incoming texture. It
        // is drawn once the reveal is done, until the base frame takes over,
        // and as a plain fade when the shader cannot run.
        visible: root.incomingBackground !== "" && incomingFrame.status === Image.Ready
          && (root.revealProgress >= 1 || (panel.maskReady && !panel.fxOk))
        opacity: root.revealProgress

        Image {
          id: incomingFrame
          anchors.fill: parent
          // The same URL and size as a prepared frame keeps its decoded
          // image, so a transition to it can reveal at once.
          readonly property string framePath: root.incomingBackground || root.preparedBackground
          readonly property size decode: panel.decodeSize(framePath)
          source: decode.width > 0 ? root.imageUrl(framePath) : ""
          sourceSize.width: decode.width
          sourceSize.height: decode.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: false
          smooth: true
          mipmap: true
          onStatusChanged: panel.maybeStartReveal()
        }
      }

      ShaderEffect {
        anchors.fill: parent
        visible: root.incomingBackground !== "" && incomingFrame.status === Image.Ready
          && panel.maskReady && panel.fxOk && root.revealProgress < 1
        property var oldTex: oldFrame
        property var newTex: incomingFrame
        property var fieldTex: fieldImg
        property var lineTex: lineImg
        property real t: root.revealProgress
        property real mode: root.fxOutline ? 1 : 0
        property real sw: panel.width
        property real sh: panel.height
        property real fw: Math.max(fieldImg.implicitWidth, 1)
        property real fh: Math.max(fieldImg.implicitHeight, 1)
        property real lw: Math.max(lineImg.implicitWidth, 1)
        property real lh: Math.max(lineImg.implicitHeight, 1)
        property real glow: root.fxGlow
        property real lineW: 1.5
        property real sdRange: 16
        property real seed: root.fxSeed
        property vector4d cropOld: panel.crop(oldFrame)
        property vector4d cropNew: panel.crop(incomingFrame)
        property color ember: root.fxEmber
        property color ink: root.fxInk
        fragmentShader: Qt.resolvedUrl("shaders/wallfx.frag.qsb")
      }

      Connections {
        target: root
        function onIncomingBackgroundChanged() {
          panel.maskReady = false
          panel.maybeStartReveal()
        }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onDoubleClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) root.openThemeSwitcher()
          else root.openSelector()
          mouse.accepted = true
        }
      }
    }
  }
}
