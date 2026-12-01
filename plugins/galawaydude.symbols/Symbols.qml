import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Searchable picker for Greek letters and math symbols. Type a name
// ("alpha", "union", "subset"), Enter types the symbol into the focused
// window. Each row shows its Compose shortcut so the common ones stick.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property var symbols: []

  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int headerHeight: Math.max(Style.space(34), Style.font.title + Style.spacing.controlPaddingY * 2)
  property int rowHeight: Math.max(Style.space(44), Style.font.display + Style.spacing.sm)
  property int glyphWidth: Math.max(Style.space(56), Style.font.display * 2)

  function open(payloadJson) {
    root.opened = true
    root.filterText = ""
    root.rebuild()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }
  function close() { root.opened = false }
  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "galawaydude.symbols")
  }
  function toggle() { if (root.opened) root.dismiss(); else root.open("{}") }

  function load(raw) {
    try {
      var data = JSON.parse(String(raw || ""))
      root.symbols = Array.isArray(data) ? data.slice(0, 2000) : []
    } catch (e) {
      root.symbols = []
    }
    if (root.opened) root.rebuild()
  }

  // Name prefix matches rank above matches anywhere else, so "pi" puts π
  // before "epsilon" and "phi".
  function rebuild() {
    var needle = String(root.filterText).trim().toLowerCase()
    var first = [], rest = []
    for (var i = 0; i < root.symbols.length; i++) {
      var item = root.symbols[i]
      if (!item || !item.s) continue
      var name = String(item.n || "").toLowerCase()
      if (!needle) { first.push(item); continue }
      if (item.s === root.filterText || name.indexOf(needle) === 0) first.push(item)
      else if ((name + " " + String(item.k || "").toLowerCase()).indexOf(needle) >= 0) rest.push(item)
    }
    var out = first.concat(rest)
    model.clear()
    for (var j = 0; j < out.length; j++)
      model.append({ glyph: String(out[j].s), name: String(out[j].n || ""), combo: String(out[j].c || "") })
    root.selectedIndex = 0
    list.positionViewAtBeginning()
  }

  function setFilter(next) { root.filterText = next; root.rebuild() }

  function move(delta) {
    if (model.count === 0) return
    root.selectedIndex = Math.max(0, Math.min(model.count - 1, root.selectedIndex + delta))
    list.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  function activate(index) {
    if (index < 0 || index >= model.count) return
    var glyph = model.get(index).glyph
    root.dismiss()
    Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-menu-emoji-insert", glyph])
  }

  ListModel { id: model }

  FileView {
    path: Qt.resolvedUrl("symbols.json").toString().replace("file://", "")
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.load(text())
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "galawaydude-symbols"

    Rectangle { anchors.fill: parent; color: root.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    BorderSurface {
      id: card
      width: Math.min(Style.space(460), panel.width - Style.gapsOut * 2)
      height: Math.min(Style.space(520), panel.height - Style.gapsOut * 2)
      radius: Style.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter(""); else root.dismiss()
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
          } else if (event.key === Qt.Key_Up) {
            root.move(-1)
          } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            root.move(1)
          } else if (event.key === Qt.Key_PageUp) {
            root.move(-Math.max(1, Math.floor(list.height / root.rowHeight)))
          } else if (event.key === Qt.Key_PageDown) {
            root.move(Math.max(1, Math.floor(list.height / root.rowHeight)))
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activate(root.selectedIndex)
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.setFilter(root.filterText + event.text)
          } else {
            return
          }
          event.accepted = true
        }
      }

      Column {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: Style.spacing.md

        Text {
          textFormat: Text.PlainText
          width: parent.width
          height: root.headerHeight
          verticalAlignment: Text.AlignVCenter
          text: root.filterText || "Search symbols: alpha, union, subset…"
          color: root.foreground
          opacity: root.filterText ? 1 : 0.58
          font.family: root.fontFamily
          font.pixelSize: Style.font.heading
          elide: Text.ElideRight
        }

        ListView {
          id: list
          width: parent.width
          height: parent.height - root.headerHeight - Style.spacing.md
          model: model
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: row
            required property int index
            required property string glyph
            required property string name
            required property string combo
            readonly property bool current: index === root.selectedIndex

            width: list.width
            height: root.rowHeight
            radius: Style.cornerRadius
            color: current ? root.selectedBackground : "transparent"

            Text {
              id: glyphText
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: root.glyphWidth
              horizontalAlignment: Text.AlignHCenter
              text: row.glyph
              color: row.current ? root.selectedText : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }

            Text {
              textFormat: Text.PlainText
              anchors.left: glyphText.right
              anchors.right: comboText.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              text: row.name
              color: row.current ? root.selectedText : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              elide: Text.ElideRight
            }

            Text {
              id: comboText
              textFormat: Text.PlainText
              anchors.right: parent.right
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              text: row.combo ? "⇧⇪ " + row.combo : ""
              color: row.current ? root.selectedText : root.foreground
              opacity: 0.55
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onContainsMouseChanged: if (containsMouse) root.selectedIndex = row.index
              onClicked: root.activate(row.index)
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            visible: model.count === 0
            text: "No symbols match \"" + root.filterText + "\""
            color: root.foreground
            opacity: 0.7
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
          }
        }
      }
    }
  }
}
