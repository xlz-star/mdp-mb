///|
fn press(w : @ui.Window, key : String) -> Unit {
  w.dispatch_key_down({ keystroke: @ui.Keystroke::parse(key), is_held: false, })
  |> ignore
}

///|
fn point(w : @ui.Window, x : Float, y : Float, kind : String) -> Unit {
  let position = @ui.Point::{ x, y, }
  let modifiers = @ui.Modifiers::none()
  w.dispatch_mouse_event(
    match kind {
      "down" => Down({ position, modifiers, button: Left, })
      "up" => Up({ position, modifiers, button: Left, })
      _ => Move({ position, modifiers, })
    },
  )
}

///|
fn paint(
  w : @ui.Window,
  width~ : Int32 = 960,
  height~ : Int32 = 600,
  screenshot~ : String = "",
) -> Unit raise {
  w.render_root(Float::from_int(width), Float::from_int(height), 1) |> ignore
  if w.advance_time() {
    w.render_root(Float::from_int(width), Float::from_int(height), 1) |> ignore
  }
  if !screenshot.is_empty() && @env.get_env_var("MDP_SNAPSHOT_DIR") is Some(dir) {
    let pixels = @gpu.render_offscreen(
      w.scene(),
      w.atlas(),
      background,
      width.reinterpret_as_uint(),
      height.reinterpret_as_uint(),
    )
    @fs.write_bytes_to_file(
      dir + "/" + screenshot + ".png",
      @png.encode(@raster.Image::of(width, height, Rgba8, pixels)),
    )
  }
}

///|
test "drag, type, search, undo and cancel closing a responsive document" {
  let app = @ui.App::new()
  app.text_system().load_system_fonts() |> ignore
  let w = @ui.Window::new(app)
  let state = start(w, app, default_settings(), false)
  paint(w)
  let article =
    #|# Field notes
    #|
    #|An autumn survey of **coastal birds** along the north shore.
    #|Return at *low tide* to compare the feeding grounds.
    #|
    #|## Observation points
    #|
    #|- [x] West beach
    #|- [ ] Lighthouse cliffs
    #|- [ ] Estuary lookout
    #|
    #|> Stay on the marked trail during nesting season.
    #|
    #|## Bird counts
    #|
    #|| Site | Terns | Gulls |
    #|| :--- | ----: | ----: |
    #|| West beach | 17 | 42 |
    #|| Estuary | 23 | 61 |
    #|
    #|```js
    #|const total = sites.reduce((n, site) => n + site.terns, 0)
    #|```
    #|
    #|More at [the bird observatory](https://example.org).
  w.dispatch_ime_commit(article)
  paint(w)
  press(w, "cmd-up")
  paint(w, screenshot="mdp-editor")
  let doc = state.current()
  assert_eq(doc.preview.markdown.source(), article)
  assert_true(doc.dirty())
  assert_true(doc.preview.tops[1] > doc.preview.tops[0])
  point(w, 480, 250, "down")
  point(w, 405, 250, "move")
  point(w, 405, 250, "up")
  paint(w)
  assert_true(doc.split.ratio() < 0.45 && doc.split.ratio() > 0.4)
  press(w, "cmd-f")
  paint(w)
  w.dispatch_ime_commit("estuary")
  paint(w, screenshot="mdp-find")
  assert_eq(doc.editor.match_count(), (1, 2))
  press(w, "enter")
  assert_eq(doc.editor.match_count(), (2, 2))
  press(w, "escape")
  paint(w)
  press(w, "cmd-w")
  paint(w)
  assert_true(state.panel is Prompt(Close))
  press(w, "escape")
  paint(w)
  assert_true(state.panel is Idle)
  assert_true(doc.dirty())
  press(w, "cmd-z")
  assert_false(doc.dirty())
  press(w, "cmd-shift-z")
  assert_eq(doc.editor.text(), article)
  state.settings.appearance = "Dark"
  paint(w, width=392, height=760)
  assert_true(doc.scroll.offset() > 0)
  press(w, "cmd-up")
  paint(w, width=392, height=760, screenshot="mdp-narrow")
  press(w, "cmd-,")
  paint(w, screenshot="mdp-settings")
  assert_true(state.panel is Preferences)
  point(w, 645, 403, "down")
  point(w, 645, 403, "up")
  paint(w)
  assert_false(state.settings.show_line_numbers)
  press(w, "escape")
  paint(w)
  assert_true(state.panel is Idle)
  press(w, "cmd-a")
  w.dispatch_ime_commit("short")
  press(w, "cmd-right")
  press(w, "tab")
  assert_eq(doc.editor.text(), "short  ")
  press(w, "shift-tab")
  assert_eq(doc.editor.text(), "short  ")
}

///|
test "source and preview scroll in both directions" {
  let app = @ui.App::new()
  app.text_system().load_system_fonts() |> ignore
  let w = @ui.Window::new(app)
  let state = start(w, app, default_settings(), false)
  let doc = state.current()
  paint(w)
  w.dispatch_ime_commit(
    Array::makei(30, i => "# Heading \{i}\n\nBody text.").join("\n\n"),
  )
  paint(w)
  press(w, "cmd-up")
  paint(w)
  paint(w)
  assert_true(doc.scroll.max_offset() > 0)
  assert_true(doc.editor.scroll.max_offset() > 0)
  let wheel = (x : Float, delta_y : Float) => {
    w.dispatch_mouse_event(
      ScrollWheel({
        position: { x, y: 200, },
        delta_x: 0,
        delta_y,
        modifiers: @ui.Modifiers::none(),
        precise: true,
        touch_phase: Moved,
      }),
    )
  }
  wheel(120, -120)
  paint(w)
  assert_true(doc.scroll.offset() > 0)
  let before = doc.editor.scroll.offset()
  wheel(800, -100)
  paint(w)
  assert_true(doc.editor.scroll.offset() > before)
}

///|
test "file drop, local image, UTF-8 BOM, CRLF and conflict-safe close" {
  let dir = @env.current_dir().unwrap() + "/_build/mdp-drop-\{@env.now()}"
  @fs.create_dir(dir)
  defer (@fs.remove_dir(dir) catch { _ => () })
  let path = dir + "/shore.MARKDOWN"
  let img = dir + "/sunset view.png"
  @fs.write_bytes_to_file(img, @png.encode(@raster.Image::new(4, 4, Rgb8)))
  defer (@fs.remove_file(img) catch { _ => () })
  let original = @utf8.encode(
    "# Bay\r\n\r\n![Sunset](sunset%20view.png)\r\n",
    bom=true,
  )
  atomic_write(path, original, false)
  defer (@fs.remove_file(path) catch { _ => () })
  let app = @ui.App::new()
  let w = @ui.Window::new(app)
  let state = start(w, app, default_settings(), false)
  paint(w)
  let paths = [img, path]
  let position = @ui.Point::{ x: 420, y: 120, }
  w.dispatch_file_drop(Entered(paths~, position~))
  paint(w)
  w.dispatch_file_drop(Submit(paths~, position~))
  paint(w)
  app.wait_background()
  paint(w)
  let doc = state.current()
  assert_eq(doc.path, Some(path))
  assert_false(doc.show_editor)
  assert_false(doc.dirty())
  assert_eq(doc.saved.bytes(), original)
  assert_eq(w.image_size(File(img)), Some((4, 4)))
  press(w, "cmd-a")
  press(w, "cmd-c")
  assert_eq(app.read_clipboard(), Some("Bay\n\nSunset"))
  press(w, "cmd-shift-e")
  paint(w)
  w.dispatch_ime_commit("Intro\n")
  press(w, "cmd-s")
  assert_false(doc.dirty())
  assert_true(
    @fs.read_file_to_bytes(path).has_prefix(
      @utf8.encode("Intro\r\n# Bay\r\n", bom=true),
    ),
  )
  w.dispatch_ime_commit("Change")
  @fs.write_string_to_file(path, "Changed on disk")
  press(w, "cmd-w")
  press(w, "enter")
  assert_true(state.panel is Overwrite(_, Close))
  press(w, "escape")
  assert_true(doc.dirty())
  assert_eq(@fs.read_file_to_string(path), "Changed on disk")
  state.execute("new", w)
  state.current().editor.replace("Another unsaved tab")
  state.execute("quit", w)
  assert_true(state.panel is Prompt(Quit))
  state.discard(Quit, w)
  assert_true(state.panel is Prompt(Quit))
  assert_eq(state.current().editor.text(), "Another unsaved tab")
  state.save(Quit, w)
  assert_true(state.panel is Path(true, Quit))
  state.write(dir + "/missing/x.md", Quit, false, w)
  assert_true(state.panel is Message(_, _))
  assert_false(state.quitting)
  assert_true(state.current().dirty())
}

///|
test "settings sanitize ranges while keeping other choices" {
  let s = parse_settings(
    @json.parse(
      (
        #|{"appearance":"Dark","preview_font_size":720,"tab_size":-2,"soft_wrap":false,"window_size":[0,0],"editor_font_family":"  "}
      ),
    ),
  )
  assert_eq(s.appearance, "Dark")
  assert_eq(s.editor_font_family, "Monospace")
  assert_eq(s.preview_font_size, 32)
  assert_eq(s.tab_size, 1)
  assert_eq(s.window_size, (320, 260))
  assert_false(s.soft_wrap)
  assert_eq(markdown_path("/dir.name/file"), "/dir.name/file.md")
  assert_eq(markdown_path("/dir.name/file.txt"), "/dir.name/file.txt")
}

///|
test "persist preferences with an empty home and reload a later change" {
  let home = @env.current_dir().unwrap() + "/_build/mdp-home-\{@env.now()}"
  @fs.create_dir(home)
  defer (@fs.remove_dir(home) catch { _ => () })
  let library = home + "/Library"
  let support = library + "/Application Support"
  let dir = support + "/mdp-moonbow"
  let path = dir + "/settings.json"
  defer (@fs.remove_dir(library) catch { _ => () })
  defer (@fs.remove_dir(support) catch { _ => () })
  defer (@fs.remove_dir(dir) catch { _ => () })
  defer (@fs.remove_file(path) catch { _ => () })
  let settings = default_settings()
  for size in [17, 21] {
    settings.editor_font_size = size
    ignore(settings.persist(dir~))
    let saved = parse_settings(@json.parse(@fs.read_file_to_string(path)))
    assert_eq(saved.editor_font_size, size)
  }
  let before = Json(settings)
  let other = parse_settings(before)
  other.soft_wrap = false
  other.editor_font_size = 18
  ignore(other.persist(dir~, previous=before))
  settings.window_size = (810, 490)
  ignore(settings.persist(dir~, previous=before))
  let merged = parse_settings(@json.parse(@fs.read_file_to_string(path)))
  assert_eq(merged.window_size, (810, 490))
  assert_eq(merged.editor_font_size, 18)
  assert_false(merged.soft_wrap)
}

///|
test "preview dragging copies visible words and navigation follows headings" {
  let app = @ui.App::new()
  app.text_system().load_system_fonts() |> ignore
  let w = @ui.Window::new(app)
  let state = start(w, app, default_settings(), false)
  let doc = state.current()
  doc.editor.replace(
    "# Turtle Bay\n\n[Jump](#more-notes)\n\n" +
    Array::make(24, "A paragraph.").join("\n\n") +
    "\n\n## More notes",
  )
  state.execute("toggle", w)
  paint(w)
  point(w, 23, 80, "down")
  point(w, 208, 80, "move")
  point(w, 208, 80, "up")
  paint(w)
  press(w, "cmd-c")
  assert_eq(app.read_clipboard(), Some("Turtle Bay"))
  state.follow("#more-notes", w)
  assert_eq(doc.scroll.offset(), doc.scroll.max_offset())
  assert_true(doc.scroll.offset() > 0)
}
