///|
fn section(p : Palette, title : String) -> @ui.Div {
  @ui.div()
  .mt(9)
  .mb(2)
  .text_size(12)
  .font_weight(600)
  .text_color(p.muted)
  .child(title)
}

///|
fn entry(
  p : Palette,
  id : String,
  label : String,
  hint : String,
  action : (@ui.Window) -> Unit,
  selected~ : Bool = false,
) -> @ui.Div {
  button(p, id, action, selected~)
  .w_full()
  .h(32)
  .px(8)
  .justify_between()
  .child(@ui.div().min_w(0).truncate().child(label))
  .child(@ui.div().flex_none().text_size(12).text_color(p.muted).child(hint))
}

///|
fn Workspace::check(
  self : Workspace,
  p : Palette,
  label : String,
  value : Bool,
  set : (Bool) -> Unit,
) -> @ui.Div {
  let control = button(p, label, _ => {
      set(!value)
      self.persist()
    })
    .w_full()
    .justify_between()
    .px(6)
    .min_h(34)
  let toggle = @ui.div()
    .w(32)
    .h(18)
    .rounded(9)
    .p(2)
    .flex_row()
    .items_center()
    .bg(if value { @scene.rgb(0x3376d8U) } else { p.muted })
  if value {
    toggle.justify_end() |> ignore
  }
  control
  .child(@ui.div().flex_1().min_w(0).child(label))
  .child(toggle.child(@ui.div().size(14).rounded(7).bg(@scene.rgb(0xffffffU))))
}

///|
fn Workspace::stepper(
  self : Workspace,
  p : Palette,
  label : String,
  value : Int32,
  lo : Int32,
  hi : Int32,
  set : (Int32) -> Unit,
) -> @ui.Div {
  let change = (delta : Int32) => {
    set((value + delta).clamp(min=lo, max=hi))
    self.persist()
  }
  @ui.div()
  .h(34)
  .flex_row()
  .items_center()
  .px(6)
  .child(@ui.div().flex_1().child(label))
  .child(icon_button(p, label + "-", Minus, _ => change(-1)))
  .child(@ui.div().w(30).text_center().child(value.to_string()))
  .child(icon_button(p, label + "+", Plus, _ => change(1)))
}

///|
fn Workspace::font_panel(
  self : Workspace,
  editor : Bool,
  w : @ui.Window,
) -> Unit {
  if self.fonts.is_empty() {
    self.fonts.append(["System", "Monospace"])
    let families = if @desktop.mac {
      @desktop.perform("fonts")
      .split("\n")
      .map(name => name.to_owned())
      .to_array()
    } else {
      [
        "Arial", "Courier New", "DejaVu Sans", "DejaVu Serif", "DejaVu Sans Mono",
        "Liberation Sans", "Noto Sans", "Noto Serif", "Times New Roman",
      ]
    }
    families.sort()
    for name in families {
      if !name.has_prefix(".") && !name.is_empty() && !self.fonts.contains(name) {
        self.fonts.push(name)
      }
    }
  }
  self.field_panel(Fonts(editor), "", "Search fonts", w)
}

///|
fn Workspace::preferences(
  self : Workspace,
  p : Palette,
  body : @ui.Div,
) -> Unit {
  let s = self.settings
  let theme = @ui.div().flex_row().items_center().gap(4).px(6)
  for name in ["System", "Light", "Dark"] {
    theme.child(
      button(
        p,
        name,
        _ => {
          s.appearance = name
          self.persist()
        },
        selected=s.appearance == name,
      )
      .flex_1()
      .child(name),
    )
    |> ignore
  }
  body
  .child(section(p, "General"))
  .child(
    self.check(
      p,
      "Show the editor when opening a file",
      s.show_editor_on_open,
      value => s.show_editor_on_open = value,
    ),
  )
  .child(section(p, "Appearance"))
  .child(theme)
  .child(
    entry(p, "preview-font", "Preview font", s.preview_font_family + "  ›", w => {
      self.font_panel(false, w)
    }),
  )
  .child(
    entry(p, "editor-font", "Editor font", s.editor_font_family + "  ›", w => {
      self.font_panel(true, w)
    }),
  )
  .child(
    self.stepper(p, "Editor font size", s.editor_font_size, 9, 32, n => {
      s.editor_font_size = n
    }),
  )
  .child(
    self.stepper(p, "Preview font size", s.preview_font_size, 9, 32, n => {
      s.preview_font_size = n
    }),
  )
  .child(section(p, "Editor"))
  .child(
    self.check(p, "Line numbers", s.show_line_numbers, value => {
      s.show_line_numbers = value
    }),
  )
  .child(self.check(p, "Soft wrap", s.soft_wrap, value => s.soft_wrap = value))
  .child(
    self.stepper(p, "Spaces per tab", s.tab_size, 1, 8, n => s.tab_size = n),
  )
  |> ignore
}

///|
fn Workspace::menu(self : Workspace, p : Palette, body : @ui.Div) -> Unit {
  let cmd = if @desktop.mac { "⌘" } else { "Ctrl+" }
  let shift = if @desktop.mac { "⇧" } else { "Shift+" }
  let toggle = if self.current().show_editor {
    "Hide Editor"
  } else {
    "Show Editor"
  }
  let actions = [
    ("new", if self.native { "New Window" } else { "New" }, cmd + "N"),
    ("new-tab", "New Tab", cmd + "T"),
    ("open", "Open…", cmd + "O"),
    ("documents", "Documents & Recent Files", "›"),
    ("save", "Save", cmd + "S"),
    ("save-as", "Save As…", shift + cmd + "S"),
    (
      "reveal",
      if @desktop.mac {
        "Reveal in Finder"
      } else {
        "File Location"
      },
      shift + cmd + "R",
    ),
    ("close", "Close Document", cmd + "W"),
    ("find", "Find…", cmd + "F"),
    ("toggle", toggle, shift + cmd + "E"),
    ("larger", "Larger Text", cmd + "+"),
    ("smaller", "Smaller Text", cmd + "–"),
    ("reset", "Actual Size", cmd + "0"),
    ("settings", "Settings…", cmd + ","),
    ("about", "About mdp", ""),
    ("quit", "Quit mdp", cmd + "Q"),
  ]
  for (id, name, key) in actions {
    if id == "find" || id == "settings" {
      body.child(@ui.div().h(1).my(4).bg(p.line)) |> ignore
    }
    body.child(entry(p, "action-" + id, name, key, w => self.execute(id, w)))
    |> ignore
  }
}

///|
fn Workspace::documents(self : Workspace, p : Palette, body : @ui.Div) -> Unit {
  body.child(section(p, "Open Documents")) |> ignore
  for i, doc in self.tabs {
    let title = doc.path.unwrap_or(doc.name())
    body.child(
      entry(
        p,
        "doc-\{i}",
        title,
        if doc.dirty() {
          "Edited"
        } else {
          ""
        },
        w => self.select(i, w),
        selected=i == self.index,
      ),
    )
    |> ignore
  }
  body.child(section(p, "Open Recent")) |> ignore
  let recent = self.settings.recent_files
  if recent.is_empty() {
    body.child(
      @ui.div().px(8).py(10).text_color(p.muted).child("No recent files"),
    )
    |> ignore
  }
  for path in recent {
    body.child(entry(p, "recent-" + path, path, "", w => self.open(path, w)))
    |> ignore
  }
  if !recent.is_empty() {
    body.child(
      entry(p, "clear-recent", "Clear Recent Files", "", _ => {
        recent.clear()
        self.persist()
        self.recent_menu()
      }),
    )
    |> ignore
  }
}

///|
fn Workspace::overlay(
  self : Workspace,
  p : Palette,
  width : Float,
  height : Float,
  w : @ui.Window,
) -> @ui.Div {
  let panel = self.panel
  let (title, size, h) = match panel {
    Idle => ("", 0.0F, 0.0F)
    Menu => ("mdp", 340.0F, 596.0F)
    Documents => ("Documents", 520.0F, 452.0F)
    Preferences => ("Settings", 432.0F, 522.0F)
    Fonts(editor) =>
      (if editor { "Editor font" } else { "Preview font" }, 420.0F, 490.0F)
    About => ("About mdp", 418.0F, 222.0F)
    Path(save, _) =>
      (if save { "Save As" } else { "Open File" }, 512.0F, 174.0F)
    Prompt(_) => ("Save changes?", 460.0F, 202.0F)
    Overwrite(_, _) => ("Replace the existing file?", 460.0F, 220.0F)
    Message(heading, _) => (heading, 460.0F, 230.0F)
  }
  let dismiss = (w : @ui.Window) => {
    if panel is Fonts(_) {
      self.show(Preferences, w)
    } else {
      self.show(Idle, w)
    }
  }
  let layer = @ui.div()
    .absolute()
    .left(0)
    .top(0)
    .w(width)
    .h(height)
    .occlude()
    .bg(@scene.rgba(0x080c1638U))
    .flex_col()
    .justify_center()
    .items_center()
  let panel_width = size.min((width - 20).max(0))
  let card = @ui.div()
    .w(panel_width)
    .h(h.min((height - 20).max(0)))
    .flex_col()
    .p(14)
    .gap(8)
    .bg(p.bg)
    .border(1)
    .border_color(p.line)
    .rounded(12)
    .shadow_lg()
    .occlude()
    .overflow_hidden()
    .on_mouse_down_out((_, w, _) => {
      w.stop_propagation()
      if !(panel is Prompt(_) || panel is Overwrite(_, _)) {
        dismiss(w)
      }
    })
    .child(
      @ui.div()
      .flex_row()
      .flex_none()
      .items_center()
      .justify_between()
      .child(
        @ui.div().text_size(16).font_weight(600).flex_1().min_w(0).child(title),
      )
      .child(icon_button(p, "close-panel", X, dismiss)),
    )
  let body = @ui.div().flex_none().flex_col().w_full().gap(2)
  let footer = @ui.div()
    .w_full()
    .flex_row()
    .flex_wrap()
    .justify_end()
    .items_center()
    .gap(6)
    .flex_none()
  let cancel = label_button(p, "Cancel", dismiss)
  let mut show_footer = true
  match panel {
    Idle => ()
    Menu => {
      self.menu(p, body)
      show_footer = false
    }
    Documents => {
      self.documents(p, body)
      show_footer = false
    }
    Preferences => {
      self.preferences(p, body)
      show_footer = false
    }
    Fonts(editor) => {
      card.child(
        @ui.div()
        .flex_row()
        .h(32)
        .flex_none()
        .child(field_view(p, self.field, w.app())),
      )
      |> ignore
      let query = self.field.read(w.app()).text().to_lower()
      let s = self.settings
      let value = if editor {
        s.editor_font_family
      } else {
        s.preview_font_family
      }
      let choices = self.fonts.filter(name => name.to_lower().contains(query))
      if choices.is_empty() {
        body.child(
          @ui.div().p(12).text_color(p.muted).child("No matching fonts"),
        )
        |> ignore
      }
      for name in choices {
        body.child(
          entry(
            p,
            "font-" + name,
            name,
            "",
            w => {
              if editor {
                s.editor_font_family = name
              } else {
                s.preview_font_family = name
              }
              self.persist()
              self.show(Preferences, w)
            },
            selected=name == value,
          ),
        )
        |> ignore
      }
      show_footer = false
    }
    Prompt(after) => {
      body
      .child(
        "Do you want to save the changes you made to “\{self.current().name()}”?",
      )
      .child(
        @ui.div()
        .mt(5)
        .text_color(p.muted)
        .child("Your changes will be lost if you don’t save them."),
      )
      |> ignore
      footer
      .child(label_button(p, "Don’t Save", w => self.discard(after, w)))
      .child(cancel)
      .child(label_button(p, "Save", w => self.save(after, w), primary=true))
      |> ignore
    }
    Overwrite(path, after) => {
      body
      .child(
        "“\{basename(path)}” already exists or was changed outside mdp. Replacing it will overwrite the contents on disk.",
      )
      .child(@ui.div().mt(5).text_color(p.muted).child(path))
      |> ignore
      footer
      .child(cancel)
      .child(
        label_button(
          p,
          "Replace",
          w => self.write(path, after, true, w),
          primary=true,
        ),
      )
      |> ignore
    }
    Path(save, after) => {
      body.child(@ui.div().flex_row().child(field_view(p, self.field, w.app())))
      |> ignore
      footer
      .child(cancel)
      .child(
        label_button(
          p,
          if save {
            "Save"
          } else {
            "Open"
          },
          w => self.submit_path(save, after, w),
          primary=true,
        ),
      )
      |> ignore
    }
    Message(_, message) => {
      body.child(message) |> ignore
      footer.child(label_button(p, "OK", dismiss, primary=true)) |> ignore
    }
    About => {
      body
      .child("Markdown editor for MoonBit and Moonbow")
      .child(
        @ui.div()
        .mt(6)
        .text_color(p.muted)
        .child(
          "Adapted from ehamiter/mdp at 6368a4fa\nCopyright © 2026 Eric Hamiter · MIT License",
        ),
      )
      |> ignore
      footer.child(label_button(p, "OK", dismiss, primary=true)) |> ignore
    }
  }
  card.child(
    @ui.div()
    .w_full()
    .flex_1()
    .min_h(0)
    .overflow_y_scroll(self.panel_scroll)
    .child(body),
  )
  |> ignore
  if show_footer {
    card.child(footer) |> ignore
  }
  layer.child(card)
}
