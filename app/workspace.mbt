///|
/// 每个标签页独立维护编辑历史、选区、分栏比例和滚动位置。
priv struct Document {
  editor : @editor.Editor
  mut path : String?
  mut saved : TextFile
  mut preview : Preview
  mut show_editor : Bool
  split : @kit.Resizable
  scroll : @ui.ScrollHandle
  sync : @scrollsync.Pair
}

///|
fn Document::new(
  app : @ui.App,
  path : String?,
  saved : TextFile,
  show_editor : Bool,
) -> Document {
  {
    editor: @editor.Editor::new(app, text=saved.text),
    path,
    saved,
    preview: Preview::new(saved.text),
    show_editor,
    split: @kit.Resizable::new(),
    scroll: @ui.ScrollHandle::new(),
    sync: @scrollsync.Pair::new(),
  }
}

///|
fn blank(app : @ui.App) -> Document {
  Document::new(app, None, { text: "", bom: false, newline: "\n", }, true)
}

///|
fn Document::dirty(self : Document) -> Bool {
  self.editor.text() != self.saved.text
}

///|
fn Document::name(self : Document) -> String {
  self.path.map(basename).unwrap_or("Untitled")
}

///|
priv enum After {
  Stay
  Close
  CloseWindow
  Quit
}

///|
priv enum Panel {
  Idle
  Menu
  Documents
  Preferences
  Fonts(Bool)
  About
  Prompt(After)
  Path(Bool, After)
  Overwrite(String, After)
  Message(String, String)
}

///|
priv struct Workspace {
  tabs : Array[Document]
  mut index : Int32
  mut settings : Settings
  mut saved_settings : Json
  native : Bool
  focus : @ui.FocusHandle
  mut panel : Panel
  panel_scroll : @ui.ScrollHandle
  mut finding : Bool
  mut replacing : Bool
  mut sensitive : Bool
  query : @ui.Entity[@ui.TextInput]
  replace : @ui.Entity[@ui.TextInput]
  field : @ui.Entity[@ui.TextInput]
  fonts : Array[String]
  mut title : String
  mut quitting : Bool
  mut resize_timer : @ui.Timer?
}

///|
fn Workspace::current(self : Workspace) -> Document {
  self.tabs[self.index]
}

///|
fn Workspace::restore_focus(self : Workspace, w : @ui.Window) -> Unit {
  let doc = self.current()
  if doc.show_editor {
    doc.editor.focus.focus(w)
  } else {
    self.focus.focus(w)
  }
  w.refresh()
}

///|
fn Workspace::show(self : Workspace, panel : Panel, w : @ui.Window) -> Unit {
  self.panel = panel
  self.current().split.cancel()
  self.panel_scroll.scroll_to(0)
  match panel {
    Idle => self.restore_focus(w)
    Path(_, _) | Fonts(_) => self.field.read(w.app()).focus_handle().focus(w)
    _ => self.focus.focus(w)
  }
  w.refresh()
}

///|
fn Workspace::field_panel(
  self : Workspace,
  panel : Panel,
  text : String,
  hint : String,
  w : @ui.Window,
) -> Unit {
  self.field.update(w.app(), (field, cx) => {
    field.set_placeholder(hint, cx)
    field.set_text(text, cx)
  })
  self.show(panel, w)
}

///|
fn Workspace::persist(self : Workspace) -> Unit {
  if self.native && Json(self.settings) != self.saved_settings {
    self.saved_settings = self.settings.persist(previous=self.saved_settings) catch {
      err => {
        println("mdp settings: \{err}")
        return
      }
    }
  }
}

///|
/// 只在窗口重新激活时同步其他窗口的偏好，保留本窗口尺寸。
fn Workspace::refresh_settings(self : Workspace, w : @ui.Window) -> Unit {
  let latest = load_settings()
  latest.window_size = self.settings.window_size
  self.settings = latest
  self.saved_settings = Json(latest)
  self.recent_menu()
  w.refresh()
}

///|
fn Workspace::new_window(
  self : Workspace,
  paths : Array[String],
  w : @ui.Window,
) -> Unit {
  self.show(Idle, w)
  let (width, height) = initial_size()
  let origin = self.focus.id()
  w
  .app()
  .open_window(
    (window, app) => {
      let state = start(window, app, load_settings(), true)
      for path in paths {
        state.open(path, window)
      }
    },
    title="mdp",
    width~,
    height~,
    minimum=(320, 260),
    background~,
    on_error=message => {
      for (parent, state) in desktops {
        if state.focus.id() == origin && !parent.is_closing() {
          state.show(Message("Window error", message), parent)
          return
        }
      }
      println(message)
    },
  )
}

///|
fn Workspace::recent_menu(self : Workspace) -> Unit {
  if self.native && @desktop.mac {
    @desktop.perform("clear-recent") |> ignore
    for path in self.settings.recent_files {
      @desktop.perform("recent", argument=path) |> ignore
    }
  }
}

///|
fn Workspace::remember(self : Workspace, path : String) -> Unit {
  let recent = self.settings.recent_files
  recent.retain(item => item != path)
  recent.insert(0, path)
  if recent.length() > 10 {
    recent.pop() |> ignore
  }
  self.recent_menu()
  self.persist()
}

///|
fn Workspace::select(self : Workspace, index : Int32, w : @ui.Window) -> Unit {
  self.index = index
  self.finding = false
  self.current().editor.find("")
  self.show(Idle, w)
}

///|
fn same_file(a : String, b : String) -> Bool {
  if a == b {
    return true
  }
  try @fs.identity(a) is Some(id) && @fs.identity(b) == Some(id) catch {
    _ => false
  }
}

///|
fn Workspace::open(self : Workspace, value : String, w : @ui.Window) -> Unit {
  let path = absolute(value)
  for i, tab in self.tabs {
    if tab.path is Some(other) && same_file(path, other) {
      self.select(i, w)
      return
    }
  }
  let tab = self.current()
  if self.native && (tab.path is Some(_) || tab.dirty()) {
    return self.new_window([path], w)
  }
  let file = read_document(path) catch {
    err =>
      return self.show(
        Message("Could not open the file", "\{path}\n\n\{err}"),
        w,
      )
  }
  let next = Document::new(
    w.app(),
    Some(path),
    file,
    self.settings.show_editor_on_open,
  )
  self.remember(path)
  if tab.path is None && !tab.dirty() {
    self.tabs[self.index] = next
    self.select(self.index, w)
  } else {
    self.tabs.push(next)
    self.select(self.tabs.length() - 1, w)
  }
}

///|
fn Workspace::open_files(
  self : Workspace,
  paths : Array[String],
  w : @ui.Window,
) -> Unit {
  let errors = []
  for path in paths {
    if is_markdown(path) {
      self.open(path, w)
      if self.panel is Message(_, message) {
        errors.push(message)
      }
    }
  }
  if !errors.is_empty() {
    self.show(Message("Could not open some files", errors.join("\n")), w)
  }
}

///|
fn Workspace::finish(self : Workspace, after : After, w : @ui.Window) -> Unit {
  match after {
    Stay => self.show(Idle, w)
    Close => {
      if self.native && self.tabs.length() == 1 {
        self.show(Idle, w)
        w.request_close() |> ignore
        return
      }
      self.tabs.remove(self.index) |> ignore
      if self.tabs.is_empty() {
        self.tabs.push(blank(w.app()))
      }
      self.select(self.index.min(self.tabs.length() - 1), w)
    }
    CloseWindow => {
      self.show(Idle, w)
      w.request_close() |> ignore
    }
    Quit => {
      self.show(Idle, w)
      if self.native {
        w.app().request_quit() |> ignore
      } else {
        self.quitting = @ui.can_leave_documents(self.tabs, doc => doc.dirty(), (
          i,
          _,
        ) => {
          self.select(i, w)
          self.show(Prompt(Quit), w)
          Cancel
        })
      }
    }
  }
}

///|
fn Workspace::discard(self : Workspace, after : After, w : @ui.Window) -> Unit {
  if self.native && self.tabs.length() == 1 {
    self.tabs[0] = blank(w.app())
    self.finish(if after is Quit { Quit } else { CloseWindow }, w)
    return
  }
  self.finish(Close, w)
  if after is (Quit | CloseWindow) {
    self.finish(after, w)
  }
}

///|
fn Workspace::write(
  self : Workspace,
  path : String,
  after : After,
  force : Bool,
  w : @ui.Window,
) -> Unit {
  let tab = self.current()
  for i, doc in self.tabs {
    if i != self.index && doc.path is Some(other) && same_file(path, other) {
      return self.show(
        Message(
          "File already open",
          "Switch to \{doc.name()} or choose another name.",
        ),
        w,
      )
    }
  }
  let exists = @fs.path_exists(path)
  if exists && !force {
    let changed = if tab.path != Some(path) {
      true
    } else {
      try {
        let disk = read_document(path)
        disk.text != tab.saved.text ||
        disk.newline != tab.saved.newline ||
        disk.bom != tab.saved.bom
      } catch {
        _ => true
      }
    }
    if changed {
      return self.show(Overwrite(path, after), w)
    }
  }
  let file = { ..tab.saved, text: tab.editor.text(), }
  atomic_write(path, file.bytes(), exists) catch {
    err =>
      return self.show(
        Message("Could not save the file", "\{path}\n\n\{err}"),
        w,
      )
  }
  tab.path = Some(path)
  tab.saved = file
  self.remember(path)
  self.finish(after, w)
}

///|
fn Workspace::choose(
  self : Workspace,
  save : Bool,
  after : After,
  w : @ui.Window,
) -> Unit {
  let suggested = self.current().path.unwrap_or(home() + "/Untitled.md")
  if self.native {
    self.show(Idle, w)
    match
      w
      .app()
      .choose_files(
        if save {
          SaveFile(suggested)
        } else {
          OpenFile
        },
        title=if save { "Save As" } else { "Open Markdown" },
      ) {
      Selected([path, ..]) => {
        if save {
          self.write(markdown_path(path), after, false, w)
        } else {
          self.open(path, w)
        }
        return
      }
      Selected([]) | Cancelled => return
      Unavailable => ()
    }
  }
  self.field_panel(
    Path(save, after),
    if save {
      suggested
    } else {
      ""
    },
    "Path to a Markdown file",
    w,
  )
}

///|
fn Workspace::save(self : Workspace, after : After, w : @ui.Window) -> Unit {
  match self.current().path {
    Some(path) => self.write(path, after, false, w)
    None => self.choose(true, after, w)
  }
}

///|
fn Workspace::submit_path(
  self : Workspace,
  save : Bool,
  after : After,
  w : @ui.Window,
) -> Unit {
  let text = self.field.read(w.app()).text()
  guard !text.trim().is_empty() else { return }
  if save {
    self.write(markdown_path(absolute(text)), after, false, w)
  } else {
    self.open(text, w)
  }
}

///|
fn Workspace::find(self : Workspace, w : @ui.Window) -> Unit {
  self.current().show_editor = true
  self.finding = true
  self.show(Idle, w)
  let selection = self.current().editor.selected_text()
  if !selection.is_empty() && !selection.contains_char('\n') {
    self.query.update(w.app(), (input, cx) => input.set_text(selection, cx))
  }
  self.query.read(w.app()).focus_handle().focus(w)
}

///|
fn Workspace::stop_find(self : Workspace, w : @ui.Window) -> Unit {
  self.finding = false
  self.current().editor.find("")
  self.restore_focus(w)
}

///|
fn Workspace::execute(
  self : Workspace,
  command : String,
  w : @ui.Window,
) -> Unit {
  if command.has_prefix("cmd-") {
    w.dispatch_key_down({
      keystroke: @ui.Keystroke::parse(command),
      is_held: false,
    })
    |> ignore
    return
  }
  if self.quitting {
    return
  }
  if self.panel is Prompt(_) || self.panel is Overwrite(_, _) {
    if command == "save" && self.panel is Prompt(after) {
      self.save(after, w)
    }
    return
  }
  if command.has_prefix("path:") {
    return self.open(command[5:].to_owned(), w)
  }
  let s = self.settings
  match command {
    "new" if self.native => self.new_window([], w)
    "new" | "new-tab" => {
      self.tabs.push(blank(w.app()))
      self.select(self.tabs.length() - 1, w)
    }
    "open" => self.choose(false, Stay, w)
    "save" => self.save(Stay, w)
    "save-as" => self.choose(true, Stay, w)
    "close" =>
      if self.current().dirty() {
        self.show(Prompt(Close), w)
      } else {
        self.finish(Close, w)
      }
    "quit" => self.finish(Quit, w)
    "find" => self.find(w)
    "toggle" => {
      let doc = self.current()
      doc.show_editor = !doc.show_editor
      self.finding = false
      doc.editor.find("")
      self.show(Idle, w)
    }
    "settings" => self.show(Preferences, w)
    "menu" => self.show(Menu, w)
    "documents" => self.show(Documents, w)
    "about" => self.show(About, w)
    "larger" | "smaller" | "reset" => {
      let delta = if command == "larger" { 1 } else { -1 }
      s.editor_font_size = if command == "reset" {
        13
      } else {
        (s.editor_font_size + delta).clamp(min=9, max=32)
      }
      s.preview_font_size = if command == "reset" {
        15
      } else {
        (s.preview_font_size + delta).clamp(min=9, max=32)
      }
      self.persist()
      self.show(Idle, w)
    }
    "reveal" =>
      match self.current().path {
        None =>
          self.show(
            Message(
              "This document has no file yet", "Save the document to reveal its location.",
            ),
            w,
          )
        Some(path) =>
          if self.native && @desktop.mac {
            @desktop.perform("reveal", argument=path) |> ignore
            self.show(Idle, w)
          } else {
            self.show(Message("Document location", path), w)
          }
      }
    _ => ()
  }
}
