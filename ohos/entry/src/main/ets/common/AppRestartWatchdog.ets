import { common } from "@kit.AbilityKit";
import { BusinessError, deviceInfo } from "@kit.BasicServicesKit";
import { hidebug } from "@kit.PerformanceAnalysisKit";
import {
  appRestart,
  AppRestartReason,
  WATCHDOG_BACKGROUND_LIMIT_MS,
  WATCHDOG_VIDEO_MEMORY_LIMIT_BYTES,
  isAppRestartSupportedDevice
} from "./AppRestart";

const TAG = "AppRestartWatchdog";

/** 显存轮询间隔（毫秒）。getGraphicsMemory 是异步 IPC，串行调用，避免堆积。 */
const MEMORY_POLL_INTERVAL_MS: number = 2000;

/** 触发重启前的缓冲时间（毫秒）：等窗口真正拿到焦点再调 restartApp。 */
const TRIGGER_DELAY_MS: number = 800;

/**
 * 应用看门狗：显存超过 1.5GB 或进入后台超过阈值时，走 [appRestart] 重启。
 *
 * 仅手机生效（[isAppRestartSupportedDevice]）：平板 / 2in1 上不轮询、不检测、
 * 不重启。
 *
 * 时序说明：
 * - 显存：前台每 2 秒异步查一次 hidebug.getGraphicsMemory（应用 GL + Graph 显存，
 *   单位 KB），超阈值直接触发重启；
 * - 后台时长：onBackground 记录时间戳，回到前台时若已超阈值则触发重启。
 *   restartApp 要求应用获焦，后台期间无法直接重启，所以只能回到前台补做；
 * - 触发后未成功前不再重复触发（[triggering]），避免 3 秒频控与重复快照。
 */
export class AppRestartWatchdog {
  private context: common.UIAbilityContext | null = null;
  private started: boolean = false;
  private foreground: boolean = true;
  private backgroundAt: number = 0;
  private memoryTimer: number = -1;
  private polling: boolean = false;
  private triggering: boolean = false;

  /** EntryAbility.onCreate 调用；非手机设备直接忽略。 */
  attach(context: common.UIAbilityContext): void {
    if (!isAppRestartSupportedDevice()) {
      console.info(TAG, `watchdog disabled, deviceType=${deviceInfo.deviceType}`);
      return;
    }
    this.context = context;
    if (this.started) {
      return;
    }
    this.started = true;
    this.foreground = true;
    console.info(TAG, `watchdog attached, deviceType=${deviceInfo.deviceType}`);
    this.startMemoryPolling();
  }

  /** EntryAbility.onDestroy 调用。 */
  detach(): void {
    if (this.memoryTimer !== -1) {
      clearInterval(this.memoryTimer);
      this.memoryTimer = -1;
    }
    this.started = false;
    this.polling = false;
    this.triggering = false;
    this.foreground = false;
    this.backgroundAt = 0;
    this.context = null;
  }

  onBackground(): void {
    if (!this.started) {
      return;
    }
    this.foreground = false;
    this.backgroundAt = Date.now();
    console.info(TAG, "app enter background, watchdog timer started");
  }

  onForeground(): void {
    if (!this.started) {
      return;
    }
    this.foreground = true;
    const backgroundAt: number = this.backgroundAt;
    this.backgroundAt = 0;
    if (backgroundAt === 0) {
      return;
    }
    const elapsed: number = Date.now() - backgroundAt;
    console.info(TAG, `app return foreground, background elapsed=${elapsed}ms, limit=${WATCHDOG_BACKGROUND_LIMIT_MS}ms`);
    if (elapsed >= WATCHDOG_BACKGROUND_LIMIT_MS) {
      this.triggerRestart(AppRestartReason.BACKGROUND_TIMEOUT);
    }
  }

  private startMemoryPolling(): void {
    this.refreshGraphicsMemory();
    this.memoryTimer = setInterval(() => {
      this.refreshGraphicsMemory();
    }, MEMORY_POLL_INTERVAL_MS);
  }

  /** 查一次应用显存；前台且超阈值时触发重启。 */
  private async refreshGraphicsMemory(): Promise<void> {
    if (!this.started || this.polling) {
      return;
    }
    this.polling = true;
    try {
      // 返回应用 GL + Graph 显存，单位 KB
      const kb: number = await hidebug.getGraphicsMemory();
      const bytes: number = kb * 1024;
      if (this.foreground && bytes >= WATCHDOG_VIDEO_MEMORY_LIMIT_BYTES) {
        console.warn(TAG, `graphics memory exceeds limit: ${bytes}B (limit=${WATCHDOG_VIDEO_MEMORY_LIMIT_BYTES}B)`);
        this.triggerRestart(AppRestartReason.VIDEO_MEMORY);
      }
    } catch (err) {
      const e = err as BusinessError;
      console.error(TAG, `getGraphicsMemory failed: code=${e.code}, msg=${e.message}`);
    } finally {
      this.polling = false;
    }
  }

  /** 统一触发入口：延后一点，等窗口拿到焦点再重启。 */
  private triggerRestart(reason: AppRestartReason): void {
    const context: common.UIAbilityContext | null = this.context;
    if (context === null) {
      return;
    }
    if (this.triggering) {
      console.warn(TAG, `restart already triggered, ignore reason=${reason}`);
      return;
    }
    this.triggering = true;
    console.warn(TAG, `watchdog triggered, reason=${reason}, restart after ${TRIGGER_DELAY_MS}ms`);
    setTimeout(() => {
      this.restartNow(context, reason);
    }, TRIGGER_DELAY_MS);
  }

  private async restartNow(context: common.UIAbilityContext, reason: AppRestartReason): Promise<void> {
    try {
      await appRestart.restart(context, reason);
    } catch (err) {
      console.error(TAG, `watchdog restart failed: ${err}`);
      this.triggering = false;
    }
  }
}

/** 全局共享的看门狗。 */
export const appRestartWatchdog: AppRestartWatchdog = new AppRestartWatchdog();
