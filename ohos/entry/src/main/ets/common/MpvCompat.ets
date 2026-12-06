import { hilog } from "@kit.PerformanceAnalysisKit";
import { missingSymbols, globallyVisible } from "libmpvcompat.so";

/**
 * libmpv 缺失符号兜底层的接入点。
 *
 * ## 要解决什么
 * 新版 libmpv.so 以 -Wl,-z,now 链接，未定义符号里含 API 20 才引入的
 * OH_AudioStreamBuilder_SetRendererInterruptCallback / ...ErrorCallback，以及
 * musl 较新的 fchmodat / renameat / mkdirat。设备系统库只要缺其中任意一个，
 * dlopen("libmpv.so") 就整体失败（errno=2），media_kit 抛异常，main() 在
 * runApp 之前中断 —— 表现为启动全白屏。
 *
 * ## 兜底层做了什么
 * libmpv_compat.so 导出这 7 个符号，但内部不是空实现，而是把调用转发到系统
 * 真实实现（libohaudio.so / libc.so）。所以：
 *   * 正常设备：转发命中真实实现，行为与不装本库完全一致
 *   * 缺符号设备：返回"能力不支持" / -1+ENOSYS，mpv 走降级路径，
 *     视频解码与渲染完全不经过这些符号，播放能力不受影响
 *
 * ## 条件性体现在哪
 * 兜底层只有在探测到系统确实缺符号时，才把自己提升到全局符号作用域
 * （见 mpv_compat.cpp 的 PromoteSelfToGlobal）。正常设备上它停在 RTLD_LOCAL，
 * 符号不进入全局表，libmpv 不会绑定到它 —— 对既有行为零影响。
 *
 * ## 为什么用静态 import 而不是动态 import
 * Dart 入口点在 FlutterAbility.onCreate 内部（delegate.onWindowStageCreate →
 * doInitialFlutterViewRun → maybeExecuteDartEntrypoint）就可能开始执行，而
 * 异步 import 无法保证在那之前完成。静态 import 在模块求值阶段就把 .so 映射
 * 进来，早于任何 Ability 生命周期回调，时序上必然安全。
 */
const TAG = "MpvCompat";
const DOMAIN = 0xA000;

let prepared = false;

/**
 * 探测系统符号并完成兜底决策。必须在 super.onCreate() 之前调用。
 *
 * 返回系统缺失的符号名列表：空数组表示系统齐全，本库完全不介入。
 */
export function prepareMpvCompat(): string[] {
  if (prepared) {
    return [];
  }
  prepared = true;

  let missing: string[] = [];
  try {
    missing = missingSymbols();
  } catch (e) {
    // 兜底层自身异常不应影响启动：Dart 侧还有 try/catch 兜底，
    // 最坏情况是「白屏」变成「能进但播放器不可用」。
    hilog.error(DOMAIN, TAG, "probe failed: %{public}s", JSON.stringify(e));
    return missing;
  }

  if (missing.length === 0) {
    hilog.info(DOMAIN, TAG, "system libs complete, compat layer is a no-op");
    return missing;
  }

  // 缺符号：兜底层应已把自己提升到全局作用域，libmpv 才能解析到它。
  // 这里校验一次，避免「探测到缺失但提升失败」导致仍然白屏却查不出原因。
  let visible = false;
  try {
    visible = globallyVisible();
  } catch (e) {
    hilog.error(DOMAIN, TAG, "visibility probe failed: %{public}s", JSON.stringify(e));
  }
  hilog.warn(DOMAIN, TAG,
    "system libs missing %{public}d symbol(s): %{public}s; compat visible=%{public}s",
    missing.length, missing.join(", "), visible ? "true" : "false");
  return missing;
}
