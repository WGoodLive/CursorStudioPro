# CursorStudio Pro (macOS Native)

纯苹果原生（`Swift 6` + `SwiftUI` + `AppKit` + `CoreGraphics` + `ScreenCaptureKit`）开发的 **macOS 自定义鼠标主题与交互动效工坊**。融合了 **系统级硬件光标零延迟换肤** 与 **Mac Cursor Pro 思路的实时交互动效层**。

## 核心特性

1. **双引擎零延迟架构**
   - **底层 `SkyLight` 硬件指针引擎**：将高清 Retina 指针帧直接注册至 macOS `WindowServer`，跨所有应用与浏览器**零输入延迟**原生触发悬停、拖拽、文本、窗口拉伸与多帧加载动画；启动首次换肤前自动持久化备份原生指针（`~/Library/Application Support/CursorStudioPro/SystemCursorBackup.cape`），随时一键无损还原。
   - **顶层 `Cursor Pro` 穿透动效引擎**：高帧率点击穿透悬浮层（`ignoresMouseEvents = true`、`sharingType = .none`），支持 **圆环 / 苹果超椭圆 (Squircle) / 菱形跟随光环**、**左/右键语义双色扩散波纹与按压弹性缩放**、**按住拖拽彗星尾迹**、**打字/静止自动隐身（0% 空闲 CPU）**、**快速左右晃动聚光找回鼠标 (Beg for Attention)**，以及按需开启的 **快捷键实时局部放大镜（平滑 / 像素锐利双模式）**。

2. **开箱预装 5 套高人气开源鼠标主题（每套覆盖 26 类动作 / 49 个系统指针槽位）**
   - **Bibata Modern Ice (冰白圆润)** — `ful1e5/Bibata_Cursor`
   - **Bibata Modern Classic (曜石黑)** — `ful1e5/Bibata_Cursor`
   - **Catppuccin Mocha (莫兰迪暗夜)** — `catppuccin/cursors`
   - **Phinger Cursors Dark (极客精绘)** — `phisch/phinger-cursors`
   - **Capitaine Cursors (现代扁平)** — `keeferrourke/capitaine-cursors`
   - 支持直接拖拽导入外部 **Mousecape `.cape`**（含多分辨率与纵向动画雪碧图自动切帧）或 **GitHub/Linux `Xcursor` 主题压缩包 (`.tar.xz` / `.tar.gz` / `.tar.bz2` / `.zip`) 与目录**。

3. **内置「鼠标全动作实时演练场」**
   - 软件内直接提供链接 Hover (`PointingHand`)、抓手拖拽块 (`OpenHand` → `ClosedHand`)、文本 `IBeam`、左右/上下拉伸、十字准星、禁放区、拖拽复制与双色点击波纹交互卡片。

## 构建、测试与运行（无需安装完整版 Xcode，仅需 Command Line Tools）

```bash
# 1. 运行全量自动化单元测试（20 项测试）
swift test --enable-swift-testing --disable-xctest

# 2. 重新拉取/打包 5 套热门开源鼠标主题（可选，已内置于 Resources/Themes/）
./scripts/install_popular_themes.sh

# 3. 编译 Release 正式版并签名打包独立应用 dist/CursorStudioPro.app
./scripts/build_app.sh

# 4. 启动应用
open dist/CursorStudioPro.app
```

> **提示**：如果你曾在「系统设置 → 辅助功能 → 显示 → 指针」中自定义过系统指针填充/轮廓颜色，请点击“重置颜色”，以免系统无障碍染色覆盖自定义主题贴图。
