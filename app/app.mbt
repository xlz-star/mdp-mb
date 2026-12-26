///|
pub let background : @scene.Rgba = @scene.rgb(0xffffffU)

///|
fn input(app : @ui.App, placeholder : String) -> @ui.Entity[@ui.TextInput] {
  app.new_entity(cx => @ui.TextInput::new(cx, placeholder~))
}

///|
let desktops : Array[(@ui.Window, Workspace)] = []

///|
fn start(
  window : @ui.Window,
  app : @ui.App,
  settings : Settings,
  native : Bool,
) -> Workspace {
  let query = input(app, "Find")
  let replace = input(app, "Replace")
  let field = input(app, "")
  let root : @ui.Entity[Workspace] = app.new_entity(cx => {
    cx.observe(query, (_, _, cx) => cx.notify()) |> ignore
    cx.observe(field, (state, _, cx) => {
      if state.panel is Fonts(_) {
        state.panel_scroll.scroll_to(0)
      }
      cx.notify()
    })
    |> ignore
    let state : Workspace = {
      tabs: [blank(app)],
      index: 0,
      settings,
      saved_settings: Json(settings),
      native,
      focus: cx.focus_handle(),
      panel: Idle,
      panel_scroll: @ui.ScrollHandle::new(),
      finding: false,
      replacing: false,
      sensitive: false,
      query,
      replace,
      field,
      fonts: [],
      title: "",
      quitting: false,
      resize_timer: None,
    }
    state
  })
  window.set_root(root)
  let state = root.read(app)
  state.restore_focus(window)
  if native {
    desktops.push((window, state))
    window.on_close_requested(() => {
      if state.panel is (Prompt(_) | Overwrite(_, _) | Path(_, _)) {
        return false
      }
      @ui.can_leave_documents(state.tabs, doc => doc.dirty(), (i, _) => {
        state.select(i, window)
        state.show(
          Prompt(if app.is_quit_request() { Quit } else { CloseWindow }),
          window,
        )
        Cancel
      })
    })
    window.on_closed(() => {
      desktops.retain(entry => !physical_equal(entry.0, window))
      if state.resize_timer is Some(timer) {
        timer.cancel()
      }
      state.persist()
      app.release(root)
      app.release(query)
      app.release(replace)
      app.release(field)
    })
    state.recent_menu()
    window.observe_active((active, w, _) => {
      if active {
        state.refresh_settings(w)
      }
    })
    |> ignore
  }
  state
}

///|
pub fn mount(window : @ui.Window, app : @ui.App) -> Unit {
  start(window, app, default_settings(), false) |> ignore
}

///|
pub fn mount_desktop(window : @ui.Window, app : @ui.App) -> Unit {
  let state = start(window, app, load_settings(), true)
  @desktop.install(command => {
    app.update(() => {
      if command == "quit" {
        app.request_quit() |> ignore
        return
      }
      for (w, workspace) in desktops {
        if w.is_active() && !w.is_closing() {
          workspace.execute(command, w)
          return
        }
      }
      if !desktops.is_empty() && command.has_prefix("path:") {
        let (w, workspace) = desktops[desktops.length() - 1]
        workspace.execute(command, w)
      }
    })
  })
  let args = @env.args()
  for i in 1..<args.length() {
    if !args[i].has_prefix("-") {
      state.open(args[i], window)
    }
  }
}

///|
pub fn shutdown() -> Unit {
  @desktop.shutdown()
}

///|
fn Workspace::key(
  self : Workspace,
  key : @ui.Keystroke,
  w : @ui.Window,
) -> Bool {
  let m = key.modifiers
  let cmd = m.control || m.platform
  let k = key.key
  let esc = k == "escape"
  let enter = k == "enter"
  if self.panel is Prompt(after) {
    if esc || (cmd && k == "c") {
      self.show(Idle, w)
    } else if enter || (cmd && k == "s") {
      self.save(after, w)
    } else if cmd && k == "d" {
      self.discard(after, w)
    }
    return true
  }
  if esc {
    if self.panel is Fonts(_) {
      self.show(Preferences, w)
    } else if !(self.panel is Idle) {
      self.show(Idle, w)
    } else if self.finding {
      self.stop_find(w)
    } else {
      return false
    }
    return true
  }
  match self.panel {
    Path(save, after) => {
      if enter {
        self.submit_path(save, after, w)
      }
      return enter
    }
    Overwrite(path, after) => {
      if enter {
        self.write(path, after, true, w)
      }
      return true
    }
    Idle => ()
    _ => {
      if enter || (cmd && k == "w") {
        self.show(Idle, w)
        return true
      }
      return false
    }
  }
  if self.finding &&
    ((enter && !self.current().editor.focus.is_focused(w)) || (cmd && k == "g")) {
    if self.replace.read(w.app()).focus_handle().is_focused(w) && enter {
      self.current().editor.replace_match(
        self.replace.read(w.app()).text(),
        all=m.alt,
      )
    } else {
      self.current().editor.next(backwards=m.shift)
    }
    w.refresh()
    return true
  }
  if self.focus.is_focused(w) && cmd && (k == "a" || k == "c") {
    let preview = self.current().preview
    if k == "a" {
      preview.select_all()
    } else {
      preview.copy(w.app())
    }
    w.refresh()
    return true
  }
  if !cmd {
    if self.focus.is_focused(w) {
      let scroll = self.current().scroll
      let page = w.viewport_size().1 * 0.85
      match k {
        "pageup" => scroll.scroll_by(-page)
        "pagedown" | "space" =>
          scroll.scroll_by(if m.shift { -page } else { page })
        "up" => scroll.scroll_by(-36)
        "down" => scroll.scroll_by(36)
        "home" => scroll.scroll_to(0)
        "end" => scroll.scroll_to(scroll.max_offset())
        _ => return false
      }
      w.refresh()
      return true
    }
    return false
  }
  let command = match k {
    "n" => "new"
    "t" => "new-tab"
    "o" => "open"
    "s" => if m.shift { "save-as" } else { "save" }
    "w" => "close"
    "q" => "quit"
    "r" if m.shift => "reveal"
    "f" => "find"
    "," => "settings"
    "e" if m.shift => "toggle"
    "=" | "+" => "larger"
    "-" => "smaller"
    "0" => "reset"
    "tab" => {
      let n = self.tabs.length()
      self.select((self.index + (if m.shift { n - 1 } else { 1 })) % n, w)
      return true
    }
    _ => return false
  }
  self.execute(command, w)
  true
}

///|
fn Workspace::follow(self : Workspace, url : String, w : @ui.Window) -> Unit {
  let lower = url.to_lower()
  if url.has_prefix("#") &&
    self.current().preview.jump(url[1:].to_owned(), self.current().scroll) {
    w.refresh()
    return
  }
  if lower.has_prefix("https://") ||
    lower.has_prefix("http://") ||
    lower.has_prefix("mailto:") {
    if self.native && @desktop.perform("url", argument=url) == "" {
      return
    }
  } else if !url.contains(":") && !url.has_prefix("//") {
    let value = url
      .split("#")
      .next()
      .unwrap_or("")
      .to_owned()
      .replace_all(old="%20", new=" ")
    if is_markdown(value) {
      let path = if value.has_prefix("/") {
        value
      } else {
        self.current().path.map(dirname).unwrap_or(".") + "/" + value
      }
      return self.open(path, w)
    }
  }
  self.show(Message("Link", url), w)
}

///|
impl @ui.Render for Workspace with fn render(self, w, cx) {
  let (width, height) = w.viewport_size()
  let doc = self.current()
  let s = self.settings
  let p = palette(
    s.appearance == "Dark" ||
    (s.appearance == "System" && w.appearance() is Dark),
  )
  let compact = width < 540
  let toolbar = 42.0F.min(height)
  let search = if !self.finding {
    0.0F
  } else if self.replacing {
    78.0F
  } else {
    42.0F
  }
  let top = toolbar + search
  let h = (height - top).max(0)
  let vertical = compact && h > width * 0.66
  let edited = doc.dirty()
  let name = doc.name()
  let title = (if edited { "*" } else { " " }) + name
  if self.native && self.title != title {
    self.title = title
    w.set_title(name, edited~)
  }
  if self.native &&
    s.window_size != (width.to_int(), height.to_int()) &&
    width >= 320 &&
    height >= 260 {
    s.window_size = (width.to_int(), height.to_int())
    if self.resize_timer is Some(timer) {
      timer.cancel()
    }
    self.resize_timer = Some(
      cx.after(400, (state, _) => {
        state.resize_timer = None
        state.persist()
      }),
    )
  }
  let root = @ui.div()
    .id("mdp")
    .size_full()
    .flex_col()
    .bg(p.bg)
    .text_color(p.fg)
    .text_size(13)
    .line_height(18)
    .overflow_hidden()
    .track_focus(self.focus)
    .on_key_down((e, w, _) => {
      if self.key(e.keystroke, w) {
        w.stop_propagation()
      }
    })
    .on_drop(@ui.external_paths, (paths, w, _) => {
      if self.panel is Idle {
        self.open_files(paths.paths, w)
      }
    })
    .drag_over(@ui.external_paths, (s, _, _, _) => s.bg(p.hover))
    .child(self.toolbar(p, width, toolbar))
  if self.finding {
    doc.editor.find(self.query.read(cx.app()).text(), sensitive=self.sensitive)
    root.child(self.find_bar(p, search, cx.app())) |> ignore
  }
  let panes = @ui.div().w(width).h(h).flex_none().overflow_hidden()
  if vertical {
    panes.flex_col() |> ignore
  } else {
    panes.flex_row() |> ignore
  }
  let mut pw = width
  let mut ph = h
  if doc.show_editor {
    let extent = if vertical { h } else { width }
    let (first, rest, divider) = doc.split.split(
      root,
      extent,
      vertical~,
      origin=if vertical { top } else { 0 },
      minimum=(if vertical { 96.0F } else { 156.0F }).min(extent * 0.4),
      line=p.line,
      active=p.accent,
      hover=p.hover,
      window=w,
    )
    if vertical {
      ph = rest
    } else {
      pw = rest
    }
    let ew = if vertical { width } else { first }
    let eh = if vertical { first } else { h }
    panes.child(
      doc.editor.view(
        w,
        ew,
        eh,
        {
          language: "markdown",
          size: Float::from_int(s.editor_font_size),
          family: family(s.editor_font_family),
          numbers: s.show_line_numbers,
          wrap: s.soft_wrap,
          tab: s.tab_size,
          dark: p.dark,
          foreground: p.fg,
          muted: p.muted,
          accent: p.accent,
        },
        placeholder="Type Markdown here…",
      ),
    )
    |> ignore
    panes.child(divider.id("split")) |> ignore
  }
  panes.child(
    doc
    .preview_pane(pw, ph, height - ph, p, s, (url, w, _) => self.follow(url, w))
    .on_mouse_down(Left, (_, w, _) => self.focus.focus(w)),
  )
  |> ignore
  root.child(panes) |> ignore
  if !(self.panel is Idle) {
    root.child(self.overlay(p, width, height, w)) |> ignore
  }
  root.into_any()
}
