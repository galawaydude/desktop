// Popups for space groups (used by grouped-spaces).
// props.mode:
//   "space": right-click on a space: move it to a group, new group, remove, Herdr's own menu
//   "group": right-click on a group header: rename, move up/down, delete
//   "name":  a name dialog; props.purpose "new" (props.space joins it) or "rename" (props.group)
// Groups live in shared("space.groups") = { list: [{ id, name }], of: { <space id>: <group id> } }.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { props, closeOverlay, openOverlay, theme, shared, setShared, spaces } from "herdr";

const state = () => {
  const g = shared("space.groups") ?? {};
  return { list: g.list ?? [], of: g.of ?? {} };
};
const save = (list, of) => setShared("space.groups", { list, of });
const ICON = "mods/workspace-chrome/";

function nameDialog(purpose, extra) {
  openOverlay({ mod: "space-groups-menu", kind: "dialog", width: 380, height: 190, props: { mode: "name", purpose, ...extra } });
}

function items(p) {
  const { list, of } = state();
  if (p.mode === "space") {
    const current = list.find((g) => g.id === of[p.space]);
    const out = list.filter((g) => g !== current).map((g) => [`Move to ${g.name}`, "folder.svg", () => save(list, { ...of, [p.space]: g.id })]);
    out.push(["New group…", "folder-plus.svg", () => nameDialog("new", { space: p.space })]);
    if (current) out.push([`Remove from ${current.name}`, "minus.svg", () => { const o = { ...of }; delete o[p.space]; save(list, o); }]);
    out.push(["sep"]);
    out.push(["Space options…", "settings.svg", () => openOverlay({ mod: "menu", kind: "popup", width: 200, height: 260, props: { tab: "space", target: { id: p.space } } })]);
    return out;
  }
  if (p.mode === "group") {
    const i = list.findIndex((g) => g.id === p.group);
    if (i < 0) return [];
    const move = (d) => { const l = [...list]; const [g] = l.splice(i, 1); l.splice(i + d, 0, g); save(l, of); };
    const out = [["Rename…", "square-pen.svg", () => nameDialog("rename", { group: p.group })]];
    if (i > 0) out.push(["Move up", "chevron-left.svg", () => move(-1)]);
    if (i < list.length - 1) out.push(["Move down", "chevron-right.svg", () => move(1)]);
    out.push(["New group…", "folder-plus.svg", () => nameDialog("new", {})]);
    out.push(["sep"]);
    out.push(["Delete group (keeps spaces)", "x.svg", () => {
      const o = Object.fromEntries(Object.entries(of).filter(([, g]) => g !== p.group));
      save(list.filter((g) => g.id !== p.group), o);
    }]);
    return out;
  }
  return [];
}

export default class SpaceGroupsMenu extends View {
  init(_props, cx) {
    const p = props() ?? {};
    this.at = 0;
    this.handle = cx.focus_handle();
    if (p.mode === "name") {
      const g = state().list.find((g) => g.id === p.group);
      this.text = p.purpose === "rename" ? g?.name ?? "" : "";
      this.input = InputState.new({ value: this.text });
      if (this.text) this.input.set_selected_range({ start: 0, end: this.text.length });
      this.input.on("change", (_e, cx) => { this.text = this.input.value(); cx.notify(); });
      this.input.on("submit", () => this.submit());
      this.input.focus();
      cx.timer.after(600, () => this.input.focus());
    } else {
      this.handle.focus();
    }
  }

  submit() {
    const p = props();
    const name = (this.text ?? "").trim();
    closeOverlay(p.overlay);
    if (!name) return;
    const { list, of } = state();
    if (p.purpose === "rename") {
      save(list.map((g) => (g.id === p.group ? { ...g, name } : g)), of);
    } else {
      const id = "g" + Date.now().toString(36);
      const o = { ...of };
      if (p.space && spaces().some((s) => s.id === p.space)) o[p.space] = id;
      save([...list, { id, name }], o);
    }
  }

  choose(it) {
    if (!it || it[0] === "sep") return;
    closeOverlay(props()?.overlay);
    it[2]();
  }

  render() {
    const t = theme();
    const p = props() ?? {};
    if (p.mode === "name") return this.renderName(t, p);
    const list = items(p);
    const real = list.filter((it) => it[0] !== "sep");
    return v_flex().id("sgm").track_focus(this.handle).w_full().min_h(0).p(5).bg(t.popover).text_size(12.8)
      .on_key_down((e, cx) => {
        if (e.key === "down") this.at = (this.at + 1) % real.length;
        else if (e.key === "up") this.at = (this.at + real.length - 1) % real.length;
        else if (e.key === "enter") this.choose(real[this.at]);
        else if (e.key === "escape") closeOverlay(p.overlay);
        else return;
        cx.notify();
      })
      .children(list.map((it, i) => it[0] === "sep"
        ? div().mx(7).my(4).h(1).bg(t.border)
        : h_flex().id(`sgm-${i}`).h(31).px(8).gap(9).rounded(7).items_center().text_color(t.foreground)
          .when(real.indexOf(it) === this.at, (el) => el.bg(t.selected))
          .hover((s) => s.bg(t.hover))
          .on_click(() => this.choose(it))
          .child(svg(ICON + it[1]).size(14).flex_none().text_color(t.muted))
          .child(div().flex_1().truncate().child(it[0]))));
  }

  renderName(t, p) {
    const button = (id, text, primary, action) => h_flex().id(id).h(32).px(14).items_center().rounded(8)
      .border_1().border_color(primary ? t.solid : t.input).bg(primary ? t.solid : t.raised)
      .text_color(primary ? t.solid_foreground : t.foreground).text_size(12.5).font_medium().cursor_pointer()
      .hover((s) => s.opacity(0.88)).on_click(action).child(text);
    return v_flex().id("sgm-name").track_focus(this.handle)
      .on_key_down((e, cx) => { if (e.key === "escape") { closeOverlay(p.overlay); cx.stop_propagation(); } })
      .w_full().min_h(0).p(18).bg(t.popover).text_color(t.foreground)
      .child(h_flex().items_center()
        .child(div().flex_1().text_size(15).font_semibold().child(p.purpose === "rename" ? "Rename group" : "New group"))
        .child(div().text_size(11).text_color(t.dim).child("Esc")))
      .child(div().pt(16).pb(7).text_size(11.5).text_color(t.dim).child("Name"))
      .child(Input.new(this.input).h(36).px(10).rounded(9).border_1().border_color(t.accent).bg(t.background).text_size(12.8).text_color(t.foreground))
      .child(h_flex().pt(20).gap(8).justify_end()
        .child(button("sgm-cancel", "Cancel", false, () => closeOverlay(p.overlay)))
        .child(button("sgm-save", "Save", true, () => this.submit())));
  }
}
