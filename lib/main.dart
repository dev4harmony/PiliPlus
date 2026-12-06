import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/widgets/back_detector.dart';
import 'package:PiliPlus/common/widgets/custom_toast.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scale_app.dart';
import 'package:PiliPlus/common/widgets/scroll_behavior.dart';
import 'package:PiliPlus/harmony_adapt/appearance/appearance_sync.dart';
import 'package:PiliPlus/harmony_adapt/harmony_channel.dart';
import 'package:PiliPlus/harmony_adapt/orientation/orientation_policy.dart';
import 'package:PiliPlus/harmony_adapt/shell_bars_observer.dart';
import 'package:PiliPlus/harmony_adapt/window/system_bars.dart';
import 'package:PiliPlus/harmony_adapt/window/window_bridge.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/theme/theme_color_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/router/app_pages.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/services/media_kit_state.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/desktop/calc_window_position.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/extension/core_palettes_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/font_utils.dart';
import 'package:PiliPlus/utils/image_memory_cleaner.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/json_file_handler.dart';
import 'package:PiliPlus/utils/max_screen_size.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/selection_menu_wiring.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:catcher_2/catcher_2.dart';
import 'package:collection/collection.dart';
import 'package:dynamic_color/dynamic_color.dart' show DynamicColorPlugin;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:os_type/os_type.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:window_manager/window_manager.dart';

WebViewEnvironment? webViewEnvironment;

EdgeInsets? tmpPadding;

Future<void> _initDownPath() async {
  if (PlatformUtils.isDesktop) {
    final customDownPath = Pref.downloadPath;
    if (customDownPath != null && customDownPath.isNotEmpty) {
      try {
        final dir = Directory(customDownPath);
        if (!dir.existsSync()) {
          await dir.create(recursive: true);
        }
        downloadPath = customDownPath;
      } catch (e) {
        downloadPath = defDownloadPath;
        await GStorage.setting.delete(SettingBoxKey.downloadPath);
        if (kDebugMode) {
          debugPrint('download path error: $e');
        }
      }
    } else {
      downloadPath = defDownloadPath;
    }
  } else if (OS.isHarmony) {
    // 主应用与分身应用共用包名，但分身应用不允许访问下载目录：只有主应用能
    // 落到系统的 Download/<bundle>，分身仍走应用私有目录。
    await HarmonyChannel.loadAppCloneIndex();
    downloadPath = HarmonyChannel.isAppClone
        ? defDownloadPath
        : 'storage/Users/currentUser/Download/com.example.piliplus';
  } else if (Platform.isAndroid) {
    final externalStorageDirPath = (await getExternalStorageDirectory())?.path;
    downloadPath = externalStorageDirPath != null
        ? path.join(externalStorageDirPath, PathUtils.downloadDir)
        : defDownloadPath;
  } else {
    downloadPath = defDownloadPath;
  }
}

Future<void> _initTmpPath() async {
  tmpDirPath = (await getTemporaryDirectory()).path;
}

Future<void> _initAppPath() async {
  appSupportDirPath = (await getApplicationSupportDirectory()).path;
}

void _initMediaKit() {
  try {
    MediaKit.ensureInitialized();
    mediaKitReady = true;
  } catch (e, s) {
    mediaKitReady = false;
    if (kDebugMode) {
      debugPrint('MediaKit init failed: $e\n$s');
    }
    logger.e('MediaKit init failed', error: e, stackTrace: s);
  }
}

void main() async {
  ScaledWidgetsFlutterBinding.ensureInitialized();
  _initMediaKit();
  await _initAppPath();
  try {
    await GStorage.init();
  } catch (e) {
    await Utils.copyText(e.toString(), needToast: false);
    if (kDebugMode) debugPrint('GStorage init error: $e');
    DeviceUtils.exitApp();
  }
  ScaledWidgetsFlutterBinding.instance.scaleFactor = Pref.uiScale;
  await Future.wait([
    _initDownPath(),
    _initTmpPath(),
    CacheManager.ensureInitialized(),
    ?FontUtils.init(),
  ]);
  Get
    ..lazyPut(AccountService.new)
    ..lazyPut(DownloadService.new);

  // 配置网络请求
  HttpOverrides.global = _CustomHttpOverrides();

  if (PlatformUtils.isMobile) {
    if (Platform.isAndroid) MaxScreenSize.init();
    await Future.wait([
      // 鸿蒙：方向交给系统（module.json5 为 auto_rotation_unspecified），启动时
      // 不再锁定方向——直板机系统默认竖屏，平板/折叠/2in1 由系统按形态决定，
      // 智感旋转由系统自动接管。其余平台保持原有的启动方向设置。
      if (!OS.isHarmony)
        ?(Pref.horizontalScreen ? fullMode() : portraitUpMode()),
      setupServiceLocator(),
      if (Platform.isIOS) IOSPipHelper.init(),
    ]);
  } else if (OS.isHarmony) {
    // 鸿蒙 2in1 设备 isPCOS 为 true（isMobile 为 false），但同样需要媒体服务，
    // 否则后台播放与系统播控失效
    await setupServiceLocator();
  } else if (Platform.isWindows) {
    if (await WebViewEnvironment.getAvailableVersion() != null) {
      webViewEnvironment = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: path.join(
            appSupportDirPath,
            'flutter_inappwebview',
          ),
        ),
      );
    }
  } else if (Platform.isMacOS || Platform.isLinux) {
    await setupServiceLocator();
  }

  Request();
  Request.setCookie();
  RequestUtils.syncHistoryStatus();

  // 选区菜单（分享/打开/站内搜索）的动作注入；必须早于任何页面渲染。
  configureSelectionMenu();

  SmartDialog.config.toast = SmartConfigToast(displayType: .onlyRefresh);

  FocusManager.instance.addEarlyKeyEventHandler(_onKeyEvent);

  if (OS.isHarmony) {
    // 鸿蒙窗口域初始化（唯一入口）：按窗口状态选系统栏模式（自由多窗下隐藏
    // 系统装饰栏进入沉浸，否则 edgeToEdge），再拉窗口快照与安全区，据此定下
    // 小窗缩放与装饰栏策略。必须在首帧前一次到位——先 edgeToEdge 再改会让装
    // 饰栏先出现再收回。内部顺序见 WindowBridge.init。
    //
    // 放在 isMobile 判断之外：2in1 设备 isPCOS 为 true、isMobile 为 false，
    // 但窗口形态（自由多窗/分屏）同样存在，不能跳过。
    await WindowBridge.init();
    // 方向策略（首帧前）：拉设备形态并定下首帧策略——细长竖屏形态（直板机 /
    // 大折叠外屏）先竖屏，其余跟随系统。之后由路由 / 全屏 / 折叠事件重算。
    await OrientationPolicy.init();
  }

  if (PlatformUtils.isMobile) {
    if (!OS.isHarmony) {
      SystemChrome.setEnabledSystemUIMode(.edgeToEdge);
    }
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        statusBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
    );
    if (Platform.isAndroid) {
      FlutterDisplayMode.supported.then((mode) {
        final String? storageDisplay = GStorage.setting.get(
          SettingBoxKey.displayMode,
        );
        DisplayMode? displayMode;
        if (storageDisplay != null) {
          displayMode = mode.firstWhereOrNull(
            (e) => e.toString() == storageDisplay,
          );
        }
        FlutterDisplayMode.setPreferredMode(displayMode ?? DisplayMode.auto);
      });
    } else {
      ScreenBrightnessPlatform.instance.setAutoReset(false);
    }
  }

  if (Pref.dynamicColor) {
    await MyApp.initPlatformState();
  }

  if (Pref.enableLog) {
    // 异常捕获记录
    final customParameters = {
      'Build Time': DateFormatUtils.format(
        BuildConfig.buildTime,
        format: DateFormatUtils.longFormatDs,
      ),
      'Commit Hash': BuildConfig.commitHash,
    };
    final fileHandler = await JsonFileHandler.init();
    Catcher2(
      [?fileHandler, const ConsoleHandler()],
      const MyApp(),
      logger: logger,
      customParameters: customParameters,
    );
  } else {
    runApp(const MyApp());
  }

  // 显式设定 Flutter 图片缓存上限（默认 100MB 对 4K 截图偏大）
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20; // 64 MB
  ImageMemoryCleaner.instance.register();

  if (OS.isHarmony) {
    // 本次启动若由跨设备接续拉起，首帧后取回接续数据并跳转视频页；
    // 顺带注册 method channel handler，保证热启动接续推送可达
    WidgetsBinding.instance.addPostFrameCallback((_) {
      HarmonyChannel.checkPendingContinuation();
      // 查询面板支持的 HDR 类型：一个都不支持时 HDR 片源按 SDR 输出，
      // 不支持 HDR Vivid 时只发 HDR10 静态元数据
      HarmonyChannel.loadDisplayHdrFormats();
      // 智感握姿：按设置下发原生握持手订阅
      FabSideController.instance.init(enable: Pref.enableHoldingHandFab);
      HarmonyChannel.setHoldingHandMonitor(Pref.enableHoldingHandFab);
      // 统一把深浅色模式与前景/背景色下发给原生，并跟随主题变化重发
      AppearanceSync.attach();
      // 首帧后对账一次系统栏期望：engine 重建 / 热重启后原生侧可能还停在上一
      // 个会话的「已隐藏」，Dart 侧状态已归零，需主动下发一次让两边收敛
      SystemBars.resync(hidden: !showSystemBar_);
    });
  }

  // 鸿蒙 2in1 / PC 形态下 PlatformUtils.isDesktop（os_type 的 isPCOS）为 true，
  // 但 nativeapi 没有鸿蒙实现：cnativeapi 在 ohos 目标被 packages/cnativeapi
  // 的 shim 短路，不产出 code asset，调用 native_window_manager_get_current
  // 会直接抛 "Couldn't resolve native function"。鸿蒙的窗口域由
  // WindowBridge.init()（见上方 OS.isHarmony 分支）统一接管，这里必须排除。
  if (PlatformUtils.isDesktop && !OS.isHarmony) {
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      final showTitleBar = Pref.showWindowTitleBar;
      // macOS 隐藏标题栏时改用 contentUnderTitleBar，保持窗口可拖动
      final useContentUnderTitleBar = Platform.isMacOS && !showTitleBar;
      final (nativeapi.Size minSize, nativeapi.Rectangle bounds) =
          calcWindowBounds();
      window
        ..titleBarStyle = useContentUnderTitleBar || showTitleBar
            ? .normal
            : .hidden
        ..isWindowControlButtonsVisible = true
        ..bounds = bounds
        ..minimumSize = minSize
        ..isVisibleInTaskbar = true
        ..title = Constants.appName;
      if (useContentUnderTitleBar) window.setContentUnderTitleBar(true);
      if (Pref.isWindowMaximized) window.maximize();
      void show([_]) => window
        ..focus()
        ..show();
      switch (WidgetsBinding.instance.schedulerPhase) {
        case .idle || .postFrameCallbacks:
          WidgetsBinding.instance.scheduleFrameCallback(show);
        case .transientCallbacks || .midFrameMicrotasks || .persistentCallbacks:
          WidgetsBinding.instance.addPostFrameCallback(show);
      }
    }
  }
}

KeyEventResult _onKeyEvent(KeyEvent event) {
  if (event is KeyDownEvent && event.logicalKey == .escape) {
    MyApp._onBack();
    return .handled;
  }
  return .ignored;
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  static ColorScheme? _light, _dark;
  static final shellBarsObserver = ShellBarsObserver.instance;

  static void _onBack() {
    if (SmartDialog.checkExist()) {
      SmartDialog.dismiss();
      return;
    }

    final route = Get.routing.route;
    if (route is GetPageRoute) {
      if (route.popDisposition == .doNotPop) {
        route.onPopInvokedWithResult(false, null);
        return;
      }
    }

    final navigator = Get.key.currentState;
    if (navigator?.canPop() ?? false) {
      navigator!.pop();
    }
  }

  static (ThemeData, ThemeData) getAllTheme() {
    final dynamicColor = _light != null && _dark != null && Pref.dynamicColor;

    final ColorScheme lightScheme, darkScheme;
    if (dynamicColor) {
      lightScheme = _light!;
      darkScheme = _dark!;
    } else {
      final customColor = Pref.customColor;
      final brandColor =
          colorThemeTypes.elementAtOrNull(customColor)?.color ??
          Color(customColor);
      final variant = Pref.schemeVariant;

      lightScheme = brandColor.asColorSchemeSeed(variant, .light);
      darkScheme = brandColor.asColorSchemeSeed(variant, .dark);
    }

    return (
      ThemeUtils.lightTheme = ThemeUtils.getThemeData(
        colorScheme: lightScheme,
        isDynamic: dynamicColor,
      ),
      ThemeUtils.darkTheme = ThemeUtils.getThemeData(
        isDark: true,
        colorScheme: darkScheme,
        isDynamic: dynamicColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (light, dark) = getAllTheme();
    return GetMaterialApp(
      title: Constants.appName,
      theme: light,
      darkTheme: dark,
      themeMode: ThemeUtils.themeMode = Pref.themeMode,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: const Locale("zh", "CN"),
      fallbackLocale: const Locale("zh", "CN"),
      supportedLocales: const [Locale("zh", "CN"), Locale("en", "US")],
      initialRoute: '/',
      getPages: Routes.getPages,
      defaultTransition: Pref.pageTransition,
      builder: FlutterSmartDialog.init(
        toastBuilder: CustomToast.new,
        loadingBuilder: LoadingWidget.new,
        notifyStyle: const FlutterSmartNotifyStyle(
          warningBuilder: NotifyWarning.new,
        ),
        builder: _builder,
      ),
      navigatorObservers: [
        routeObserver,
        FlutterSmartDialog.observer,
        shellBarsObserver,
      ],
      scrollBehavior: OS.isHarmony
          ? const HarmonyScrollBehavior()
          : PlatformUtils.isDesktop
          ? const CustomScrollBehavior()
          : null,
    );
  }

  static Widget _builder(BuildContext context, Widget? child) {
    // scaleFactor 变化不会改变根 View 的 MediaQuery 数据（physicalSize/dpr
    // 均来自引擎），本方法不会因此重建，下面的缩放校正会失效、页面布局与
    // 渲染画布脱节（如平板全景多窗内点全屏后内容只占 75%、右/下露白底）。
    // 必须显式监听缩放变化触发重建。
    // 鸿蒙安全区避让区（含挖孔）由原生异步上报/随旋转变化，同样不会触发根
    // MediaQuery 重建，一并监听。
    return ListenableBuilder(
      listenable: Listenable.merge([
        ScaledWidgetsFlutterBinding.instance.scaleFactorNotifier,
        if (OS.isHarmony) HarmonyChannel.safeAreaInsets,
      ]),
      builder: (context, _) => _scaledBuilder(context, child),
    );
  }

  static Widget _scaledBuilder(BuildContext context, Widget? child) {
    // 鸿蒙小窗横屏临时缩小时需要获取真正的缩放比例
    final uiScale = ScaledWidgetsFlutterBinding.instance.scaleFactor;
    var mediaQuery = MediaQuery.of(context);
    final textScaler = TextScaler.linear(Pref.defaultTextScale);
    // 鸿蒙引擎会把系统的 fontWeightScale 以 MediaQueryData.boldText 下发，
    // 需要手动关闭
    if (Pref.appFontWeight != -1) {
      mediaQuery = mediaQuery.copyWith(boldText: false);
    }
    // 鸿蒙 embedding（FlutterPage/FlutterView）把 ArkUI PanGesture 默认的
    // 5(vp) 当 physicalTouchSlop 下发，框架除以 DPR 后竖向滚动的触发阈值
    // 只有 ~1.5 逻辑像素（Android 约为 8）。竖向手势几乎瞬间赢得竞技场，
    // 横向滑动（如简介/评论切换）无论怎么放宽都抢不到。此处恢复为
    // Android 水平，使横竖手势能按主导方向公平竞争。
    //
    // 注意：必须在这里覆盖 mediaQuery 本身，而不是往下面某个 copyWith 里加
    // 参数——gestureSettings 与 uiScale 无关，两条分支都得生效。之前写在
    // copyWith 参数里，跟进上游 2.1.0 时 uiScale == 1.0 的分支被整体覆盖，
    // 覆盖参数被静默丢掉，手机上（uiScale 恒为 1.0）该修复完全失效。
    if (OS.isHarmony) {
      // 鸿蒙 embedding 上报的 padding 不含摄像头挖孔（只读 TYPE_SYSTEM 避让区），
      // 此处把原生上报的 max(TYPE_SYSTEM, TYPE_CUTOUT) 避让区按边取 max 合并
      // 进来，对齐 Android 语义。见 HarmonyChannel.safeAreaInsets。
      final dpr = mediaQuery.devicePixelRatio;
      mediaQuery = mediaQuery.copyWith(
        gestureSettings: const DeviceGestureSettings(touchSlop: 8),
        padding: HarmonyChannel.mergeSafeArea(mediaQuery.padding, dpr),
        viewPadding: HarmonyChannel.mergeSafeArea(mediaQuery.viewPadding, dpr),
      );
    }
    if (uiScale != 1.0) {
      child = MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: textScaler,
          size: mediaQuery.size / uiScale,
          padding: tmpPadding ?? mediaQuery.padding / uiScale,
          viewInsets: mediaQuery.viewInsets / uiScale,
          viewPadding: tmpPadding ?? mediaQuery.viewPadding / uiScale,
          devicePixelRatio: mediaQuery.devicePixelRatio * uiScale,
        ),
        child: child!,
      );
    } else if (tmpPadding != null) {
      child = MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: textScaler,
          padding: tmpPadding,
          viewPadding: tmpPadding,
        ),
        child: child!,
      );
    } else {
      child = MediaQuery(
        data: mediaQuery.copyWith(textScaler: textScaler),
        child: child!,
      );
    }
    if (PlatformUtils.isDesktop) {
      return BackDetector(
        onBack: _onBack,
        child: child,
      );
    }
    // child = Stack(
    //   children: [
    //     child,
    //      const Center(
    //       child: ElevatedButton(
    //         onPressed: toggleSystemBar,
    //         child: Text('测试'),
    //       ),
    //     ),
    //   ],
    // );
    return child;
  }

  /// from [DynamicColorBuilderState.initPlatformState]
  static Future<bool> initPlatformState() async {
    if (_light != null || _dark != null) return true;
    // Platform messages may fail, so we use a try/catch PlatformException.
    try {
      final colors = await DynamicColorPlugin.channel.invokeMethod(
        DynamicColorPlugin.methodName,
      );

      if (colors != null) {
        final corePalettes = CorePalettesExt.fromList(colors.toList());
        if (kDebugMode) {
          debugPrint('dynamic_color: Core palette detected.');
        }
        _light = corePalettes.toColorScheme();
        _dark = corePalettes.toColorScheme(brightness: Brightness.dark);
        return true;
      }
    } on PlatformException {
      if (kDebugMode) {
        debugPrint('dynamic_color: Failed to obtain core palette.');
      }
    }

    try {
      final Color? accentColor = await DynamicColorPlugin.getAccentColor();

      if (accentColor != null) {
        if (kDebugMode) {
          debugPrint('dynamic_color: Accent color detected.');
        }
        final variant = Pref.schemeVariant;
        _light = accentColor.asColorSchemeSeed(variant, Brightness.light);
        _dark = accentColor.asColorSchemeSeed(variant, Brightness.dark);
        return true;
      }
    } on PlatformException {
      if (kDebugMode) {
        debugPrint('dynamic_color: Failed to obtain accent color.');
      }
    }
    if (kDebugMode) {
      debugPrint('dynamic_color: Dynamic color not detected on this device.');
    }
    GStorage.setting.put(SettingBoxKey.dynamicColor, false);
    return false;
  }
}

class _CustomHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    // ..maxConnectionsPerHost = 32
    /// The default value is 15 seconds.
    //   ..idleTimeout = const Duration(seconds: 15);
    if (kDebugMode || Pref.badCertificateCallback) {
      client.badCertificateCallback = (cert, host, port) => true;
    }
    return client;
  }
}
