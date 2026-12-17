///|
fn main {
  let app = @ui.App::new()
  if app.text_system().load_system_fonts() == 0 {
    println("Moonbow: 没有找到系统字体，文字不会显示")
  }
  let (width, height) = @app.initial_size()
  let options = @host.WindowOptions::new(
    title="mdp",
    width~,
    height~,
    background=@app.background,
  )
  @host.run(app, options, @app.mount_desktop)
  @app.shutdown()
}
