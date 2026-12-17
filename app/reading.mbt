///|
/// 保留各渲染块对应的纯文本。表格、嵌套列表和图片按块选择，正文按字形命中。
priv struct ReadBlock {
  text : String
  heading : Int32
  prose : Bool
  mut box : @scene.Bounds
  mut font : @text.TextStyle
}

///|
fn inline_content(nodes : Array[@moonmd.Inline]) -> String {
  let out = StringBuilder()
  for node in nodes {
    match node {
      Text(s) | Code(s) | Html(s) => out.write_string(s)
      Break(_) => out.write_char('\n')
      Link(l) | Image(l) => out.write_string(inline_content(l.content))
      Emphasis(parts) | Strong(parts) | Strike(parts) =>
        out.write_string(inline_content(parts))
      FootnoteRef(note) => out.write_string("[\{note.number}]")
    }
  }
  out.to_string()
}

///|
fn readable(block : @moonmd.Block) -> String {
  match block {
    Heading(h) => inline_content(h.content)
    Paragraph(items) => inline_content(items)
    Html(html) => if html.has_prefix("<!--") { "" } else { html }
    Quote(children) => children.map(readable).join("\n")
    Footnote(note) => note.blocks.map(readable).join("\n")
    Code(code) => code.text.trim_end(chars="\n\r").to_owned()
    Break => ""
    List(list) =>
      list.items.map(item => item.blocks.map(readable).join("\n")).join("\n")
    Table(table) => {
      let rows = [table.head.map(inline_content).join("\t")]
      for row in table.body {
        rows.push(row.map(inline_content).join("\t"))
      }
      rows.join("\n")
    }
  }
}

///|
fn read_block(
  text : String,
  heading~ : Int32 = 0,
  prose~ : Bool = false,
) -> ReadBlock {
  {
    text,
    heading,
    prose,
    box: @scene.Bounds::new(0, 0, 0, 0),
    font: @text.TextStyle::new(),
  }
}

///|
fn ReadBlock::style(
  self : ReadBlock,
  font : @text.TextStyle,
) -> @text.TextStyle {
  if self.heading == 0 {
    return font
  }
  let scale = match self.heading {
    1 => 1.55F
    2 => 1.32F
    3 => 1.15F
    _ => 1.0F
  }
  let font_size = (font.font_size * scale).round()
  { ..font, font_size, weight: 600, line_height: (font_size * 1.4).round(), }
}

///|
fn slug(text : String) -> String {
  let out = StringBuilder()
  for c in text.to_lower() {
    if c.is_whitespace() {
      out.write_char('-')
    } else if c == '-' || c == '_' || !c.is_ascii_punctuation() {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
fn Preview::jump(
  self : Preview,
  anchor : String,
  scroll : @ui.ScrollHandle,
) -> Bool {
  for i, block in self.blocks {
    if block.heading > 0 && slug(block.text) == anchor.to_lower() {
      scroll.scroll_to((self.tops[i] - 12).min(scroll.max_offset()))
      return true
    }
  }
  false
}

///|
fn ReadBlock::offset(self : ReadBlock, pt : @ui.Point, w : @ui.Window) -> Int32 {
  if !self.prose {
    return if pt.y < self.box.y + self.box.height * 0.5 {
      0
    } else {
      self.text.length()
    }
  }
  let layout = w
    .text_system()
    .layout(self.text, self.font, wrap_width=self.box.width)
  layout.index_for_position(pt.x - self.box.x, pt.y - self.box.y)
}

///|
fn Preview::hit(
  self : Preview,
  point : @ui.Point,
  w : @ui.Window,
) -> (Int32, Int32) {
  let mut i = 0
  while i + 1 < self.blocks.length() && self.blocks[i + 1].box.y <= point.y {
    i += 1
  }
  (i, self.blocks[i].offset(point, w))
}

///|
fn Preview::select_all(self : Preview) -> Unit {
  if self.blocks.last() is Some(last) {
    self.anchor = (0, 0)
    self.cursor = (self.blocks.length() - 1, last.text.length())
  }
}

///|
fn Preview::selected(self : Preview, i : Int32) -> (Int32, Int32) {
  let (a, b) = if self.anchor <= self.cursor {
    (self.anchor, self.cursor)
  } else {
    (self.cursor, self.anchor)
  }
  if i < a.0 || i > b.0 || a == b {
    return (0, 0)
  }
  (
    if i == a.0 {
      a.1
    } else {
      0
    },
    if i == b.0 {
      b.1
    } else {
      self.blocks[i].text.length()
    },
  )
}

///|
fn Preview::copy(self : Preview, app : @ui.App) -> Unit {
  let pieces = []
  for i, block in self.blocks {
    let (a, b) = self.selected(i)
    if b > a {
      pieces.push(block.text[a:b].to_owned())
    }
  }
  if !pieces.is_empty() {
    app.write_clipboard(pieces.join("\n\n"))
  }
}

///|
fn Preview::paint_selection(
  self : Preview,
  i : Int32,
  window : @ui.Window,
) -> Unit {
  let (a, b) = self.selected(i)
  guard a < b else { return }
  let block = self.blocks[i]
  let box = block.box
  let color = @scene.rgba(0x579cf34fU)
  if block.prose {
    let layout = window
      .text_system()
      .layout(block.text, block.font, wrap_width=box.width)
    for r in layout.range_bounds(a, b) {
      window.paint_quad(
        @scene.Bounds::new(box.x + r.x, box.y + r.y, r.width, r.height),
        background=color,
      )
    }
  } else {
    window.paint_quad(box, background=color)
  }
}

///|
fn Preview::selectable(self : Preview, pane : @ui.Div) -> @ui.Div {
  if self.blocks.is_empty() {
    return pane
  }
  pane
  .on_mouse_down(Left, (event, w, _) => {
    let pos = self.hit(event.position, w)
    self.dragging = true
    if w.click_count() >= 2 {
      self.anchor = (pos.0, 0)
      self.cursor = (pos.0, self.blocks[pos.0].text.length())
    } else {
      if !event.modifiers.shift {
        self.anchor = pos
      }
      self.cursor = pos
    }
    w.refresh()
  })
  .on_mouse_move((event, w, _) => {
    if self.dragging {
      self.cursor = self.hit(event.position, w)
      w.refresh()
    }
  })
}
