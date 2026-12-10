# Simer Prism 统一设计方案：Windows `0.2.0` 与 Android `1.3.4`

- **日期**：2026-12-10
- **目标版本**：Windows `0.2.0` (`version: 0.2.0+2`, `Simer.exe`) / Android `1.3.4` (`versionName: 1.3.4`, `versionCode: 10304`, `com.amandaus.simer`)
- **工程主干**：`C:\Users\11638\.gemini\antigravity\scratch\simer-windows\`（扩展支持 `android/` 与 `windows/` 双平台构建）
- **参考视觉体系**：`chen08209/prism_ui` 设计语言（**仅借鉴视觉规范与交互物理，严禁复制或引入任何 GPL-3.0 源码**）

---

## 1. 意图与背景（Intent & Why）

Simer 当前存在双端割裂：
1. **Android `1.3.3`**（`simhub-my-fork`）依赖闭源混淆的 `SIMHub_23.57(1)_base.apk` 打 smali/Java 补丁，难以统一升级到 iOS 27 液态玻璃 + HCT 动态配色体系，且每次 UI 改造都受旧基座制约。
2. **Windows `0.1.0`**（`simer-windows`）已经用 Flutter `3.50.1` 跑通真实硬件（ESTKme Essential + Alcorlink 读卡器）的 eSIM LPAC 管理与 Vodafone DE / Globe PH 端到端 Vo-WiFi 注册，但 UI 仍基于 Material 3 改造件，尚未具备 Prism 风格的液态玻璃折射、超椭圆连续圆角和 4 风格 HCT 动态主题。

本次迭代目标是构建一套**100% 闭源私有、零 GPL 协议传染**的自研设计系统 **`SimerPrism`**，并以统一的 Flutter `3.50.1` + 原生硬件/安全桥接架构，同步交付 **Windows `0.2.0`** 与 **Android `1.3.4`**，在不破坏 1.3.3 云端按需下发防线和真卡 Vo-WiFi 稳定性的前提下，实现双端同源的液态玻璃视觉与 120Hz 物理动效。

---

## 2. 目标、非目标与反目标（Goals / Non-Goals / Anti-Goals）

### Goals
1. **洁净室自研 `SimerPrism` UI 系统**：在观感与交互手感上达到 Prism 设计体系约 **95%** 同级体验（Apache-2.0 HCT 4 风格单色种子主题、Flutter 原生 `RoundedSuperellipseBorder`、自写 GLSL 液态玻璃折射着色器、物理弹簧底栏/侧边栏/分段透镜/水滴开关/跟手抽屉）。
2. **完整保留 1.3.3 自定义微动效与品牌资产**：保留全部 14 个分部件矢量微动效（卡片拉伸、人物点头、气泡弹出、听筒振铃、时钟走针、SIM 芯片闪烁等）、Vo-WiFi 连接中 1.5dp 流光环、271 张官方国旗 WebP 与全球国家卡片背景。
3. **双端同源、因端制宜**：
   - **Android `1.3.4`**：竖屏 3 栏悬浮液态玻璃底栏（`订阅 | Simer | 工具`，EasyEUICC 位于「工具」首项），原生复用 `OmapiBridge`（内置 SIM1/SIM2）、`UsbCcidTransport`（USB CCID 读卡器）与 `libsimer_lpac.so`。
   - **Windows `0.2.0`**：横屏可折叠侧边栏（4 项：`Simer | 订阅 | EasyEUICC | 工具`），2 列主工作区 + 右侧滑出 `SideSheet`。
4. **继承 1.3.3 安全与云端防线**：APK/EXE 均不内置全量 1,394 条运营商预设库，沿用三层云端容灾（Oracle VPS `simer-api` → CF Worker → `.smr1` 离线包 + 24h 本地加密缓存）；密钥与 ChaCha20-Poly1305/HMAC 逻辑留在 C/C++ 原生库；双端 Release 开启 `--obfuscate --split-debug-info`。
5. **Android 包名与签名连续性**：Android `1.3.4` 沿用 `com.amandaus.simer` 及 `D:\Projects\simer-keystore\my_simer.jks`（SHA-1 `e8bcb00049c723baeab83084bafb5cfe791b3a69`），确保 eSTK.me ARA-M 槽位 4 零重新配置即可读写内置 SIM 卡槽。

### Non-Goals
- 本轮**不支持蓝牙（BLE）外部读卡器**（Android 聚焦内置 OMAPI SIM1/SIM2 + USB CCID 读卡器；Windows 聚焦 PC/SC 读卡器）。
- 本轮**不做 `1.3.3` 旧本地数据库自动迁移**（用户确认选项 3A：原地覆盖安装 `1.3.4` 按干净配置启动，重要数据通过 JSON 备份手动导入，旧 `1.3.3` APK 留作回退对照）。
- 本轮**不内置相机实时扫码库**（工程决策：eSIM 下载采用手动输入 `LPA:` 激活码 + 剪贴板自动识别，避免引入 5–10 MB 相机/MLKit 依赖，将 APK 控制在 ~20–24 MB）。
- 本轮**不修改云端后端协议**（`simer-api` 与 CF Worker 接口签名格式保持与 `1.3.3` / `0.1.0` 完全兼容；面向公开发布的服务端账号/设备 Token 限流留在未来发布阶段独立迭代）。
- 本轮**不改动旧 `SIMHub_23.57(1)_base.apk` 和旧 `Simer_1.3.3.apk`**（保留 `1.3.3` 安装包作回退对照）。

### Anti-Goals（绝不可发生）
- **严禁引入任何 GPL-3.0 代码或依赖**（不可 `import prism_ui`，不可拷贝 `prism_ui` 的 `.dart` 或 `.frag` 源码）。
- **严禁削弱 `+86` 限制**：`DialGuard` 对中国内地 `+86` 拨号与短信的硬拦截在双端不可绕过。
- **严禁泄露密钥**：`D:\Projects\simer-keystore\` 密钥文件、`simer_api_secret.key`、`simer_win_keys.h`、`simer_android_keys.h` 绝不入库、不打印日志、不明文落盘。
- **严禁未验证硬件就交付**：Windows `0.2.0` 必须在真实 ESTKme Essential 读卡器上通过 Vo-WiFi 注册回归，Android `1.3.4` 必须完成签名、SHA-1、APK 安装与真机/实测核验（若未接手机则明确声明需用户在魅族 21 实测的项）。

---

## 3. 备选方案与选型结论（Approaches）

在需求讨论阶段对比了三条路线：

| 方案 | 做法 | 取舍 |
| :--- | :--- | :--- |
| **A. 原生复刻** | Windows 用 `prism_ui`，Android 保留旧 `SIMHub` Compose APK 并用原生 AGSL 局部拟真 | Android 最稳，但旧基座主页面控件无法完整统一，双端长期分裂 |
| **B. APK 混合嵌入（Add-to-App）** | 将 Flutter 引擎打进旧 APK，仅子页面跑 Flutter | `LiquidGlass` 无法跨引擎折射下方 Compose 画面，且 APK 膨胀至 ~36 MB |
| **C. 双端统一 Flutter + 自研闭源 `SimerPrism` + 复用 Android 原生硬件层（已选定）** | 一套 Flutter `3.50.1` 代码同步产出 Windows `0.2.0` 与 Android `1.3.4`；UI 层洁净室自研 `SimerPrism`（零 GPL）；Android 端通过 FFI + MethodChannel 复用现有 `libsimer_lpac.so`、`OmapiBridge`、`UsbCcidTransport` | 双端 100% 统一视觉/动效、完全闭源可控、APK 轻巧（~20–24 MB）；Android 端 Vo-WiFi 切换为我们已跑通真卡的自研 Dart 内核，需做好 Android 前台服务与真机回归 |

**用户最终拍板**：
- 选定 **方案 C（自研闭源 `SimerPrism`，不引入 GPL 库）**；
- 手机端底部悬浮液态玻璃栏 **放 3 栏**（`订阅 | Simer | 工具`）；
- **Android 1.3.4 内置 OMAPI 卡槽同步支持 Vo-WiFi（选项 1B）**：改造 `UsimReader` + `OmapiBridge` 走纯逻辑通道，支持配好通配/USIM ARA-M 规则的内置 eSTK 开 Vo-WiFi（普通受限 SIM 自动友好提示不支持）；
- **Android 后台保活与来电策略（选项 2A）**：切后台 / 息屏通过前台通知保持 Vo-WiFi 注册与接短信，来电弹高优先级通知点开接听，划掉多任务卡片主动断开；
- **升级数据策略（选项 3A）**：干净初始化启动，不做旧 `1.3.3` SQLite 自动迁移，保留 JSON 手动导入。

---

## 4. `SimerPrism` 洁净室设计系统规范（`lib/ui/prism/`）

> **合规律条**：本模块仅依赖 Flutter SDK（BSD-3-Clause）与 `material_color_utilities`（Apache-2.0），所有 Dart 组件与 GLSL 着色器均从零独立编写。

### 4.1 色彩与 HCT 动态主题引擎（`prism_hct.dart`, `prism_theme.dart`）
- **输入**：`seedColor`（默认 `#007AFF`，提供 8 个预设色板 + 自定义十六进制色值）、`Brightness`（浅色 / 深色 / 跟随系统）、`SimerColorStyle` 4 风格枚举：
  - `vivid`（鲜明）：高饱和主题强调色 + 极低彩度中性纸面背景（默认）。
  - `tinted`（漫染）：背景与卡片容器柔和渗入种子色相（限制背景色度 `<= 10` 保阅读清晰）。
  - `soft`（柔和）：低饱和莫兰迪色调（TonalSpot 变体）。
  - `monochrome`（极简）：去色相纯黑白灰阶，仅语义状态色保留低彩度提示。
- **语义状态色角色**：独立定义 `success` / `warning` / `error` 及对应 `on*` / `*Soft` 容器色（确保浅/深色下文字对比度 >= 4.5:1）。
- **主题切换动效（`PrismThemeCrossFade`）**：切换明暗、主色或风格时，对当前屏幕捕获一帧 `ui.Image` 快照做 260ms `easeOutCubic` 淡出覆盖，消除闪烁。
- **持久化**：主题设置（`seedColor`、`style`、`themeMode`、`glassQuality`、`reducedMotion`）存入 `AppPaths.file('ui_prefs.json')`。

### 4.2 连续圆角与表面层级（`prism_tokens.dart`, `prism_surface.dart`, `prism_list.dart`）
- **形状**：全面使用 Flutter `3.50.1` 原生 `RoundedSuperellipseBorder`：
  - `xs = 6`, `sm = 10`, `md = 16`, `lg = 20`, `xl = 24`, `listGroup = 26`, `sheet = 28`, `alert = 34`, `pill = 999`。
- **表面四阶层级**：
  - `surface`（画布底色）→ `surfaceCard`（主分组卡片，0.5dp `outlineVariant` 细线）→ `surfaceElevated`（悬浮胶囊/按钮底）→ `surfaceInset`（输入框/进度轨道）。
- **分组列表组件**：
  - `PrismGroupedSection`：26dp 超椭圆外框 + 组标题（可选）+ 自动插入 0.5dp 缩进分隔线的子行。
  - `PrismListRow`：支持 `leading` / `title` / `subtitle` / `trailing` / `onTap`，内置按压高亮与键盘焦点环（桌面端支持悬停微高亮）。
  - `PrismPressSurface`：按压微缩反馈（0.975 弹性缩放）+ 可选自主编写的 `shaders/simer_sparkle.frag` 轻量按压微光。

### 4.3 洁净室 GLSL 液态玻璃引擎（`shaders/simer_glass.frag`, `prism_glass.dart`）
- **架构设计（工程决策）**：
  - `PrismGlassBackdrop`：使用 Flutter `BackdropFilter`（受控 sigma 磨砂模糊 + 饱和度矩阵）与自定义 `FragmentShader`（`shaders/simer_glass.frag`）叠加，在单次渲染 pass 中完成：
    1. **边缘折射与凸面高光**：基于 SDF 圆角矩形距离场计算边缘法线，输出顶部/四周镜面高光带（Rim Specular）与微弱色散边缘（Chromatic Rim Tint）。
    2. **动态透镜模式（Lens Mode）**：用于 `PrismNavigationDock` 选中滑块、`PrismSegmentedBar` 移动滑块与 `PrismSwitch` 拖动圆钮——抬起时增加边缘高光与内阴影对比，产生“清晰玻璃透镜浮于轨道上方”的层次感。
    3. **质量档位（`SimerGlassQuality`）**：`ultra`（全模糊 + GLSL 高光色散，默认） / `standard`（低半径模糊 + 轻量描边） / `off`（减弱动态或低性能回退纯半透明材质，保证测试环境与无 GPU 渲染器零报错）。
  - **测试安全**：在 `flutter test` 或不支持 `FragmentProgram` 的软件光栅环境下自动降级为纯 Canvas 绘制，确保所有 Widget 测试和黄金测试稳定通过。

### 4.4 120Hz 物理动效与核心交互控件
- **14 个分部件微动效与流光环**：完整复用并升级 [simer_fluid_tab_bar.dart](file:///C:/Users/11638/.gemini/antigravity/scratch/simer-windows/lib/ui/simer_fluid_tab_bar.dart) 的 `SimerAnimatedIcon`（14 种图标部件物理动画）和 Vo-WiFi 连接中 1.5dp 旋转流光环（`SweepGradient`）。
- **`PrismNavigationDock`（手机端底部 3 栏悬浮液态玻璃栏）**：
  - 固定 3 栏：`[订阅 | Simer | 工具]`（高度 62dp，底部悬浮距安全区 10dp，最大宽度 360dp 居中）。
  - 交互物理：点击触发临界阻尼弹簧滑移（400ms, bounce 0.15）+ 速度驱动水平果冻拉伸；支持手指在底栏上横向拖滑选 tab，拖过边界触发橡皮筋阻尼回弹；滑块经过图标时通过 `Canvas.clipPath()` 实时切换图标和文字的前景色；`Simer` 图标右上角保留 Vo-WiFi 在线状态绿点/连接中流光。
  - **Vo-WiFi 离开保护**：Vo-WiFi 活跃时点击切换到 `订阅` 或 `工具`，弹出 Prism 风格确认框（继承 1.3.3 保护逻辑，防止误操作导致状态混淆；注意后台 Vo-WiFi 连接本身不断开，仅提示）。
- **`PrismNavigationSidebar`（桌面端左侧可折叠侧边栏）**：
  - 宽度支持 `56dp`（紧凑图标态）↔ `224dp`（展开态）250ms 标准曲线平滑切换，窄窗自动收起为图标态或覆盖层抽屉。
  - 4 个直达导航项：`[Simer | 订阅 | EasyEUICC | 工具]`，选中项带 3dp 垂直指示条（弹簧平滑跟随）与柔和胶囊底色。
  - 底部常驻区：当前读卡器/云端缓存状态胶囊 + 快速主题风格/明暗切换按钮。
- **`PrismSegmentedBar`（顶部分段透镜条）**：
  - 用于 `Simer` 内 5 子栏（`卡片 | 信息 | 通讯录 | 拨号 | 通话`）和 `EasyEUICC` 内 5 子栏（`配置文件 | 通知 | 诊断 | 保号 | VoHive`）。
  - 选中滑块使用液态玻璃透镜样式，支持点击与手指横向拖动；拖动超过阈值时滑块轻度浮起放大并按速度做面积守恒拉伸；与主内容区 `PageView` / 横向滑动手势 1:1 双向绑定。
- **`PrismSwitch`（液态水滴开关）**：
  - 52×32dp 轨道，按下或拖动时圆钮伸展浮起为半透明高光水滴透镜，松手按 `easeOutBack` 弹性落位；支持拖拽过半即翻转。
- **`PrismSnapSheet` / `PrismSideSheet` / `PrismDialog`**：
  - 手机端（`isMobile == true`）：详情、下载 eSIM、系统日志、短信转发、云端容灾等二级面板统一从底部弹出 **手势阻尼吸附抽屉（`PrismSnapSheet`）**，顶部带胶囊抓手，向下拖拽跟手关闭。
  - 桌面端（`isMobile == false`）：同等二级面板统一从右侧滑出 **420–480dp 宽 `PrismSideSheet`**，不遮挡左侧主工作区。

---

## 5. 双端页面布局与功能映射

使用统一响应断点 **`ViewScope(isMobile: width < 600)`**（Android 竖屏自动命中 `isMobile = true`，Windows 桌面默认 `1180×760` 命中 `isMobile = false`）：

### 5.1 Android 手机端 `1.3.4`（`isMobile = true`）
- **底部悬浮 3 栏 `PrismNavigationDock`**：
  1. **订阅（Tab 0）**：卡片总览（保留全球国家卡片背景 WebP + 官方国旗）、快速添加/编辑套餐与到期提醒、顶部浮空 `PrismAppBar`。
  2. **Simer（Tab 1，默认首页）**：
     - 顶部浮空 `PrismAppBar`（左 `Simer` + 实时状态胶囊，右读卡器切换芯片按钮 + 系统日志入口）。
     - 顶部 5 栏液态分段条 `卡片 | 信息 | 通讯录 | 拨号 | 通话`（中部屏幕支持 1:1 左右手势滑切子栏）。
     - **卡片子页**：Vo-WiFi 主控超椭圆卡（官方国旗 + 运营商名 + PLMN/云端来源胶囊 + 液态 `PrismSwitch` + 6 步实时进度条 `解析→IKE→认证→隧道→IMS→就绪`）+ 读卡器硬件信息卡（内置 SIM1/SIM2 OMAPI 与 USB CCID 一键切换、EID、可用空间）+ 当前卡内 eSIM Profile 快速切换列表。
     - **信息 / 通讯录 / 拨号 / 通话子页**：复用已实现的 SMS 收发 + 7 渠道转发、本地通讯录、带 `+86` 硬拦截提示的拨号盘、通话记录与通话中控制面板（静音 / 扬声器 / DTMF / 挂断）。
  3. **工具（Tab 2）**：
     - 顶部高亮分组第 1 项：**`EasyEUICC (lpac 引擎)`** —— 点击推入全屏 `EasyEuiccPage`（顶部 5 栏分段条：`配置文件 | 通知 | 诊断 | 保号 | VoHive`，包含 Profile 下载/启用/删除/备注、SM-DS、自定义 IMEI、通知队列处理、OMAPI & ARA-M SHA-1 诊断、TCP/UDP 出口与 DoH ePDG 探针、保号打卡、VoHive 同步）。
     - 其余分组卡片：`外观与 Prism 主题`（种子色 / 4 风格 / 深浅色 / 液态玻璃档位 / 减弱动态）、`短信转发配置`（7 渠道）、`云端容灾与离线包`（三层链路状态 / 导入 `.smr1` / 清除缓存）、`系统日志`、`关于 Simer 1.3.4`。

### 5.2 Windows 电脑端 `0.2.0`（`isMobile = false`）
- **左侧可折叠 `PrismNavigationSidebar`（4 项）**：`Simer | 订阅 | EasyEUICC | 工具`。
- **`Simer` 主页**：顶部 5 栏 `PrismSegmentedBar` + 右上角刷新读卡 & `+ 下载 eSIM` 按钮；主体双栏布局（左 55% Vo-WiFi 主控 + 参数详情，右 45% 读卡器状态与 eSIM Profile 分组卡片）。
- **`EasyEUICC` / `订阅` / `工具`**：直接内联于右侧主工作区，宽屏采用 2 列分组卡排布，操作面板（下载 eSIM、系统日志、云端配置、短信转发编辑）全部以右侧 `PrismSideSheet` 展开。

---

## 6. 跨平台引擎与 Android 原生硬件/安全融合架构

### 6.1 统一平台抽象层（`lib/native/simer_platform.dart`）
重构现有 `SimerFfi` 为统一接口 `SimerPlatform`（保留 `SimerFfi.instance` 兼容入口或渐进迁移，避免大面积破坏已有测试）：

| 能力域 | Windows `0.2.0` 实现 | Android `1.3.4` 实现 |
| :--- | :--- | :--- |
| **加解密 & 云端 Shield** (`AES-CBC/GCM`, `HMAC-SHA1/256/512/MD5`, `SHA/MD5`, `Rand`, `signRequest`, `openPreset`, `openOfflinePack`, `seal/openCache`) | `dart:ffi` → `simer_core.dll`（Windows CNG + `simer_win_keys.h`） | `dart:ffi` → **`libsimer_core.so`（arm64-v8a，纯 C/NDK 同步 FFI）**，保证 Vo-WiFi ESP 高频加解密零 JNI 开销；复用 `simer_api_secret.key` 编译期分片混淆生成 `simer_android_keys.h`（gitignored） |
| **读卡器 & USIM APDU** (`listReaders`, `open/close`, `getAtr`, `openChannel/closeChannel`, `transmit`, `resetCard`) | `dart:ffi` → `simer_core.dll`（PC/SC `winscard.dll`） | `MethodChannel('com.amandaus.simer/card')` → **扩展复用 `OmapiBridge.java` + `UsbCcidTransport.java`**（USB CCID 走完整 APDU；内置 SIM1/SIM2 OMAPI 扩展支持多 AID 逻辑通道——`ISDR_AID` 走 LPAC，USIM AID `A0000000871002` 走逻辑通道 `SELECT EF_IMSI (6F07)` / `EF_MSISDN (6F40)` / `EF_SMSP (6F42)` / `AUTHENTICATE`，跳过受限的基础通道 `MF 3F00/EF_DIR`；对返回 `SecurityException` 的普通 SIM 返回明确错误码供 UI 友好提示） |
| **eSIM LPAC 引擎** (`chipInfo`, `listProfiles`, `enable/disable/delete/nickname`, `download`, `notifications`) | `dart:ffi` → `simer_core.dll`（静态链入 `lpac`） | `MethodChannel('com.amandaus.simer/lpac')` → **直接复用 `LpacEngine.java` + 现有预编译 arm64 `libsimer_lpac.so`** |
| **语音音频 & DTMF** (`audioStart/Stop`, `readMic`, `writeSpeaker`, `setMute`, `playDtmf`, `listDevices`) | `dart:ffi` → `simer_core.dll`（WinMM） | `MethodChannel('com.amandaus.simer/audio')` + 原生环形缓冲 → Android `AudioRecord` / `AudioTrack`（8kHz/16kHz PCM16，支持听筒/扬声器切换与 `VOICE_COMMUNICATION` 回声消除） |
| **文件选择器 & 本地路径** | Win32 `GetOpenFileNameW` / `LOCALAPPDATA\Simer` | Android SAF `ACTION_OPEN_DOCUMENT` / `ACTION_CREATE_DOCUMENT` + `context.getFilesDir()` |
| **后台保活与来电通知（Android 专属，选项 2A）** | 桌面常驻进程无需额外服务 | Android **`SimerVoWiFiForegroundService`**（`connectedDevice`｜通话时叠加 `microphone` 前台服务类型）：App 切后台/息屏期间保持 IKEv2 NAT-T 保活与 SIP 注册/来信；来电时发送高优先级通知（点开拉起 App 接听，不强占锁屏全屏来电）；用户从多任务划掉卡片时于 `onTaskRemoved()` 主动触发 `VoWiFiController.disconnect()` 并优雅退出服务 |

### 6.2 Android `1.3.4` 工程配置与权限清单（工程决策）
- **目录**：在 `simer-windows/android/` 生成并定制标准 Gradle Android 工程（Kotlin/Java，复用 `D:\DevEnv\android-sdk` + `D:\DevEnv\jdk-17` + NDK）。
- **包名与版本**：`applicationId = "com.amandaus.simer"`，`versionName = "1.3.4"`，`versionCode = 10304`，`minSdk = 28`（Android 9+，涵盖 OMAPI `android.se.omapi`），`targetSdk = 35`，仅打 `arm64-v8a` 控制包体（目标 ~20–24 MB）。
- **签名**：Gradle `release` signingConfig 指向 `D:\Projects\simer-keystore\my_simer.jks`（`alias = mykey`，口令仅通过构建期环境变量注入，绝不硬编码进 `build.gradle` 或任何文件）。
- **权限**：`INTERNET`, `ACCESS_NETWORK_STATE`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_CONNECTED_DEVICE`, `FOREGROUND_SERVICE_MICROPHONE`（通话中切后台继续采集麦克风）, `POST_NOTIFICATIONS`, `WAKE_LOCK`，以及 USB Host `<uses-feature android:name="android.hardware.usb.host" android:required="false" />` 与 `device_filter.xml`（CCID 类 `class="11"`）。
- **编译期安全加固（工程决策）**：
  - 双端 Release 均启用：`--obfuscate --split-debug-info=<build/symbols/...>`。
  - Android 侧 `libsimer_core.so` 在派生云端签名与解密密钥前校验运行时 APK 签名证书 **SHA-256** 与正式 `my_simer.jks` 一致（注：eSTK ARA-M 槽位 4 使用的是同一证书的 SHA-1 `e8bcb00049c723baeab83084bafb5cfe791b3a69`）；采用单次标准 Gradle/CMake 编译，**不启用会误杀 Root/LSPosed 设备的静默崩溃看门狗**。

### 6.3 关键风险与缓解措施
1. **Android 端 `UsimReader` 纯逻辑通道适配（选项 1B 关键点）**：内置 OMAPI 卡槽禁止基础通道且无 `MF 3F00 / EF_DIR` 访问权；`UsimReader` 新增 `logicalChannelOnly` 路径，直接以 USIM AID 前缀 `A0000000871002`（含通过 `SELECT` 部分匹配或标准 3GPP USIM AID 候选列表）打开逻辑通道，再在通道内直接 `SELECT` `6F07` (IMSI)、`6F40` (MSISDN)、`6F42` (SMSP) 与执行 `AUTHENTICATE (88)`；ICCID 若在逻辑通道下不可读，回退采用 LPAC 已读取的当前启用 Profile ICCID，并确保所有 CLA 字节自动叠加逻辑通道号位（`0x00 | ch`）。
2. **Android 端 `OmapiBridge` 同步阻塞与 Flutter UI 线程**：所有 OMAPI/USB/LPAC 调用在 Java 端单线程 `ExecutorService` 执行并异步回调 `MethodChannel.Result`，杜绝 ANR 与主线程卡顿。
3. **Android NDK / C 编译环境**：已确认本机已安装 `D:\DevEnv\android-sdk\ndk\28.2.13676358` 与 `cmake`，可直接编译 `libsimer_core.so`（复用 `simhub-my-fork/native_lpac/simer_shield_crypto.h` 里的纯 C ChaCha20-Poly1305 / SHA-256 逻辑并补齐 AES-CBC/GCM、SHA-1/512、MD5、HMAC）。
4. **Android 端 USIM 并发竞争**：Vo-WiFi 读卡与 EasyEUICC LPAC 共享同一物理读卡器/OMAPI 通道，在 `SimerPlatform` 层加串行操作锁并支持 eSIM 切卡后强制冷复位（USB `ICC_POWER_OFF/ON` 或 OMAPI Session 重建 + settle delay）。
5. **Android 15（`targetSdk = 35`）前台服务启动时序**：`SimerVoWiFiForegroundService` 启动时先以 `FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE` 挂起通知；仅当进入真实语音通话且已获 `RECORD_AUDIO` 权限时才动态叠加 `FOREGROUND_SERVICE_TYPE_MICROPHONE`，防止 `SecurityException`。

---

## 7. 构建、验收与交付物（Verification & Deliverables）

### 7.1 交付物
1. **Windows `0.2.0`**：
   - `build\windows\x64\runner\Release\Simer.exe` + `simer_core.dll`
   - 便携压缩包：`dist\Simer_Windows_0.2.0_x64.zip`（含 `Simer_Offline_Presets.smr1`）
2. **Android `1.3.4`**：
   - 签名混淆安装包：`dist\Simer_1.3.4.apk`（`com.amandaus.simer`, `versionCode=10304`, SHA-1 `e8bcb00049c723baeab83084bafb5cfe791b3a69`）
   - 符号表留存于本地构建目录，不随 APK 分发。

### 7.2 必过验证门禁
1. **单元测试与 UI 渲染测试（`flutter test`）**：覆盖 HCT 4 风格色板与对比度、超椭圆/液态玻璃降级安全、3 栏 Dock / 4 项 Sidebar 响应断点切换、Vo-WiFi 预设选择/Gm IPsec/Digest/`+86` 拦截，全部通过。
2. **Windows `0.2.0` 真机硬件回归**：停止旧 `Simer.exe`，使用已连接的 `Alcorlink USB Smart Card Reader 0`（ESTKme Essential）验证读卡、Profile 列表、Vodafone DE & Globe PH Vo-WiFi 注册至 `VoWiFiStage.registered`，并人工/视觉校验深浅色 + 4 风格主题渲染。
3. **Android `1.3.4` 构建与签名验证**：`apksigner verify --verbose --print-certs` 核验 SHA-1 为 `e8bcb00049c723baeab83084bafb5cfe791b3a69`，确认 `libsimer_lpac.so` + `libsimer_core.so` + `shaders/simer_glass.frag` + `assets/flags/` 均正确打包；若魅族 21 未连接 ADB，则上传至 Google Drive `Simer-Releases`（经用户确认）并列出手机实测清单（OMAPI 内置槽、USB 读卡器、液态玻璃折射与 Vo-WiFi 注册）。

---

## 8. 交由实现阶段自行决定的细节（Left to Builder）
- `SimerPrism` 内部文件拆分粒度与具体的弹簧阻尼微调系数（以 120Hz 顺滑无过冲抖动为准）。
- `shaders/simer_glass.frag` 与 `shaders/simer_sparkle.frag` 的具体 GLSL uniform 布局与渲染缓存策略。
- Android Gradle 版本与 `libsimer_core.so` 中纯 C 加密实现选型（优先复用项目已有的 `simer_shield.c` + 轻量纯 C AES/SHA/MD5 实现，避免引入庞大 OpenSSL 静态库膨胀 APK）。
- `SimerApp` 在测试环境下的注入点与 Golden / Widget 测试用例拆分方式。
