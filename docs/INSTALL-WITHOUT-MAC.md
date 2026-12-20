# 没有 Mac：云端出包 + 手机端自签安装指南

面向只有 iPhone、手边没有电脑的用户。本指南说明如何用 GitHub Actions 在云端编译出未签名 IPA，再在手机上用签名工具重签安装，以及各方式下哪些功能可用、哪些受限。

> 前提：你需要一个 GitHub 账号，能把本仓库上传到自己的 GitHub 账号下（公共或私有仓库均可）。

## 1. 三条安装路线速览

| 路线 | 代表工具 | 签名有效期 | 同时自签 App 数量 | 是否需要电脑 | 适合场景 |
|---|---|---|---|---|---|
| 免费 Apple ID + 手机端签名 | Feather、ESign | 7 天，到期需续签 | 每台设备最多 3 个 | 不需要，全程手机操作 | 临时试用、自己一个人用 |
| SideStore 侧载 | SideStore | 7 天，到期可在手机上续签 | 每台设备最多 3 个 | 首次安装 / 配对需借用一次电脑 | 希望长期手机端续签、不想每次连电脑 |
| 付费开发者账号 | Apple Developer Program（99 美元/年）、TestFlight | 证书 1 年 | 按账号额度 | 可走 TestFlight，无需每周续签 | 长期使用、正式分发 |

免费 Apple ID 只能给本人设备签名，不能分发给他人安装；7 天到期后未续签的 App 会打不开，回到签名工具点一次续签即可恢复。

## 2. 路线 A：GitHub Actions 云端出包

1. 在 GitHub 上 fork 或新建仓库，把本工程全部文件上传上去（保持目录结构不变）。
2. 打开仓库的 **Actions** 标签页，找到 **Build unsigned IPA** 工作流。
3. 点击 **Run workflow**：
   - `bundle_id` 留空则使用默认 `com.lorence.musicisland`；如需换成自己的 Bundle ID，在这里填入（只填主 App 前缀，不带 `.LiveActivity` 后缀，仅允许字母、数字、点、连字符）。
   - `publish_release` 保持勾选，IPA 会同时发布到 Release 页面。
4. 等待 5–10 分钟，runner 在 macOS 环境完成编译、打包。
5. 取包：
   - **Release 页面**：进入仓库 Releases，下载 `build-<运行编号>` 附件 `MusicIsland-unsigned.ipa`；
   - **Artifact**：在对应运行记录的 **Artifacts** 区域下载构件压缩包，解压后得到 IPA。
6. 把 IPA 存到 iPhone 的「文件」App 中，供下一步签名工具读取。

工作流会先跑 `tools/check_project.py` 静态自检，再执行 `xcodebuild archive`（未签名），校验 `MusicIsland.app/PlugIns/MusicIslandLiveActivity.appex` 已嵌入后才打包；未嵌入扩展会直接判失败。

## 3. 手机端签名安装（Feather / ESign 通用步骤）

不同工具界面略有差异，通用流程如下：

1. 打开签名工具，用你的 Apple ID 登录（或导入自己的 `.p12` 证书与 `.mobileprovision` 描述文件）。
2. 从「文件」中导入刚下载的 `MusicIsland-unsigned.ipa`。
3. 在签名选项中确认：主 App 与 `MusicIslandLiveActivity.appex` 扩展**一起被重签**（扩展 Bundle ID 为主 App ID 加 `.LiveActivity` 后缀，也算一个独立 App ID）。
4. 点击签名 / 安装，等待装到桌面。
5. 首次打开前：进入 **设置 › 通用 › VPN 与设备管理**，信任对应开发者证书。
6. 打开 App 使用；免费账号 7 天到期前，回到签名工具点续签即可，无需重新下载 IPA。

## 4. 自签能力对照表（如实说明）

| 能力 | 免费 Apple ID 自签 | 付费开发者账号 | 备注 |
|---|---|---|---|
| Live Activity / 灵动岛 | 可用，前提是签名工具**保留并重签了 Widget 扩展 target** | 可用 | Live Activity 本身没有专门的 entitlement，只依赖主 App Info.plist 的 `NSSupportsLiveActivities` 开关；若签名工具不处理扩展，灵动岛与锁屏卡片都不会出现 |
| App Group（封面、主题偏好共享） | 官方能力表中 App Groups 对免费账号也开放；但 SideStore / AltStore 会把 group 名改成 `group.<原 id>.<TeamID>` 并写入 Info.plist 的 `ALTAppGroups` | 可在开发者后台正常注册 group（group 名全局唯一，可能需要改名） | 本工程 v1.2 起运行时按 `MusicIslandAppGroup` → `ALTAppGroups.first` → 默认值 `group.com.lorence.musicisland` 解析；主 App 能拿到容器。Widget 能否读到同一容器，取决于签名工具是否给扩展的 Info.plist 也写了同样的键 |
| 封面图片 | 受上一条影响 | 正常 | 若签名工具直接剥离了 App Groups entitlement：歌词、主题切换、滚动、灵动岛全部正常（主题 / 歌词 / 滚动都随 Live Activity 的 ContentState 下发）；唯一受影响的是封面——App 写不进共享容器、Widget 读不到文件，灵动岛与锁屏里的封面退化为「强调色块 + 音符」（代码里的 ArtworkThumb fallback），不会崩溃 |
| 后台保活（静音音频 + `audio` 后台模式） | 官方能力表中 Background modes 对免费账号也开放，可用 | 可用 | 受签名有效期约束：7 天到期未续签，App 会打不开；保活本身为实验性方案 |
| 签名有效期 | 7 天 | 证书 1 年；TestFlight 按官方期限 | 免费账号到期需在签名工具中续签 |
| 同时安装数量 | 每台设备最多 3 个自签 App | 按账号额度 | 超出需先移除其他自签 App |
| 分发范围 | 仅本人设备 | 可 TestFlight 分发给测试成员 | 免费签名不能给他人设备安装 |

## 5. 常见问题

- **签名失败 / 描述文件不含 entitlement**：在签名工具里移除 App Groups 能力；或把工程里两份 `.entitlements` 的 `application-groups` 清空后重新跑工作流出包。
- **灵动岛不出现**：确认机型为 iPhone 14 Pro 及以上、系统 iOS 17 及以上；先在 Apple Music 开始播放，再回到 App 点「开启灵动岛歌词」；系统设置中允许该 App 的 Live Activities。
- **安装 7 天后打不开**：免费签名到期，回到签名工具执行续签即可。
- **桌面图标空白**：`AppIcon` 目前是 1024×1024 占位声明、无实际图片，放入一张 1024×1024 的 PNG（或用 SF Symbol 生成图标）后重新出包；图标缺失不影响编译与 Live Activity 功能。
- **封面一直显示色块**：App Group 共享容器未打通（`containerURL(forSecurityApplicationGroupIdentifier:)` 返回 nil，封面存 / 读失败）；主题切换、歌词、滚动不受影响。确认签名工具为扩展也写入了 group 信息。

## 6. 事实来源

- Apple Developer — Supported capabilities (iOS)：https://developer.apple.com/help/account/reference/supported-capabilities-ios/
- SideStore FAQ：https://docs.sidestore.io/docs/faq
- Expo — Apple Developer Program explained: free vs paid：https://expo.dev/blog/apple-developer-program-explained-free-vs-paid
