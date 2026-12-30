# SilkScroll

macOS 鼠标平滑滚动与侧键手势工具，纯 Swift + AppKit 编写，无第三方依赖。

基于 [smoothscroll-rs](https://github.com/thekindofme/smoothscroll-rs) 的功能与轻量化设计用 Swift 复写，平滑滚动算法复用自 [Mos](https://github.com/Caldis/Mos)，并补充了鼠标侧键短按与四向拖拽手势。只接管普通鼠标滚轮，不影响触控板和 Magic Mouse。

静置 CPU 占用 0%，物理内存约 10 MB。

## 功能

**滚轮**
- Mos 平滑插值算法，支持 60–120Hz 屏幕自适应与亚像素累加
- 独立反转鼠标滚轮方向
- 左键点击立即停止惯性滚动
- 修饰键：`Option` 5 倍加速、`Shift` 转为横向滚动、`Command` 临时跳过平滑

**侧键**（Button 3 / Button 4，中键透传）
- 默认短按：后退 (`⌘[`)、前进 (`⌘]`)
- 默认按住拖动：上滑调度中心、下滑应用程序窗口、左滑右侧桌面、右滑左侧桌面
- 可自定义各动作、触发阈值，以及反转左右切桌面方向

**其他**
- 菜单栏快速开关、隐藏图标（重新启动应用即可恢复）
- 支持开机自启动（`SMAppService`）

## 默认滚动参数

| 参数 | 默认值 | 范围 |
| --- | --- | --- |
| Step | `33.6` | `10.0 – 100.0` |
| Speed | `2.70` | `1.00 – 5.00` |
| Duration | `4.35` | `1.00 – 5.00` |
| DeadZone | `1.00` | 固定 |

## 安装

需要 macOS 13 或更高版本。

从 [Releases](https://github.com/ALing-lab/SilkScroll/releases) 下载最新版本的 `SilkScroll-v*.zip`，解压后将 `SilkScroll.app` 拖入「应用程序」打开。

首次运行需授予权限：`系统设置 → 隐私与安全性 → 辅助功能`，勾选 `SilkScroll` 后会自动生效。

> 未经过 Apple 公证。首次打开如果提示无法验证开发者，在「系统设置 → 隐私与安全性」中点击「仍要打开」。

## 从源码构建

需要 Xcode Command Line Tools（Swift 6）：

```bash
./scripts/bundle.sh
```

打包产物位于 `dist/SilkScroll.app`（脚本会自动生成应用图标）。

运行测试：

```bash
swift test
```

## 致谢

- [Mos](https://github.com/Caldis/Mos) — 复用的平滑滚动算法
- [smoothscroll-rs](https://github.com/thekindofme/smoothscroll-rs) — 复写的功能与轻量化设计

## License

[MIT](LICENSE)
