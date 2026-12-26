# mdp

Markdown 编辑与预览工具。

> 本项目用 [Moonbow](https://github.com/xlz-star/moonbow)（mb）框架改写自 [ehamiter/mdp](https://github.com/ehamiter/mdp)。原版使用 Rust 和 GPUI，这一版使用 MoonBit。

## 功能

- 打开文件默认只看预览，`Cmd/Ctrl+Shift+E` 显示或隐藏源码编辑器，两边同步滚动
- 多标签页，查找和替换，最近打开的文件
- 可以调整外观、字体、字号、缩进、行号和自动换行

## 运行

先安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)、Node.js 和系统的 C 编译器，然后在仓库根目录执行：

```sh
moon run main
moon run main -- README.md   # 直接打开文件
```

偏好设置存在系统配置目录的 `mdp-moonbow` 下。

项目使用 Moonbow 0.13。装了它的命令行工具 [mb](https://github.com/xlz-star/moonbow/tree/main/cli)（0.14.0 以上）的话，也可以用：

```sh
mb run     # 运行
mb build   # 打包成桌面应用，macOS 上是 _build/macos/release/ 里的 .app
```

目前只在 macOS 上验证过构建、测试和运行。`cmd/` 下有安卓、iOS、鸿蒙的入口代码，但没有配套的原生工程，还不能直接打包。

## 和原版的关系

基于原版的 [6368a4fa](https://github.com/ehamiter/mdp/tree/6368a4fa) 版改写。编辑器、滚动同步、文档管理、偏好设置和系统集成都是重新实现的，配置目录和原版分开。没有包含原版的图标、主题和 Edlo 字体。

这是独立维护的改写版，这一版的问题请提到本仓库，不要打扰原作者。

## 许可证

MIT，与原版相同，原作者的版权声明见 [LICENSE](LICENSE)。依赖的许可证见 [NOTICE](NOTICE) 和 [licenses/](licenses/)。
