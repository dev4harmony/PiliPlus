# AGENT.md — PiliPlus 鸿蒙分支（`ohos`）架构、底座契约与上游同步指南

> 本文档面向在本仓库（`dev4harmony/PiliPlus`，分支 `ohos`）上进行日常开发、缺陷修复与上游同步的 AI / 人类协作者。
> 本仓库是 **PiliPlus 的纯鸿蒙适配分支**，目标是稳定跟进上游 `bggRGjQaUbCoE/PiliPlus` 并维护鸿蒙（HarmonyOS / OpenHarmony）平台适配层。

---

## 0. 核心速览

- **仓库定位**：只做 **HarmonyOS / OpenHarmony 平台适配**，将上游 `bggRGjQaUbCoE/PiliPlus` 完整带到鸿蒙；**不额外添加与鸿蒙无关的产品特性**，通用业务逻辑尽量贴近上游以缩小同步 diff，鸿蒙适配代码尽量保持自包含、低侵入。
- **上游同步原则（鸿蒙优先分层判定）**：共享层（`lib/`）的新功能与共有修复跟进；平台原生层（`android/`、`ios/`、`windows/`、`linux/`、`macos/`）与平台专属实现（JNI / Win32 / Cocoa / MPRIS / ChromeOS / Wayland / Android 通知栏按钮等）跳过；合并统一使用 **`git merge --no-ff --no-commit <upstream_tag_or_sha>`** 保留双父历史。
- **同步必查文档**：**每次跟进上游同步时，都必须检查本 `AGENT.md` 与 `README.md` / `README.en.md` 是否需要同步更新**（如同步基线、SDK/依赖变化、新增适配差异或构建说明）。
- **SDK 基线**：已升级至 `CPF-Flutter/flutter_flutter` 分支 **`oh-3.47.9-dev`**（`sdk >=3.13.0`、`flutter >=3.47.7`）。**切勿再套用旧 `3.41.9` / `3.44.9` 的降级做法**（如把 `Future.pause` 降级为 `Future.delayed`、退回 `sdk >=3.12.2` 或跳过 `nativeapi` / `window_manager 0.6`）。
- **安全红线**：
  1. **严禁修改 Flutter SDK 与 OpenHarmony SDK 目录**（上游私有 SDK 补丁 API 全部在应用层等价替换，见 §5.2）；
  2. **严禁把本机私有配置入库**（`ohos/build-profile.json5`、`.vscode/settings.json`、`.vscode/env.json`）；`ohos/entry/src/main/ets/plugins/GeneratedPluginRegistrant.ets` 仅在增删鸿蒙插件时按需更新入库，日常提交**禁止使用 `git commit -a`** 以免误带入；
  3. **`pubspec.lock` 不要随意删除重建**（见 §5.1）。

---

## 1. 仓库拓扑、同步基线与环境

### 1.1 远端与分支

| 角色 | 仓库 / 说明 |
| --- | --- |
| 交付组织仓 | `https://github.com/dev4harmony/PiliPlus.git`（交付分支 `ohos`） |
| 产品上游 | `https://github.com/bggRGjQaUbCoE/PiliPlus.git`（同步来源，分支 `main` / 版本 tag） |
| 同步 / 修复工作流 | 基于 `ohos` 切独立特性或同步分支（如 `feat/sync-upstream-<ver>`、`fix/ohos-<topic>`），验证通过后提 PR |

### 1.2 当前同步基线（每次完成上游大版本同步后更新）

| 项 | 当前值 | 说明 |
| --- | --- | --- |
| 已同步上游基线 | `tag: 2.2.2-pre3`（`948adfe5b`） | 以鸿蒙 `4f9be5566`（含 PR #238）为第一父提交，合并自 `20f6f0228` 起的 39 个上游提交 |
| 下轮同步起点 | `948adfe5b..upstream-bgg/main` | `upstream-bgg` 指向产品上游 `bggRGjQaUbCoE/PiliPlus` |
| 应用包名 | `com.example.piliplus` | 定义于 `ohos/AppScope/app.json5` |

### 1.3 构建环境

| 项 | 值 |
| --- | --- |
| 鸿蒙 Flutter SDK | `CPF-Flutter/flutter_flutter` 分支 `oh-3.47.9-dev`（Dart `3.13.x` / Flutter `3.47.9+ohos-*`） |
| `pubspec.yaml` 环境约束 | `sdk: ">=3.13.0"`、`flutter: ">=3.47.7"`。`.fvmrc` 标记 `3.47.9`，构建 HAP 须使用上述鸿蒙分支 |
| CI Workflows | `.github/workflows/pr_check.yml`（PR 静态检查/构建）、`.github/workflows/release.yml`（打 tag 自动发布） |
| 代码规范 | 见 `analysis_options.yaml`：启用 `trailing_commas: preserve`、`always_use_package_imports`、`always_declare_return_types`，`lib/grpc/bilibili/**` 与 `lib/**/*.g.dart` 排除分析 |

---

## 2. 应用架构与鸿蒙适配层目录

### 2.1 共享 Dart 架构速览

- **状态与路由（GetX）**：使用 `bggRGjQaUbCoE/getx` fork；页面统一采用 `lib/pages/<feature>/{controller.dart,view.dart}` 结构，路由注册在 `lib/router/app_pages.dart`，全局单例在 `lib/main.dart` 初始化。
- **网络与模型**：`lib/http/init.dart`（`Request` 单例 + Dio + 可选 HTTP/2）、`lib/http/*.dart` 返回密封类 `LoadingState<T>`（`Loading` / `Success` / `Error`）；新模型在 `lib/models_new/`，gRPC 生成物在 `lib/grpc/bilibili/`（勿手改）。
- **多账号与持久化**：`lib/utils/accounts/` 管理多账号 Cookie 与拦截器；本地存储经 `GStorage`（Hive，`lib/utils/storage.dart`）与键名 `lib/utils/storage_key.dart`，业务层统一通过 `Pref`（`lib/utils/storage_pref.dart`）读写。
- **播放器与服务**：`lib/plugin/pl_player/` 基于 `media_kit`；后台/锁屏播控、下载与定时关闭等长生命周期服务在 `lib/services/`（`service_locator.dart`）。

### 2.2 鸿蒙适配层完整边界

平台分支判断统一使用 `OS.isHarmony`（来自 `os_type` 包）或 `PlatformUtils`（`lib/utils/platform_utils.dart`）。以下路径为鸿蒙核心平台资产，同步上游时以本仓为准：

```text
ohos/
  entry/src/main/cpp/mpv_compat.cpp               # libmpvcompat.so（低版本系统缺少 API 20/musl 符号时启动白屏兜底）
  entry/src/main/ets/common/
    AppRestart.ets / AppRestartWatchdog.ets       # 显存看门狗（手机保留窗口重启；平板/2in1 退出再拉起）
    BackgroundTask.ets / PlaybackStateStore.ets   # 后台长时任务对账与重启播控快照
    MotionHand.ets / MpvCompat.ets / biliApi.ets  # 智感握姿、原生兼容层加载
  entry/src/main/ets/window/
    DeviceForm.ets                                # 设备形态与折叠状态判定（含 Pura X 规则）
    WindowState.ets / WindowChrome.ets / WindowTitleBar.ets / SystemBars.ets
  entry/src/main/ets/plugins/HarmonyChannel.ets   # MethodChannel('harmonyChannel') 原生端实现
packages/
  cnativeapi/                                     # cnativeapi build hook ohos 短路 shim（必留）
  file_picker/                                    # file_picker -> file_picker_ohos 桥接 shim（必留）
lib/harmony_adapt/
  harmony_channel.dart                            # Dart 侧通道桥接
  continuation.dart                               # 跨设备接续（视频/直播/音频/专栏）
  shell_bars_observer.dart                        # 原生 HDS 顶/底栏三通道显隐
  appearance/appearance_sync.dart                 # 深色模式同步
  device/{device_form,horizontal_layout_mode}.dart
  orientation/{harmony_orientation,orientation_policy}.dart
  window/{content_fullscreen,system_bars,window_bridge,window_facts}.dart
lib/plugin/pl_player/
  models/{ohos_hdr_output,hdr_peak_nits}.dart     # HDR 渲染路径判定与峰值亮度
  utils/player_rebuild_queue.dart                 # 渲染路径切换串行重建队列
lib/pages/setting/widgets/hdr_settings_dialog.dart
lib/services/media_kit_state.dart                 # libmpv 加载失败降级标记
lib/common/widgets/native_top_spacer.dart         # HDS 顶栏占位与 NativeTopRefreshIndicator
lib/common/utils/status_bar_tap.dart              # 状态栏透明命中区回顶
lib/plugin/pl_player/widgets/top_inset_padding.dart
lib/utils/{screenshot,image_memory_cleaner}.dart
.vscode/{tasks.json,build_env.dart}
.github/workflows/{pr_check.yml,release.yml}
```

> 注：早期文档提到的 `lib/media_kit_adapt/` 已清理；详见 `docs/` 下各设计文档（`HDR.md`、`harmony-app-restart-watchdog.md`、`harmony-playback-state-store.md` 等）。

---

## 3. 鸿蒙核心底座不变式（改动与合并前必读）

以下 4 组机制是本仓最容易在同步上游或改 Bug 时回归的底座设计契约：

### 3.1 屏幕方向、折叠屏与横屏适配

- **单决策点**：所有方向策略必须收敛到 `OrientationPolicy`（`lib/harmony_adapt/orientation/orientation_policy.dart`）与原生 `DeviceForm.ets`（`portraitForm` / `horizontalLayout`），`ohos/entry/src/main/module.json5` 静态方向保持 `unspecified`；严禁在页面零散调用 `SystemChrome.setPreferredOrientations` 绕过策略。
- **Pura X 系列折叠屏特殊语义**：大折叠 / 阔折叠的 `FoldDisplayMode` 中内屏是 `FULL`、外屏是 `MAIN`（小折叠才是内屏 `MAIN`、外屏 `SUB`），必须结合 `FoldStatus` 把「`MAIN` + 非展开态」按外屏处理；退出横屏全屏需发一次临时转竖屏并等窗口真正回到竖屏后再切非全屏布局。
- **横屏适配模式与设置页**：横屏适配支持自适应 / 强制启用 / 强制禁用（自适应按设备形态与折叠状态实时判定），`FabSideGate.landscapeAdapt`（`lib/common/widgets/scaffold/side_fab_layout.dart`）必须实时读取而不能缓存启动旧值；鸿蒙设置页保持隐藏「默认全屏方向」「倾斜角度阈值」等不适用项，并保留「鸿蒙特色功能」（含「智感旋转」「应用接续」锁定说明项）。
- **`pl_player/utils/fullscreen.dart`**：保留鸿蒙 content-fullscreen 分支与退出全屏超时保护，不直接覆盖为上游纯桌面 `WindowController` 实现。
- **多播放页共用播放器**。保留 PR #238 的页面可见性、自动全屏定时器取消、帧后复核和返回页按真实窗口方向重算。只有可见的当前播放页能改写方向或切换全屏，离线首帧在注册 `playOwner` 前同步解析。普通页面覆盖时，仅仍同时持有 `playOwner` 和 `sourceOwner` 的页面可响应后台切集。片源进入队头后再转交归属，离页、切集和重建后需复核在途操作的有效性。

### 3.2 HDR 输出与播放器重建队列

- **渲染路径判定**：`OhosHdrOutput` 是全仓唯一 HDR 判定消费方（对接 `VideoQuality.isHDR`）；内嵌与全屏 HDR 走 XComponent 平台视图（`usePlatformView: true` + `ohosHdrMode` + `ohosHdrTargetPeak`），系统画中画与 SDR 退回纹理路径。
- **串行重建**：所有涉及销毁/重建 `Player` 的操作（`setDataSource`、进出系统 PiP、修改「匹配视频亮度」/「HDR 峰值亮度」）一律排入 `PlayerRebuildQueue`（`lib/plugin/pl_player/utils/player_rebuild_queue.dart`），严禁并行 `dispose` 同一播放器。
- **启动白屏兜底**：`main.dart` 中 `MediaKit.ensureInitialized()` 必须保留 `try/catch` + `mediaKitReady` 标记，配合原生 `libmpvcompat.so` 防止低版本系统缺符号导致 `runApp` 前白屏。

### 3.3 原生沉浸光感（HDS）顶栏 / 底栏

- **三通道解耦**：`ShellBarsObserver` 将原生栏控制拆分为「弹层通道 `setShellBarsOverlay`」「顶栏路由通道 `setTopBarRouteHidden`」「底栏路由通道 `setTabBarRouteHidden`」，弹层弹出时绝不污染路由显隐状态。
- **冷启动防闪变**：HDS 能力由原生 `getWindowState` 的 `hdsBarSupported` 同步给出；`MainController` 中 `useNativeTabs` / `useNativeTopBar` / `nativeTopBarActive` 同步派生，与「横屏使用底部导航栏」开关及侧边栏联动。
- **顶栏下拉刷新**：首页列表使用 `NativeTopRefreshIndicator`（`native_top_spacer.dart`）透传 `refreshKey` 与 `edgeOffset`，避免转圈被原生顶栏遮挡。

### 3.4 播放器流恢复与 `media_kit` 关键时序

- **严禁 0ms 无门槛重载**：播放器已启用 `'stream-lavf-o': 'reconnect=1'`，正常播放或暂停期间 CDN 关闭空闲 Keep-Alive TCP 连接会打印 `tcp: ffurl_read returned ...` 或 `Stream ends prematurely`。`PlPlayerController._scheduleStreamRecover()` 必须保留 **3s 自愈观察期**（`_streamRetryInitialDelay`）与 `_shouldProceedWithStreamRecover()` 停滞校验（进度推进且非缓冲直接忽略；暂停、音频打断或片尾自然播完不重开）。
- **严禁在 `stream.playing` 清零重试计数**：`media_kit` 的 `open(play: true)` 会在发起网络连接前就同步推送 `playing = true`，必须改为在 `stream.position` 确认非缓冲状态下真实播放进度推进满 `500ms` 后再调用 `_resetStreamRetry()`。
- **统一 `Media` 构造与进度保护**：`_createVideoController`、`_rebuildForRenderPath` 与 `refreshPlayer` 共用 `_buildPlaybackMedia()`，确保 `httpHeaders`（`user-agent`/`referer`）、`buffer`/`liveBuffer`、`audioFilterExtras`（音量均衡）及 `onlyPlayAudio` 一致；同时维护 `_lastValidPosition` 与 `_isRefreshingPlayer` 归零过滤，避免 `open()` 内 `stop(open: true)` 推 `0` 导致多次重试丢失进度；慢速段 `queryVideoUrl(fromReset: true)` 失败时不拆毁播放器或退全屏，并按 30s 间隔自动续挂重试。
- **纯音频模式边界**：`_isExternalAudioOpenFailure()` 必须排除 `onlyPlayAudio.value == true`（听视频模式下 `audioSource` 为主文件而非外挂音轨）。

---

## 4. 同步上游 `bggRGjQaUbCoE/PiliPlus` 标准流程

### 4.1 逐提交判定规则（跟 / 部分跟 / 跳过）

开始合并前先用 `git log <last_upstream_sha>..<target_sha> --reverse --oneline` 过一遍全部上游提交：

| 分类 | 典型范围 | 处置 |
| --- | --- | --- |
| **✅ 跟进** | `lib/` 下新 B 站 API、新功能页、通用 UI/性能重构、跨平台共有 Bug 修复（画质、评论、剧集、离线缓存、直播、搜索、动态等） | 完整跟进；冲突时采纳上游结构再回填鸿蒙适配 |
| **🟡 部分跟** | 混合了共享层与平台专属的代码（如直播 PiP/通知按钮、桌面悬停预览 API 依附、跨平台设置拆分） | 只取共享层状态/API，平台交互走鸿蒙自有实现 |
| **⛔ 跳过** | `android/`、`ios/`、`windows/`、`linux/`、`macos/` 原生改动；JNI / Win32 / Cocoa / MPRIS / ChromeOS / Wayland / Android 16 专属修复；`.github/workflows/` 非鸿蒙 CI；`lib/scripts/*.patch`；上游依赖盲升 | 保持本仓现状，不引入非鸿蒙构建/原生负担 |

### 4.2 合并操作步骤

```powershell
# <upstream> 为指向 https://github.com/bggRGjQaUbCoE/PiliPlus.git 的远端名
git fetch <upstream> --tags
git checkout -b feat/sync-upstream-<ver> ohos
git merge --no-ff --no-commit <target_tag_or_sha>
# 1) 基础设施/依赖/CI/脚本先恢复本仓版本
# 2) 按域解决 lib/ 冲突（保留 §3 全部鸿蒙底座不变式）
# 3) 全仓收敛 §5.2 私有 SDK 补丁 API 与 §5.3 media_kit/share_plus 差异
# 4) 执行 §6 全部验收（含 dart analyze 与 flutter build hap）
# 5) 复核本 AGENT.md（同步基线/依赖/差异）与 README.md / README.en.md 是否需要同步更新
```

---

## 5. 依赖策略与高频踩坑

### 5.1 `pubspec.yaml` 与 `pubspec.lock` 规则

- **`packages/` 本地 shim**：
  - **`packages/cnativeapi`**（必留）：绕过 `nativeapi` / `window_manager 0.6` / `tray_manager 0.8` 底层 `cnativeapi` build hook 遇到 `ohos` 抛 `UnsupportedError` 的构建阻断。
  - **`packages/file_picker`**（必留）：把标准 `package:file_picker/file_picker.dart` 桥接到 `file_picker_ohos`。
  - 注：`material_ui` 与 `cupertino_ui` 已在 `dependency_overrides` 切至远程鸿蒙 git fork（`HelloZeroNick/material_ui#main`、`CPF-Flutter/flutter_packages#oh-3.47.7-dev`），工作区遗留的旧 `packages/{material_ui,cupertino_ui}` 目录已不再被 `pubspec.yaml` 引用。
- **核心 fork 指向**：`get` 指向 `bggRGjQaUbCoE/getx`；`media_kit` / `media_kit_libs_ohos` 指向 `HelloZeroNick/media-kit#feat-simple-video`；`flutter_displaymode` 指向 `HelloZeroNick/flutter_displaymode`；`floating` 指向 `qinshah/floating`；其余平台插件通过 `dependency_overrides` 指向 `CPF-Flutter` / `openharmony-tpc` / `hellozeronick` 鸿蒙分支。
- **`pubspec.lock` 铁律**：**不要随意删除 `pubspec.lock` 重建**（强制全量 `git fetch` 易触发 `openharmony-tpc/flutter_packages` 的远端 ref 锁冲突，或导致 `media_kit`/`material_ui` 等分支 SHA 意外漂移）。依赖未变时直接 `git checkout HEAD -- pubspec.lock` 再 `flutter pub get`；增删依赖时基于现有 `pubspec.lock` 增量解析。若遇 `video_player` LFS 资产报错，加环境变量 `GIT_LFS_SKIP_SMUDGE=1`。

### 5.2 上游私有 Flutter SDK 补丁 API 收敛（每轮必查）

上游会对 Flutter SDK 打私有补丁（并跟进更高版 Flutter 如 `3.50.x`），在 `oh-3.47.9-dev` 上不存在以下 API，合并后必须全仓 grep 收敛为 0 命中：

| 上游私有补丁 / 高版本 API | 本仓标准等价写法 |
| --- | --- |
| `MediaQuery.isPortraitOf(context)` | `MediaQuery.sizeOf(context).isPortrait`（需 import `size_ext.dart`） |
| `MediaQuery.shortestSideOf(context)` | `MediaQuery.sizeOf(context).shortestSide` |
| `MediaQuery.isTabletOf(context)` | `MediaQuery.sizeOf(context).shortestSide >= 600` |
| `WidgetSpan(rawText: ...)` | 移除 `rawText` 参数 |
| `DynTabBar` | 不引入，沿用标准 `TabBar` |
| `ScrollableState.shouldIgnorePointer` | 使用 `_scrollable?.position.isScrollingNotifier.value ?? false` 等价判断 |
| `layout_builder.patch` / `sliver.patch` 扩展参数 | 在应用层自实现等价 `RenderObjectWidget`（如 `VideoLayoutBuilder`、`SliverConstrainedCrossAxis`） |
| `DraggableScrollableSheet` / `DynamicSliverAppBar` 私有补丁参数 | 保留本仓 `TopicDraggableScrollableSheet` 与 `DynamicSliverAppBar.medium(onPerformLayout: ...)` 签名 |

### 5.3 其它固定适配差异

1. **`share_plus` 与 `file_picker` 旧 API**：鸿蒙 `br_share_plus-v10.1.1_ohos` 仅有静态 `Share.share(...)` / `Share.shareXFiles(...)`，**不存在 `SharePlus.instance` / `ShareParams`**；鸿蒙 `packages/file_picker` shim 选目录方法为静态 `FilePicker.getDirectoryPath(...)`，**不存在 v11 的 `FilePicker.pickDirectory(...)`**。
2. **主播放器必须保留 `Video` 而非 `SimpleVideo`**：`lib/plugin/pl_player/view/view.dart` 的 `_videoWidget` 须继续使用 `media_kit_video` 的 `Video(...)`（并带 `key: ValueKey(videoController)`、`pauseUponEnteringBackgroundMode: false`、`wakelock: false`），不可替换为上游自建或 `media_kit_video` 的 `SimpleVideo`——鸿蒙版 `media_kit_video` 的 `Video` 负责按 `devicePixelRatio` 换算 HDR XComponent 布局尺寸，并在切回前台时调用 `didEnterForeground()` 唤醒原生输出恢复（`SimpleVideo` 仅用于相册 Live Photo）。
3. **`media_kit` `PlayerStream.size` 缺失**：鸿蒙 `media_kit` fork 无合成的 `size` 流，直播间 `lib/pages/live_room/controller.dart`（`_startSizeSub`）等处必须订阅 `stream.videoParams` 解析宽高。
4. **上游删除但鸿蒙仍引用的文件**：如 `lib/utils/extension/context_ext.dart`，合并出现 UD 冲突时须保留 OURS。
5. **跨设备接续契约**：上游重构页面路由参数或控制器字段类型（例如视频/直播/音频/专栏的状态字段或路由入参，如 `AudioController` 拆分为 `OnlineAudioController`）时，必须同步核对 `lib/harmony_adapt/continuation.dart` 的序列化与还原逻辑。
6. **上游纯 Dart git 依赖联动**：如 `cached_network_image_ce` 新增 `isCacheWidth` 时须同步推进 `pubspec.lock` 中 `octo_image`（`bggRGjQaUbCoE/octo_image`）的 `resolved-ref`，避免 `dart analyze` 通过但 `flutter build hap` AOT 编译失败。
7. **JNI / Android 绑定替身**：`lib/utils/android/bindings.g.dart` 为无 JNI 替身，勿引入 `jni` / `jnigen` 依赖。
8. **Windows 宿主机 `flutter test` 限制**：在 Windows 宿主机直接执行 `flutter test` 时，`packages/cnativeapi/hook/build.dart` 编译 Windows 原生资产会在 Windows 10 SDK `10.0.19041.0` 触发 `GdiplusTypes.h` 的 `NOMINMAX` 编译报错（`C3861: min/max`）；`flutter build hap` 走 OpenHarmony 工具链已短路不受影响。日常以 `dart analyze`（含 `test/`）+ `flutter build hap` 为准。
9. **已知残留项**：`lib/pages/webview/view.dart` 的 Linux 分支当前仍为 `'unsupported'` 占位页；`lib/harmony_adapt/harmony_channel.dart` 内的 `static Future csy(value)` 为历史残留死代码（原生 `HarmonyChannel.ets` 无对应 handler）。

---

## 6. 版本更新与验收清单

### 6.1 版本号刷新

1. 修改 `.vscode/build_env.dart` 中的 `const versionName = '<ver>-ohos';`（或 `-ohos-N`）。
2. 同步更新 `pubspec.yaml` 中 `version:` 的主版本号，再运行：
   ```powershell
   dart .vscode/build_env.dart
   ```
   自动刷新 `pubspec.yaml` 的 `+code` 并生成本地 `.vscode/env.json`（不入库）。

### 6.2 每轮同步 / 重大改动必跑验收

```powershell
# 1) 冲突残留检查（必须为空）
git diff --name-only --diff-filter=U
git grep -n -E '^(<<<<<<<|=======$|>>>>>>>)' -- lib/ ohos/ packages/ test/ pubspec.yaml

# 2) 禁用 / 私有 SDK 补丁 API 清零检查（均必须 0 命中）
git grep -n -E 'MediaQuery\.(isPortraitOf|shortestSideOf|isTabletOf)' -- lib/ test/
git grep -n -E 'SharePlus\.instance|ShareParams' -- lib/
git grep -n -E 'WidgetSpan\([^)]*rawText:' -- lib/

# 3) 鸿蒙关键适配词删减审计（逐行确认无误删）
git diff -U0 HEAD -- lib/ ohos/ packages/ |
  Select-String -Pattern '^-.*(OS\.isHarmony|HarmonyChannel|OhosHdrOutput|Floating\(|ShellBarsObserver|useNativeTabs|useNativeTopBar|OrientationPolicy|WindowFacts|PlayerRebuildQueue)'

# 4) 静态分析（覆盖 lib/ 与 test/，0 error）
dart analyze --no-fatal-warnings

# 5) 鸿蒙 HAP 完整打包验证（捕获 BuildHooks 与编译期问题）
flutter build hap --dart-define-from-file=.vscode/env.json

# 6) 文档同步复核（每次跟进上游同步必检）
#    - 检查 AGENT.md：§1.2 同步基线、§2.2 目录边界、§3 底座不变式、§5 依赖与踩坑清单是否需要更新
#    - 检查 README.md 与 README.en.md：上游基线、构建环境/SDK 说明与功能清单是否需要同步更新
```

> **Windows PowerShell 5.1 提示**：不支持 `&&` / `||`（用 `;` 并检查 `$LASTEXITCODE`）；提交前务必用 `git status -sb` 核对 `ohos/build-profile.json5`、`.vscode/settings.json`、`.vscode/env.json` 均未被暂存，且无增删鸿蒙插件时不要误暂存 `GeneratedPluginRegistrant.ets`。
