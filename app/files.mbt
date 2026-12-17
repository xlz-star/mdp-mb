///|
/// 移植自 Eric Hamiter 的 ehamiter/mdp 6368a4fa（MIT）。
/// 使用独立的偏好目录，避免影响原版应用。
#derive(ToJson)
priv struct Settings {
  mut appearance : String
  mut show_editor_on_open : Bool
  mut show_line_numbers : Bool
  mut soft_wrap : Bool
  mut tab_size : Int32
  mut editor_font_size : Int32
  mut preview_font_size : Int32
  mut editor_font_family : String
  mut preview_font_family : String
  mut window_size : (Int32, Int32)
  recent_files : Array[String]
}

///|
fn default_settings() -> Settings {
  {
    appearance: "System",
    show_editor_on_open: false,
    show_line_numbers: true,
    soft_wrap: true,
    tab_size: 2,
    editor_font_size: 13,
    preview_font_size: 15,
    editor_font_family: "Monospace",
    preview_font_family: "System",
    window_size: (1120, 760),
    recent_files: [],
  }
}

///|
fn family(name : String) -> String {
  match name {
    "System" => ""
    "Monospace" => @text.monospace
    _ => name
  }
}

///|
fn[T : FromJson] setting(
  values : Map[String, Json],
  key : String,
  default : T,
) -> T {
  guard values.get(key) is Some(value) else { return default }
  @json.from_json(value) catch {
    _ => default
  }
}

///|
fn parse_settings(json : Json) -> Settings {
  let s = default_settings()
  guard json is Object(v) else { return s }
  let theme = setting(v, "appearance", s.appearance)
  if theme == "Dark" || theme == "Light" {
    s.appearance = theme
  }
  s.show_editor_on_open = setting(
    v,
    "show_editor_on_open",
    s.show_editor_on_open,
  )
  s.show_line_numbers = setting(v, "show_line_numbers", s.show_line_numbers)
  s.soft_wrap = setting(v, "soft_wrap", s.soft_wrap)
  s.tab_size = setting(v, "tab_size", s.tab_size).clamp(min=1, max=8)
  s.editor_font_size = setting(v, "editor_font_size", s.editor_font_size).clamp(
    min=9,
    max=32,
  )
  s.preview_font_size = setting(v, "preview_font_size", s.preview_font_size).clamp(
    min=9,
    max=32,
  )
  s.editor_font_family = setting(v, "editor_font_family", s.editor_font_family)
  s.preview_font_family = setting(
    v,
    "preview_font_family",
    s.preview_font_family,
  )
  if s.editor_font_family.trim().is_empty() {
    s.editor_font_family = "Monospace"
  }
  if s.preview_font_family.trim().is_empty() {
    s.preview_font_family = "System"
  }
  let (width, height) = setting(v, "window_size", s.window_size)
  s.window_size = (
    width.clamp(min=320, max=6000),
    height.clamp(min=260, max=4000),
  )
  for path in setting(v, "recent_files", s.recent_files) {
    if @fs.path_exists(path) && !s.recent_files.contains(path) {
      s.recent_files.push(path)
    }
    if s.recent_files.length() == 10 {
      break
    }
  }
  s
}

///|
fn home() -> String {
  @env.get_env_var("HOME").unwrap_or_else(() => {
    @env.get_env_var("USERPROFILE").unwrap_or(".")
  })
}

///|
fn settings_dir() -> String {
  if @desktop.mac {
    home() + "/Library/Application Support/mdp-moonbow"
  } else {
    @env.get_env_var("XDG_CONFIG_HOME").unwrap_or(home() + "/.config") +
    "/mdp-moonbow"
  }
}

///|
fn load_settings() -> Settings {
  parse_settings(
    @json.parse(@fs.read_file_to_string(settings_dir() + "/settings.json")),
  ) catch {
    _ => default_settings()
  }
}

///|
pub fn initial_size() -> (Float, Float) {
  let (width, height) = load_settings().window_size
  (Float::from_int(width), Float::from_int(height))
}

///|
fn ensure_directory(dir : String) -> Unit raise {
  if @fs.path_exists(dir) {
    return
  }
  let parent = dirname(dir)
  if parent != dir {
    ensure_directory(parent)
  }
  @fs.create_dir(dir) catch {
    err => if !@fs.path_exists(dir) { raise err }
  }
}

///|
fn Settings::persist(
  self : Settings,
  dir~ : String = settings_dir(),
  previous? : Json,
) -> Json raise {
  ensure_directory(dir)
  let path = dir + "/settings.json"
  let current = Json(self)
  let output = if previous is Some(Object(before)) &&
    current is Object(changes) &&
    @fs.path_exists(path) {
    // 只合并本窗口实际修改的字段，避免旧窗口调整大小时覆盖别处修改的选项。
    let latest = parse_settings(@json.parse(@fs.read_file_to_string(path)))
    guard Json(latest) is Object(values) else { fail("Invalid settings") }
    for key, value in changes {
      if before.get(key) == Some(value) {
        continue
      }
      if key == "recent_files" && self.recent_files.get(0) is Some(file) {
        let recent = latest.recent_files
        recent.retain(item => item != file)
        recent.insert(0, file)
        if recent.length() > 10 {
          ignore(recent.pop())
        }
        values[key] = Json(recent)
      } else {
        values[key] = value
      }
    }
    Json::object(values)
  } else {
    current
  }
  atomic_write(path, @utf8.encode(output.stringify(indent=2)), true)
  current
}

///|
fn basename(path : String) -> String {
  let p = path
    .rev_find("/")
    .unwrap_or(-1)
    .max(path.rev_find("\\").unwrap_or(-1))
  path[p + 1:].to_owned()
}

///|
fn dirname(path : String) -> String {
  let p = path
    .rev_find("/")
    .unwrap_or(-1)
    .max(path.rev_find("\\").unwrap_or(-1))
  if p < 0 {
    "."
  } else if p == 0 {
    "/"
  } else {
    path[:p].to_owned()
  }
}

///|
fn absolute(path : String) -> String {
  if path.has_prefix("~/") {
    home() + path[1:].to_owned()
  } else if path.has_prefix("/") ||
    path.has_prefix("\\") ||
    (path.length() > 2 && path[1] == ':') {
    path
  } else {
    @env.current_dir().unwrap_or(".") + "/" + path
  }
}

///|
fn is_markdown(path : String) -> Bool {
  let name = basename(path)
  guard name.rev_find(".") is Some(index) && index > 0 else { return false }
  ["md", "markdown", "mdown", "mkd", "mkdn", "mdtext"].contains(
    name[index + 1:].to_owned().to_lower(),
  )
}

///|
fn markdown_path(path : String) -> String {
  if basename(path).rev_find(".").unwrap_or(0) == 0 {
    path + ".md"
  } else {
    path
  }
}

///|
/// 在目标目录创建临时文件，短写或替换失败时保留原文件。
/// 此前不存在的文件若在对话框关闭后出现，也不会被覆盖。
fn atomic_write(
  path : String,
  contents : Bytes,
  overwrite : Bool,
) -> Unit raise {
  guard !path.contains_char('\u0000') else { fail("Invalid file name") }
  let temp = dirname(path) + "/.mdp-\{@hex.encode(@env.rand(12).unwrap())}.tmp"
  let f = @fs.create(temp, allow_existing=false, permission=0o600)
  errdefer (@fs.remove_file(temp) catch { _ => () })
  {
    defer f.close()
    f.write(contents)
    f.sync()
  }
  if !@desktop.publish(temp, path, overwrite) {
    fail(
      "Could not replace the file. Check permissions, file type and destination.",
    )
  }
}

///|
priv struct TextFile {
  text : String
  bom : Bool
  newline : String
}

///|
fn read_document(path : String) -> TextFile raise {
  guard !path.contains_char('\u0000') && @fs.is_file(path) else {
    fail("Choose a regular file.")
  }
  let data = @fs.read_file_to_bytes(path)
  let bom = data.has_prefix(b"\xef\xbb\xbf")
  let content = @utf8.decode(data, ignore_bom=true)
  guard !content.contains_char('\u0000') else {
    fail("Binary files cannot be edited as Markdown.")
  }
  let newline = if content.contains("\r\n") {
    "\r\n"
  } else if content.contains_char('\r') {
    "\r"
  } else {
    "\n"
  }
  let text = if newline == "\n" {
    content
  } else {
    content.replace_all(old="\r\n", new="\n").replace_all(old="\r", new="\n")
  }
  { text, bom, newline, }
}

///|
fn TextFile::bytes(self : TextFile) -> Bytes {
  let value = if self.newline == "\n" {
    self.text
  } else {
    self.text.replace_all(old="\n", new=self.newline)
  }
  @utf8.encode(value, bom=self.bom)
}
