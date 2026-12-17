///|
priv struct Palette {
  dark : Bool
  fg : @scene.Rgba
  bg : @scene.Rgba
  panel : @scene.Rgba
  line : @scene.Rgba
  hover : @scene.Rgba
  accent : @scene.Rgba
  muted : @scene.Rgba
  code : @scene.Rgba
}

///|
fn palette(dark : Bool) -> Palette {
  let color = (light : UInt32, night : UInt32) => {
    @scene.rgb(if dark { night } else { light })
  }
  {
    dark,
    fg: color(0x282c33U, 0xdce0e7U),
    bg: color(0xffffffU, 0x1d1f24U),
    panel: color(0xf6f7f9U, 0x25282eU),
    line: color(0xe0e2e7U, 0x393e47U),
    hover: color(0xe6eaf0U, 0x373c46U),
    accent: color(0x2868bfU, 0x86b9ffU),
    muted: color(0x747c88U, 0x969da9U),
    code: color(0x9b4160U, 0xe29aa9U),
  }
}

///|
fn button(
  p : Palette,
  id : String,
  action : (@ui.Window) -> Unit,
  selected~ : Bool = false,
) -> @ui.Div {
  let button = @ui.div()
    .id(id)
    .flex_none()
    .h(28)
    .flex_row()
    .items_center()
    .justify_center()
    .rounded(6)
    .gap(6)
    .cursor_pointer()
    .hover(s => s.bg(p.hover))
    .active(s => s.bg(p.line))
    .on_click((_, w, _) => {
      action(w)
      w.stop_propagation()
      w.refresh()
    })
  if selected {
    button.bg(p.hover).text_color(p.accent)
  } else {
    button
  }
}

///|
fn icon_button(
  p : Palette,
  id : String,
  icon : @icons.IconName,
  action : (@ui.Window) -> Unit,
  selected~ : Bool = false,
) -> @ui.Div {
  button(p, id, action, selected~).w(29).child(@icons.icon(icon).size(16))
}

///|
fn label_button(
  p : Palette,
  label : String,
  action : (@ui.Window) -> Unit,
  primary~ : Bool = false,
) -> @ui.Div {
  let item = button(p, label, action).px(10).child(label)
  if primary {
    item
    .bg(@scene.rgb(0x296dccU))
    .text_color(@scene.rgb(0xffffffU))
    .hover(s => s.bg(@scene.rgb(0x205cacU)))
  } else {
    item.border(1).border_color(p.line)
  }
}

///|
fn field_view(
  p : Palette,
  input : @ui.Entity[@ui.TextInput],
  app : @ui.App,
) -> @ui.Div {
  let style : @ui.TextInputStyle = {
    ..@ui.TextInputStyle::default(),
    padding_x: 8,
    padding_y: 4,
    corner_radius: 6,
    border_color: p.line,
    focus_border_color: p.accent,
    background: p.bg,
    text_color: Some(p.fg),
    placeholder_color: p.muted,
    caret_color: p.accent,
  }
  if input.read(app).style() != style {
    input.update(app, (v, cx) => v.set_style(style, cx))
  }
  @ui.div().flex_1().min_w(0).text_size(13).line_height(18).child(input)
}

///|
fn Workspace::toolbar(
  self : Workspace,
  p : Palette,
  width : Float,
  height : Float,
) -> @ui.Div {
  let doc = self.current()
  let bar = @ui.div()
    .w_full()
    .h(height)
    .px(9)
    .flex_none()
    .flex_row()
    .items_center()
    .gap(3)
    .bg(p.panel)
    .border_b(1)
    .border_color(p.line)
    .text_color(p.fg)
    .overflow_hidden()
    .child(
      icon_button(
        p,
        "editor",
        PanelLeft,
        w => self.execute("toggle", w),
        selected=doc.show_editor,
      ),
    )
  if width >= 480 {
    bar
    .child(icon_button(p, "new", Plus, w => self.execute("new", w)))
    .child(icon_button(p, "open", FolderOpen, w => self.execute("open", w)))
    .child(button(p, "save", w => self.execute("save", w)).px(9).child("Save"))
    |> ignore
  }
  let title = button(p, "documents", w => self.show(Documents, w))
    .flex_1()
    .min_w(0)
    .px(5)
    .overflow_hidden()
  if width >= 540 {
    title.child(@icons.icon(FileText).size(15).text_color(p.muted)) |> ignore
  }
  title.child(@ui.div().min_w(0).font_weight(600).truncate().child(doc.name()))
  |> ignore
  if doc.dirty() {
    if width >= 440 {
      title.child(
        @ui.div().text_size(12).text_color(p.muted).child("— Edited"),
      )
      |> ignore
    } else {
      title.child(@ui.div().size(6).rounded(3).bg(p.accent)) |> ignore
    }
  }
  if self.tabs.length() > 1 {
    title.child(
      @ui.div()
      .text_size(11)
      .text_color(p.accent)
      .child("\{self.index+1}/\{self.tabs.length()}"),
    )
    |> ignore
  }
  title.child(@icons.icon(ChevronDown).size(12).text_color(p.muted)) |> ignore
  bar.child(title) |> ignore
  if width >= 270 {
    bar.child(
      icon_button(p, "find", Search, w => self.find(w), selected=self.finding),
    )
    |> ignore
  }
  if width >= 350 {
    bar.child(
      icon_button(p, "settings", Settings, w => self.show(Preferences, w)),
    )
    |> ignore
  }
  bar.child(icon_button(p, "menu", Ellipsis, w => self.show(Menu, w)))
}

///|
fn Workspace::find_bar(
  self : Workspace,
  p : Palette,
  height : Float,
  app : @ui.App,
) -> @ui.Div {
  let editor = self.current().editor
  let (index, count) = editor.match_count()
  let bar = @ui.div()
    .flex_col()
    .flex_none()
    .justify_center()
    .gap(6)
    .px(8)
    .h(height)
    .w_full()
    .bg(p.panel)
    .border_b(1)
    .border_color(p.line)
  let search = @ui.div()
    .flex_row()
    .items_center()
    .gap(3)
    .child(
      icon_button(
        p,
        "show-replace",
        if self.replacing {
          ChevronDown
        } else {
          ChevronRight
        },
        _ => self.replacing = !self.replacing,
      ),
    )
    .child(field_view(p, self.query, app))
    .child(
      button(
        p,
        "ignore-case",
        _ => self.sensitive = !self.sensitive,
        selected=self.sensitive,
      )
      .w(28)
      .child("Aa"),
    )
    .child(
      @ui.div()
      .px(3)
      .text_size(12)
      .text_color(p.muted)
      .child("\{index}/\{count}"),
    )
    .child(
      icon_button(p, "previous", ChevronUp, _ => editor.next(backwards=true)),
    )
    .child(icon_button(p, "next", ChevronDown, _ => editor.next()))
    .child(icon_button(p, "close-find", X, w => self.stop_find(w)))
  bar.child(search) |> ignore
  if self.replacing {
    bar.child(
      @ui.div()
      .flex_row()
      .items_center()
      .gap(6)
      .pl(32)
      .child(field_view(p, self.replace, app))
      .child(
        label_button(p, "Replace", _ => {
          editor.replace_match(self.replace.read(app).text())
        }),
      )
      .child(
        label_button(p, "Replace All", _ => {
          editor.replace_match(self.replace.read(app).text(), all=true)
        }),
      ),
    )
    |> ignore
  }
  bar
}
