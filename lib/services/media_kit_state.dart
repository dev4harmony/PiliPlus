/// media_kit（libmpv）是否初始化成功。
///
/// 为什么需要这个标志：新版 libmpv.so 以 `-Wl,-z,now` 链接，未定义符号里含
/// API 20 才引入的 `OH_AudioStreamBuilder_SetRendererInterruptCallback` /
/// `...ErrorCallback`，以及 musl 较新的 `fchmodat` / `renameat` / `mkdirat`。
/// 设备系统库只要缺其中任意一个，`dlopen("libmpv.so")` 就会整体失败
/// （errno=2），media_kit 抛异常。若不在 `main()` 里拦住，`runApp` 永远执行
/// 不到，表现就是启动全白屏（引擎与 surface 已创建，但没有任何 Widget 树）。
///
/// 现在的策略是降级而不是中断：`main()` 捕获异常后继续启动，播放页在真正
/// 需要播放器时给出明确提示，其余功能（首页、动态、搜索、下载…）完全可用。
///
/// 另有 native 侧兜底层 `libmpv_compat.so`（见 `ohos/entry/src/main/cpp`）
/// 尝试补齐缺失符号，正常设备上它完全不介入。
library;

bool mediaKitReady = false;
