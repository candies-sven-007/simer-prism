# 网页版 Gemini（98% 额度）+ GitHub Actions 完整落地手册

## 第一步：把打包好的脱敏源码包上传给网页 Gemini
直接把 `dist\simer_web_gemini_pack.zip`（已自动剔除所有密钥/密码/二进制缓存）拖进网页版 Gemini 对话框（如网页不支持直接解 zip，可解压 `docs\web_gemini_pack\` 后按轮次上传对应文件）。

> **绝对安全**：包内不含 `simer_win_keys.h`、`simer_shield_keys.h`、`simer_api_secret.key`、`my_simer.jks` 或任何隐私密钥。

---

## 第二步：按 5 轮顺序投喂网页 Gemini（每轮输出完整文件，不截断）

### 第 1 轮（Task 1 + Task 2：HCT 主题引擎 + 洁净室 GLSL 液态玻璃 + 核心控件）
复制发送：
```text
请先阅读我上传包中的：
- docs/superpowers/specs/2026-12-10-simer-prism-v020-v134-design.md
- docs/superpowers/plans/2026-12-10-simer-prism-v020-v134.md
- pubspec.yaml 与 lib/ui/simer_theme.dart

严格规则：
1. 100% 闭源洁净室实现，严禁引用或拷贝 chen08209/prism_ui 的任何 GPL 代码；只允许 Flutter 3.50.1 SDK（内置 RoundedSuperellipseBorder）与 material_color_utilities (Apache-2.0)。
2. 每个文件必须输出完整可编译代码，不要省略或写“此处略”。

现在请完成【Task 1 和 Task 2】，逐文件输出完整代码：
1. pubspec.yaml（版本升 0.2.0+2，加 material_color_utilities，注册 shaders/simer_glass.frag 与 shaders/simer_sparkle.frag）
2. lib/ui/prism/prism_tokens.dart
3. lib/ui/prism/prism_hct.dart
4. lib/ui/prism/prism_theme.dart
5. lib/services/ui_prefs_store.dart
6. lib/ui/simer_theme.dart（新增 SimerPalette.fromPrism 兼容桥）
7. shaders/simer_glass.frag
8. shaders/simer_sparkle.frag
9. lib/ui/prism/prism_glass.dart（无 GPU/flutter test 下自动降级 Canvas 不抛异常）
10. lib/ui/prism/prism_surface.dart
11. lib/ui/prism/prism_list.dart
12. lib/ui/prism/prism_switch.dart
13. test/prism_theme_test.dart
14. test/prism_components_test.dart
```

### 第 2 轮（Task 3：120Hz 物理导航 + 自适应抽屉 + 双端主壳）
复制发送：
```text
继续按计划完成【Task 3】，参考包里的 lib/ui/simer_fluid_tab_bar.dart 与 lib/main.dart：
- 完整保留 SimerAnatomicalIcons 的 14 个矢量微动效和 Vo-WiFi 1.5dp 流光环。
- 断点 width < 600 用 3 栏悬浮液态底栏 PrismNavigationDock（订阅 | Simer | 工具，带 Vo-WiFi 活跃离开保护弹窗）+ 底部跟手 PrismSnapSheet。
- 断点 width >= 600 用 4 项可折叠侧边栏 PrismNavigationSidebar（Simer | 订阅 | EasyEUICC | 工具，56dp↔224dp）+ 右侧 440dp PrismSideSheet。

请逐文件输出完整代码：
1. lib/ui/prism/prism_dock.dart
2. lib/ui/prism/prism_sidebar.dart
3. lib/ui/prism/prism_segmented.dart
4. lib/ui/prism/prism_sheets.dart
5. lib/main.dart
6. windows/runner/main.cpp（居中 1180x760）
7. test/prism_navigation_test.dart
```

### 第 3 轮（Task 4：4 个业务页全面迁移到 SimerPrism + 主题工作室）
复制发送：
```text
继续按计划完成【Task 4】，参考包里 lib/ui/tabs/ 下原有 4 个页面源码：
- 保留 271 张官方国旗 WebP（SimerCountryFlag）、国家背景卡、6 步 Vo-WiFi 进度条、+86 DialGuard 硬拦截。
- 所有二级弹窗改用 showPrismSheet（手机端底部 SnapSheet，桌面端右侧 SideSheet），下载 eSIM 支持剪贴板 LPA: 自动识别。
- tools_tab.dart：手机端第 1 项高亮放置「EasyEUICC (lpac 引擎)」推入全屏 EasyEuiccPage；新增「外观与 Prism 主题」分组（8 个预设种子色 + 自定义 hex + 4 风格 vivid/tinted/soft/monochrome + 深浅色 + 液态玻璃档位 + 减弱动态）。

请逐文件输出完整代码：
1. lib/ui/tabs/simer_vowifi_tab.dart
2. lib/ui/tabs/easy_euicc_tab.dart
3. lib/ui/tabs/subscriptions_tab.dart
4. lib/ui/tabs/tools_tab.dart
5. test/widget_test.dart
6. test/visual_render_test.dart
```

### 第 4 轮（Task 5：跨平台 SimerPlatform + UsimReader 纯逻辑通道 OMAPI）
复制发送：
```text
继续按计划完成【Task 5】，参考包里 lib/native/simer_ffi.dart、lib/core/app_paths.dart、lib/vowifi/usim_reader.dart、lib/vowifi/vowifi_controller.dart：
- Windows 端 100% 保持 simer_core.dll 同步路径零回归。
- Android 端加密与三层 Shield 走 libsimer_core.so 同名 FFI 符号，读卡/LPAC/音频/前台服务/SAF 走 MethodChannel('com.amandaus.simer/native')。
- UsimReader 新增 logicalChannelOnly 模式（选项 1B）：内置 OMAPI 跳过 MF 3F00 与 EF_DIR，直开 USIM AID A0000000871002 逻辑通道并自动叠加 CLA 通道位；遇 SecurityException 抛出 UsimAccessDeniedException('OMAPI_SECURITY_DENIED')。
- SimerPlatform.withHardwareLock 串行锁：切 eSIM 前若 Vo-WiFi 活跃先断开、清缓存 AID、执行冷复位。

请逐文件输出完整代码：
1. lib/native/simer_platform.dart
2. lib/native/simer_ffi.dart
3. lib/core/app_paths.dart
4. lib/vowifi/usim_reader.dart
5. lib/vowifi/vowifi_controller.dart
6. test/usim_omapi_and_platform_test.dart
```

### 第 5 轮（Task 6：Android 1.3.4 原生 C Core + Java 桥接 + Gradle）
复制发送：
```text
继续按计划完成【Task 6】，参考包里 android_ref/ 中的 LpacBridge.java、OmapiBridge.java、UsbCcidTransport.java、LpacEngine.java 与 simer_shield_crypto.h，以及 .github/workflows/build-simer.yml：
- applicationId = "com.amandaus.simer", versionName = "1.3.4", versionCode = 10304, minSdk = 28, targetSdk = 35, abiFilters = arm64-v8a。
- signingConfig 仅从环境变量读取 SIMER_KEYSTORE_PATH / SIMER_KEYSTORE_PASS / SIMER_KEY_ALIAS / SIMER_KEY_PASS。
- simer_android_core.c：复用 simer_shield_crypto.h（ChaCha20-Poly1305/SHA-256），补齐轻量纯 C AES-CBC/GCM、SHA-1/512、MD5、HMAC、/dev/urandom，支持 simer_android_set_cert_sha256 校验后再派生云端分片密钥（单次编译，不加 LSPosed 静默崩溃看门狗）。
- OmapiBridge 扩展多 AID 逻辑通道（支持 USIM AID）并返回结构化 OMAPI_SECURITY_DENIED。
- SimerVoWiFiForegroundService（选项 2A）：Android 15 合规，默认 connectedDevice，仅通话中且已授 RECORD_AUDIO 时动态叠加 microphone；高优先级来电通知；onTaskRemoved() 通知 Dart 主动断开 Vo-WiFi。

请逐文件输出完整代码：
1. android/app/build.gradle.kts
2. android/app/src/main/AndroidManifest.xml
3. android/app/src/main/res/xml/usb_device_filter.xml
4. android/app/src/main/cpp/CMakeLists.txt
5. android/app/src/main/cpp/gen_android_keys.py
6. android/app/src/main/cpp/simer_android_core.c
7. android/app/src/main/java/com/amandaus/simer/euicc/OmapiBridge.java
8. android/app/src/main/java/com/amandaus/simer/SimerAudioBridge.java
9. android/app/src/main/java/com/amandaus/simer/SimerVoWiFiForegroundService.java
10. android/app/src/main/java/com/amandaus/simer/MainActivity.java
```

---

## 第三步：配置私有 GitHub 仓库 + Actions Secrets 一键出包

1. 在 GitHub（`candies-sven-007`）建一个 **Private** 仓库（例如 `simer-prism`），把本机 `simer-windows`（已含 `.github/workflows/build-simer.yml`）推上去（确认 `simer_win_keys.h`、`simer_android_keys.h`、`*.jks`、`*.key` 未被追踪）。
2. 在仓库 `Settings → Secrets and variables → Actions` 新增 5 个 Secret（本机用 PowerShell 转 Base64 复制，绝不入代码）：
   - `SIMER_API_SECRET_KEY`：`D:\Projects\simer-keystore\simer_api_secret.key` 文件内容
   - `SIMER_KEYSTORE_B64`：运行 `[Convert]::ToBase64String([IO.File]::ReadAllBytes('D:\Projects\simer-keystore\my_simer.jks')) | Set-Clipboard` 得到的单行 Base64
   - `SIMER_KEYSTORE_PASS`：`my_simer.jks` 仓库密码
   - `SIMER_KEY_ALIAS`：`mykey`
   - `SIMER_KEY_PASS`：`mykey` 密钥密码
3. 把 `simhub-my-fork\native_lpac\out\libsimer_lpac.so` 复制到 `android\app\src\main\jniLibs\arm64-v8a\libsimer_lpac.so`，推送后在 **GitHub Actions** 直接下载构建好的：
   - `Simer_Windows_0.2.0_x64.zip`
   - `Simer_1.3.4.apk`（已签名 + `--obfuscate` 混淆 + `apksigner` 自动验签）
