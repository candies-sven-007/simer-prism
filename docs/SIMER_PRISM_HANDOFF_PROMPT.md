# Simer Prism（Windows 0.2.0 & Android 1.3.4）跨会话/网页 AI 完整交接包

> **安全声明**：本文件不含任何密钥、密码、API 密钥明文或个人敏感号码，可直接安全投喂给本地 Claude/GPT 新会话或网页版 Gemini。

---

## 一、推荐用法：在 Antigravity 新开 Claude / GPT 会话（100% 周额度可用）

新开对话后选 **Claude 或 GPT 模型**，直接复制下方整段话发送即可无缝接棒：

```text
请继续执行 Simer Windows 0.2.0 与 Android 1.3.4 的统一重构开发，工作目录为：
C:\Users\11638\.gemini\antigravity\scratch\simer-windows

先完整阅读以下两份已由用户确认定稿的文档，再严格按计划从 Task 1 到 Task 7 连续执行（每完成一个 Task 跑通对应测试后再进入下一个）：
1. 设计方案：C:\Users\11638\.gemini\antigravity\scratch\simer-windows\docs\superpowers\specs\2026-12-10-simer-prism-v020-v134-design.md
2. 实施计划：C:\Users\11638\.gemini\antigravity\scratch\simer-windows\docs\superpowers\plans\2026-12-10-simer-prism-v020-v134.md

核心硬约束（绝不可违反）：
- 零 GPL-3.0 代码：严禁 import 或拷贝 chen08209/prism_ui 源码；SimerPrism 必须洁净室自研（仅用 Flutter SDK BSD + material_color_utilities Apache-2.0 + 自写 GLSL shaders/simer_glass.frag 与 simer_sparkle.frag）。
- 手机端 (<600dp) 用 3 栏悬浮液态底栏（订阅 | Simer | 工具，EasyEUICC 放工具第 1 项）；桌面端 (>=600dp) 用 4 项可折叠侧边栏（Simer | 订阅 | EasyEUICC | 工具）；完整保留 lib/ui/simer_fluid_tab_bar.dart 里的 14 个矢量微动效与流光环。
- Android 1.3.4（versionCode=10304，com.amandaus.simer，arm64-v8a，minSdk=28，targetSdk=35）复用 D:\DevEnv\android-sdk（含 ndk\28.2.13676358）与 simhub-my-fork\native_lpac\ 现有 OmapiBridge / UsbCcidTransport / LpacEngine / libsimer_lpac.so / simer_shield_crypto.h；内置 OMAPI 卡槽同步支持纯逻辑通道 Vo-WiFi（选项 1B）；前台通知保活+高优先级来电通知+划掉多任务断开（选项 2A）；干净初始化不迁旧库（选项 3A）。
- 保留 +86 DialGuard 硬拦截、1.3.3 零全量本地预设库云端三层容灾；严禁改动 SIMHub_23.57(1)_base.apk 与 Simer_1.3.3.apk；严禁打印或入库任何 keystore/密钥内容（simer_win_keys.h 与 simer_android_keys.h 保持 gitignored）。
- 双端 Release 均开启 --obfuscate --split-debug-info；Windows 0.2.0 交付前必须先停掉运行中的 Simer.exe，并在已连接的 Alcorlink USB Smart Card Reader 0（ESTKme Essential）上实测通过 Vodafone DE (26202) 与 Globe PH (51502) Vo-WiFi 注册。
```

---

## 二、备选用法：如果交给网页版 Gemini 辅助生成代码

网页版 Gemini 无法直接读写硬盘、编译或测试硬件，最省力的用法是让它**只写纯 Dart UI & GLSL 着色器模块（Task 1～Task 4）**，然后把产出文件粘贴回项目，再用本地代理做 Android NDK/Java 集成和编译测试。

**上传附件清单（直接拖进网页 Gemini 对话框）**：
1. `docs\superpowers\specs\2026-12-10-simer-prism-v020-v134-design.md`
2. `docs\superpowers\plans\2026-12-10-simer-prism-v020-v134.md`
3. `pubspec.yaml`
4. `lib\ui\simer_theme.dart`
5. `lib\ui\simer_fluid_tab_bar.dart`
6. `lib\main.dart`

**配套网页 Gemini 首条指令（可复制）**：
```text
我已上传 Simer Windows 0.2.0 & Android 1.3.4 的定稿设计方案、实施计划与当前 UI 源码。
本机环境：Flutter 3.50.1 / Dart 3.14.0（内置 RoundedSuperellipseBorder）。

严格约束：
1. 100% 闭源洁净室实现，严禁引入或抄袭 chen08209/prism_ui 的任何 GPL 代码，只允许用 Flutter SDK 与 material_color_utilities (Apache-2.0)。
2. 完整保留 simer_fluid_tab_bar.dart 中的 14 个矢量图标微动效（SimerAnatomicalIcons）和 Vo-WiFi 流光环。
3. 手机端 (<600dp) 3 栏悬浮液态玻璃底栏（订阅 | Simer | 工具），桌面端 (>=600dp) 4 项可折叠侧边栏（Simer | 订阅 | EasyEUICC | 工具）。

请按计划先输出 Task 1 和 Task 2 的全部完整文件代码（每个文件标明相对路径，不要省略代码，不要用占位符）：
- lib/ui/prism/prism_tokens.dart
- lib/ui/prism/prism_hct.dart
- lib/ui/prism/prism_theme.dart
- lib/services/ui_prefs_store.dart
- shaders/simer_glass.frag
- shaders/simer_sparkle.frag
- lib/ui/prism/prism_glass.dart
- lib/ui/prism/prism_surface.dart
- lib/ui/prism/prism_list.dart
- lib/ui/prism/prism_switch.dart
- test/prism_theme_test.dart
- test/prism_components_test.dart
```

---

## 三、本机关键路径与现状速查

| 项目 | 路径 / 现状 |
| :--- | :--- |
| **主工程（Flutter 3.50.1）** | `C:\Users\11638\.gemini\antigravity\scratch\simer-windows` |
| **旧 Android 参考仓（勿改基座与 1.3.3）** | `C:\Users\11638\.gemini\antigravity\scratch\simhub-my-fork` |
| **已有可复用 Android 原生资产** | `simhub-my-fork\native_lpac\out\libsimer_lpac.so`、`native_lpac\simer_shield_crypto.h`、`native_lpac\java\com\amandaus\simer\euicc\{LpacBridge,OmapiBridge,UsbCcidTransport,LpacEngine}.java`、`extra_assets\app_icon\res\` |
| **Android 工具链** | SDK：`D:\DevEnv\android-sdk`（`build-tools\36.0.0`、`ndk\28.2.13676358`、`cmake`）；JDK：`D:\DevEnv\jdk-17` |
| **签名与密钥位置（仅本机读取，勿外泄）** | `D:\Projects\simer-keystore\my_simer.jks`（`alias=mykey`，SHA-1 `e8bcb00049c723baeab83084bafb5cfe791b3a69`）、`simer_api_secret.key` |
| **本地实测硬件** | `Alcorlink USB Smart Card Reader 0`（ESTKme Essential，内含已实测通过的 Vodafone DE `26202` 与 Globe PH `51502`） |
| **当前基线状态** | Windows `0.1.0` 全部 `12/12` 单测 PASS，Vodafone DE & Globe PH 真卡端到端 Vo-WiFi 注册均已验证通过 |
