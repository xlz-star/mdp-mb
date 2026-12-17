///|
/// 每项记录块顶对应的源码行号和实测纵坐标。
priv struct Preview {
  markdown : @markdown.Markdown
  lines : Array[Int32]
  tops : Array[Float]
  source_tops : Array[Float]
  blocks : Array[ReadBlock]
  mut anchor : (Int32, Int32)
  mut cursor : (Int32, Int32)
  mut dragging : Bool
}

///|
fn Preview::new(source : String) -> Preview {
  let markdown = @markdown.Markdown::new(source)
  let document = @moonmd.parse(source, flavor={ ..@moonmd.gfm, breaks: true, })
  let blocks = []
  let lines = []
  let spans = document.lines()
  for i, block in document.blocks() {
    guard spans.get(i) is Some(span) else { break }
    let first = span.first - 1
    // Moonbow 0.5.2 每 60 行代码对应一个 render_item。
    match block {
      Code(code) => {
        let chunks = code.text.trim_end(chars="\n\r").split("\n")
        let mut part = []
        let mut line = first
        for piece in chunks {
          if part.length() == 60 {
            lines.push(line)
            blocks.push(read_block(part.join("\n")))
            line += 60 + (if line == first && code.fenced { 1 } else { 0 })
            part = []
          }
          part.push(piece.to_owned())
        }
        lines.push(line)
        blocks.push(read_block(part.join("\n")))
      }
      Heading(h) => {
        lines.push(first)
        blocks.push(
          read_block(
            readable(block),
            heading=h.level,
            prose=h.content.iter().all(item => item is Text(_)),
          ),
        )
      }
      Paragraph(nodes) => {
        lines.push(first)
        blocks.push(
          read_block(
            readable(block),
            prose=nodes
              .iter()
              .all(item => !(item is Image(_) || item is Html(_))),
          ),
        )
      }
      _ => {
        lines.push(first)
        blocks.push(read_block(readable(block)))
      }
    }
  }
  {
    markdown,
    lines,
    blocks,
    anchor: (0, 0),
    cursor: (0, 0),
    dragging: false,
    tops: Array::make(lines.length(), 0.0F),
    source_tops: Array::make(lines.length(), 0.0F),
  }
}

///|
/// 布局完成后，裁剪区之外的块也会执行预绘制。
priv struct Marker {
  index : Int32
  child : @ui.AnyElement
  document : Document
  origin : Float
}

///|
impl @ui.Element for Marker with fn request_layout(self, window) {
  self.child.request_layout(window)
}

///|
impl @ui.Element for Marker with fn prepaint(self, bounds, window) {
  let doc = self.document
  let preview = doc.preview
  preview.tops[self.index] = bounds.y + doc.scroll.offset() - self.origin
  let block = preview.blocks[self.index]
  block.box = {
    ..bounds,
    y: bounds.y + (if block.heading > 0 { 4 } else { 0 }),
  }
  block.font = block.style(window.text_style().style)
  self.child.prepaint_offset(bounds, 0, 0, window)
}

///|
impl @ui.Element for Marker with fn paint(self, _, window) {
  self.child.paint(window)
  let doc = self.document
  let preview = doc.preview
  preview.paint_selection(self.index, window)
  if self.index == 0 {
    window.on_mouse_event((event, phase, _, _) => {
      if phase is Capture && event is Up(_) {
        preview.dragging = false
      }
    })
  }
  if doc.show_editor && self.index == preview.tops.length() - 1 {
    // 预绘制结束后才能确定两侧的滚动范围，其中包含图片加载引起的变化。
    let before = (doc.editor.scroll.offset(), doc.scroll.offset())
    doc.sync.sync(
      doc.editor.scroll,
      doc.scroll,
      preview.source_tops,
      preview.tops,
    )
    if before != (doc.editor.scroll.offset(), doc.scroll.offset()) {
      window.request_animation_frame()
    }
  }
}

///|
fn Document::preview_pane(
  self : Document,
  width : Float,
  height : Float,
  top : Float,
  palette : Palette,
  settings : Settings,
  on_link : (String, @ui.Window, @ui.App) -> Unit,
) -> @ui.Div {
  let text = self.editor.text()
  if text != self.preview.markdown.source() {
    self.preview = Preview::new(text)
  }
  let preview = self.preview
  if self.show_editor {
    for i, line in preview.lines {
      preview.source_tops[i] = self.editor.line_top(line)
    }
    self.sync.sync(
      self.editor.scroll,
      self.scroll,
      preview.source_tops,
      preview.tops,
    )
  }
  let px = Float::from_int(settings.preview_font_size)
  let style : @markdown.MarkdownStyle = {
    text: palette.fg,
    muted: palette.muted,
    link: palette.accent,
    code: palette.code,
    code_background: palette.hover,
    block_background: palette.panel,
    border: palette.line,
    font_size: px,
    line_height: (px * 1.55).round(),
    code_font_size: px * 0.875,
    code_line_height: (px * 1.35).round(),
    block_gap: px * 0.82,
  }
  let pane = @ui.div()
    .id("preview")
    .w(width)
    .h(height)
    .flex_none()
    .overflow_y_scroll(self.scroll)
  if preview.markdown.item_count() == 0 && !self.show_editor {
    return pane
      .flex_col()
      .justify_center()
      .items_center()
      .text_color(palette.muted)
      .text_size(14)
      .child("This document is empty.")
      .child("Press ⇧⌘E to show the editor.")
  }
  let body = @ui.div()
    .flex_col()
    .flex_none()
    .w(width)
    .px(if width < 360 { 14 } else { 22 })
    .py(18)
    .font_family(family(settings.preview_font_family))
    .text_size(px)
    .line_height(style.line_height)
    .text_color(palette.fg)
  let base_dir = self.path.map(dirname)
  for i in 0..<preview.markdown.item_count() {
    let child = if preview.blocks.get(i) is Some(block) &&
      block.heading > 0 &&
      block.prose {
      let font = block.style(@text.TextStyle::new(font_size=px))
      @ui.div()
      .pt(4)
      .pb(style.block_gap)
      .text_size(font.font_size)
      .line_height(font.line_height)
      .font_weight(font.weight)
      .child(block.text)
      .into_any()
    } else {
      preview.markdown.render_item(i, style, base_dir?, on_link~)
    }
    if i < preview.tops.length() {
      body.child(
        @ui.AnyElement::new(Marker::{
          index: i,
          child,
          document: self,
          origin: top,
        }),
      )
      |> ignore
    } else {
      body.child(child) |> ignore
    }
  }
  preview.selectable(pane.child(body))
}
