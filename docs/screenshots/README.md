> **v1.4**：单主题「苹果白色玻璃」。截图现为 `style-01-white-glass.png`（+ `preview.html`、`render-report.json`）；v1.3 的 `cine` / `glass` 截图已删除。

# MusicIsland · 两套视觉风格复刻截图

本目录是 SPEC v1.3 要求的「两套风格 1:1 复刻预览」产出。所有色值 / 圆角 / 字号 /
间距 / 装饰层参数均取自工程源码，未另起美术风；本次只新增 `docs/screenshots/` 与
`tools/render_style_previews.py`，未修改任何 `.swift` 工程文件。

## 一、文件清单

| 文件 | 说明 |
|---|---|
| `preview.html` | 自包含复刻页（内联 CSS / JS / SVG，无外部资源、无外部字体请求）。浏览器直接打开即可查看。 |
| `styles-compare.png` | 总对比图：表头 + 两套风格整行 + 脚注。 |
| `style-01-cine.png` | 胶片沙龙 · 单行图（含风格信息列、展开岛、紧凑/极简、锁屏卡、主界面）。 |
| `style-02-glass.png` | 液态玻璃 · 单行图。 |
| `render-report.json` | 渲染脚本输出的审计数据：MarqueeText 宽度实测 + 每张 PNG 尺寸 / 字节数。 |
| `../../tools/render_style_previews.py` | Playwright 渲染脚本（可重复运行）。 |

## 二、token 真值来源清单

复刻页里的每个取值都能在以下源码中找到出处：

| 源码文件 | 提供的取值 |
|---|---|
| `Shared/IslandTheme.swift` → `IslandStyles.palette(_:)` | 两套风格的 `fill` 三段渐变、`accent / primary / secondary / faint / strokeTop / strokeBottom`、`cornerRadius`、`serif`、`strongWeight`；`IslandTheme.marqueeSpeed`（27 / 30 pt/s）；`displayName` / `subtitle` 文案。 |
| `MusicIslandLiveActivity/ThemeStyles.swift` → `ThemeSurface` | 装饰层：cine 径向暗角 + 上下遮幅线 + 琥珀内描边；glass 高光椭圆 + 反光斜条 + 内层高光线 + 渐变外描边。`Typography` 字体构建规则（衬线倾向 / 标题字重）。 |
| `MusicIslandLiveActivity/IslandExpandedView.swift` | 展开态 371 宽、内边距 14、封面 44×44 r10、间距 10、歌名 13pt、当前句 16pt、下一句 12pt、右上时钟 12pt、底部 2pt 进度行（间距 10、6pt 发光）、剩余时间 11pt。 |
| `MusicIslandLiveActivity/IslandCompactViews.swift` | 紧凑态 126×37 胶囊；左 20×20 r6 封面 + 3pt 播放圆点（offset 2,-2）；右 12×12 进度环（底环 1.5pt faint、进度弧 2pt accent、-90° 起、7pt 音符）；极简态 4 根 1.5pt 竖条、间距 2、高度 `5×(1+0.2·sin(t·2.4+i·0.9))`。 |
| `MusicIslandLiveActivity/LockScreenLyricsView.swift` | 锁屏卡 341 宽、内边距 16、`minHeight 132`；封面 56×56 r12、间距 12；歌名 15pt、歌手 12pt；当前句 17pt、下一句 12pt；区块间距 12。 |
| `MusicIslandLiveActivity/MarqueeText.swift` | 双份文本并排、gap 24；文本宽 > 容器宽 +1 才滚动；首尾各 12pt 渐变遮罩；偏移 `-(t·speed) mod (textWidth+gap)`。 |
| `MusicIsland/RootView.swift` | 主界面背景竖向渐变 (0.075,0.075,0.09)→(0.04,0.04,0.05)；大标题 34pt bold；卡片 padding 18、R22、白 5% 底 + 白 8% 描边；歌词行距 16、可视高 240；当前行 2×16 accent 竖条 + 16pt semibold；设置入口 44×44 r12；底部按钮 h54、R18、App AccentColor `#EDB85C`。 |
| `MusicIsland/ThemeGalleryView.swift` | 画廊卡宽 168、padding 14、R20；选中描边 palette.accent 1.5px；迷你预览高 88、圆角 = `palette.cornerRadius`、strokeTop 1px；内部分别 24×24 r6 色块、13pt 歌名、10pt 等宽时间、12pt 预览句、faint 长条 + 40×2 accent 条。 |

### 色值对照（源码 RGB → CSS 取值）

| 风格 | fill（三段） | accent | primary | 圆角 | 字体 / 标题字重 | 速度 |
|---|---|---|---|---|---|---|
| cine | `#211710 → #120D09 → #050403` | `#EDB85C` | `#F7E8D1`（secondary 55%） | 22 | 衬线 / semibold 600 | 27 |
| glass | `#1A2433 → #0D141F → #05080D` | `#8CDBFF` | `#fff` 96%（secondary 55%） | 24 | 无衬线 / bold 700 | 30 |

## 三、字体替代

本机为 Linux 环境，没有 Apple 字体，复刻页按 SPEC §12.1 做了近似替代（图上脚注已标注）：

- iOS SF Pro（无衬线）→ `Noto Sans CJK SC`
- iOS New York（衬线）→ `Noto Serif CJK SC`
- 字重映射：regular 400 / medium 500 / semibold 600 / bold 700。

## 四、演示数据（两套一致）

- 歌名「晚风经过的信号塔」｜歌手「陈屿」｜专辑「城市夜航」｜时长 252s｜进度 67s
- 已播 `1:07`，剩余 `3:05`，progress ≈ 0.2659
- 当前句（超宽、触发滚动）：「我把整座城市的霓虹 都折成一句最温柔的晚安」
- 下一句：「窗外的风 替我说了晚安」
- 封面为演示用 SVG「黄昏信号塔」抽象封面，两套风格等比复用，不属于主题 token。

MarqueeText 截图取滚动周期 **28%** 的中间态：`offset = -0.28 × (textWidth + 24)`。
渲染脚本会在控制台 / `render-report.json` 中输出每个 Marquee 的实测 `textWidth` 与容器宽，
用于确认超宽行确实进入滚动分支。

## 五、如何重新生成

前置：Python 3、Playwright、Pillow；浏览器可执行文件 `/usr/local/bin/chromium`（Chromium 146）。

```bash
cd MusicIsland
python3 tools/render_style_previews.py
```

脚本会：
1. 读取同目录 `preview.html`（`file://` 打开，`networkidle` 后等待 400ms 让字体稳定）；
2. 实测并打印每个 Marquee 的文本宽 / 容器宽 / 是否滚动；
3. 对 `#board` 截总对比图，对 `#row-01`、`#row-02` 截两张单行图；
4. 写入 `render-report.json`，并用 Pillow 输出每张 PNG 的像素尺寸与字节数。

截图倍率 `device_scale_factor = 2`，保证文字锐利。

## 六、复刻页相对源码的预览性调整（不影响 token 取值）

- 主界面为 ScrollView，真机首屏只露出可视区域；复刻页为让「当前播放 / 歌词 / 画廊 / 设置」
  四段都在一张手机画幅内可见，适当收紧了卡片间距与歌词列表可视高度（源码：区块间距 28、
  歌词可视高 240）。色值、字号、圆角、组件尺寸仍按源码。
- 画廊共两张卡（cine / glass）：cine 行内 cine 选中、glass 未选；glass 行内 glass 选中、cine 未选。
- 紧凑态进度环内的音符用 `♪` 字符近似 SF Symbols `music.note`；齿轮、Chevron、停止图标为
  内联 SVG 近似。
