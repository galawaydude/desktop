// Notepad: a Markdown writing pad on the right, one note per tab (session).
// Notes are files: ~/.config/herdr-app/data/notepad/<tab id>.md, saved as you type.
// Collapses to a thin rail (click the rail, the chevron, or ctrl-shift-m).
// Edit / Preview toggle renders the Markdown.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, TextView, EditorState, Editor } from "gpui-base";
import { focused, spaces, theme, layout, run, readTextFile, writeTextFile, exec, appHome, nextCommand, settings } from "herdr";

const NODE = "notepad";
const OPEN = 380;
const RAIL = 40;
const ICON = "mods/workspace-chrome/";

function find(node, id) {
  if (node?.id === id) return node;
  for (const c of node?.children ?? []) { const f = find(c, id); if (f) return f; }
  return null;
}

const safe = (id) => String(id).replace(/[^A-Za-z0-9_-]/g, "_");

export default class Notepad extends View {
  init(_props, cx) {
    this.dir = `${appHome()}/data/notepad`;
    this.tab = null;      // the tab whose note is in the editor
    this.disk = {};       // tab -> text last read from / written to disk (null: no file)
    this.dirty = false;
    this.loading = false;
    this.status = "";     // "Saving…", "Saved", an error
    this.preview = false;
    this.text = "";
    this.lastOpen = OPEN;
    const t = theme();
    this.editor = EditorState.new({
      language: "markdown",
      value: "",
      soft_wrap: true,
      line_numbers: false,
      folding: false,
      font_size: 13.5,
      font_family: settings().font_family,
      syntax: { keyword: t.ansi4, string: t.ansi2, comment: t.ansi8, function: t.ansi5, type: t.ansi3, constant: t.ansi6, punctuation: t.dim },
    });
    this.editor.on("change", (_e, cx) => {
      if (this.loading) return;
      this.text = this.editor.value();
      this.dirty = true;
      this.status = "";
      cx.notify();
    });
    cx.spawn(async (cx) => {
      await exec("mkdir", ["-p", this.dir]).catch(() => null);
      this.follow(cx);
    });
    // Follow the shown tab and save a moment after typing stops.
    cx.timer.every(700, (cx) => { this.follow(cx); if (this.dirty && this.tab) this.save(cx); });
    cx.spawn(async (cx) => {
      for (;;) {
        const c = await nextCommand();
        if (c === "toggle") this.toggle();
        else if (c === "preview") { this.preview = !this.preview; cx.notify(); }
      }
    });
  }

  node() { return find(layout(), NODE); }
  collapsed() { return (this.node()?.size?.px ?? OPEN) < 100; }

  toggle() {
    const px = this.node()?.size?.px ?? OPEN;
    if (px < 100) run("layout.resize", { id: NODE, px: this.lastOpen });
    else { this.lastOpen = px; run("layout.resize", { id: NODE, px: RAIL }); }
  }

  path(tab) { return `${this.dir}/${safe(tab)}.md`; }

  follow(cx) {
    const tab = focused()?.tab ?? null;
    if (!tab || tab === this.tab || this.loading) return;
    const prev = this.tab, prevText = this.text, wasDirty = this.dirty;
    this.loading = true;
    cx.spawn(async (cx) => {
      if (prev && wasDirty) await this.write(prev, prevText);
      let text = null;
      try { text = await readTextFile(this.path(tab)); } catch {}
      this.disk[tab] = text;
      this.tab = tab;
      this.text = text ?? "";
      this.dirty = false;
      this.status = "";
      this.editor.set_value(this.text);
      this.loading = false;
      cx.notify();
    });
  }

  save(cx) {
    const tab = this.tab, text = this.text;
    this.dirty = false;
    this.status = "Saving…";
    cx.spawn(async (cx) => {
      const ok = await this.write(tab, text);
      if (tab === this.tab) this.status = ok ? "Saved" : "Couldn't save";
      if (!ok && tab === this.tab) this.dirty = true;
      cx.notify();
    });
  }

  async write(tab, text) {
    if ((this.disk[tab] ?? null) === null && text === "") return true;
    try {
      await writeTextFile(this.path(tab), text, this.disk[tab] ?? null);
      this.disk[tab] = text;
      return true;
    } catch {
      // Changed on disk meanwhile (another window): take what's there as the base and write ours.
      try {
        const now = await readTextFile(this.path(tab));
        await writeTextFile(this.path(tab), text, now);
        this.disk[tab] = text;
        return true;
      } catch { return false; }
    }
  }

  tabName() {
    for (const s of spaces()) for (const t of s.tabs ?? []) if (t.id === this.tab) return t.named ? t.name : `${s.name} · ${t.name}`;
    return "";
  }

  iconButton(id, icon, tip, action, t, on = false) {
    return h_flex().id(id).size(26).flex_none().items_center().justify_center().rounded(6)
      .text_color(on ? t.foreground : t.muted).when(on, (el) => el.bg(t.selected))
      .hover((s) => s.bg(t.hover).text_color(t.foreground)).tooltip(tip)
      .on_click((_e, cx) => { action(cx); cx.notify(); })
      .child(svg(ICON + icon).size(14));
  }

  render() {
    const t = theme();
    if (this.collapsed()) {
      const has = this.text.trim().length > 0;
      return v_flex().id("np-rail").size_full().bg(t.chrome).border_l(1).border_color(t.border)
        .items_center().pt(8).gap(6).cursor_pointer().hover((s) => s.bg(t.hover))
        .tooltip("Notes (ctrl+shift+m)")
        .on_click(() => this.toggle())
        .child(svg(ICON + "chevron-left.svg").size(13).text_color(t.dim))
        .child(svg(ICON + "file-text.svg").size(16).text_color(has ? t.accent : t.muted))
        .when(has, (el) => el.child(div().size(6).rounded(3).bg(t.accent)));
    }
    const words = this.text.trim() ? this.text.trim().split(/\s+/).length : 0;
    return v_flex().id("np").size_full().min_h(0).bg(t.chrome).border_l(1).border_color(t.border).text_size(12.5)
      .child(h_flex().h(38).flex_none().px(10).gap(6).items_center().border_b(1).border_color(t.border)
        .child(svg(ICON + "file-text.svg").size(14).flex_none().text_color(t.accent))
        .child(v_flex().flex_1().min_w(0)
          .child(div().text_size(12.5).font_semibold().text_color(t.foreground).child("Notes"))
          .child(div().text_size(10.5).text_color(t.dim).truncate().child(this.tabName())))
        .child(this.iconButton("np-edit", "square-pen.svg", "Edit", () => { this.preview = false; }, t, !this.preview))
        .child(this.iconButton("np-preview", "files.svg", "Preview", () => { this.preview = true; }, t, this.preview))
        .child(this.iconButton("np-collapse", "chevron-right.svg", "Collapse (ctrl+shift+m)", () => this.toggle(), t)))
      .child(div().flex_1().min_h(0).bg(t.background)
        .when(!this.preview, (el) => el.p(4).child(Editor.new(this.editor)))
        .when(this.preview, (el) => el.p(14).child(this.text.trim()
          ? TextView.markdown(`np-md-${this.tab}`, this.text).selectable(true).scrollable(true)
          : div().text_color(t.dim).child("Nothing written yet."))))
      .child(h_flex().h(24).flex_none().px(10).items_center().justify_between().text_size(10.5).text_color(t.dim)
        .border_t(1).border_color(t.border)
        .child(div().child(`${words} word${words === 1 ? "" : "s"} · Markdown`))
        .child(div().child(this.status)));
  }
}
