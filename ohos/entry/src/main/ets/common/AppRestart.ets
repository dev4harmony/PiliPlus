import { common, Want } from "@kit.AbilityKit";
import { BusinessError, deviceInfo } from "@kit.BasicServicesKit";
import { preferences } from "@kit.ArkData";
import { playbackStateStore } from "./PlaybackStateStore";

const TAG = "AppRestart";

/* 看门狗显存占用阈值 */
export const WATCHDOG_VIDEO_MEMORY_LIMIT_BYTES: number = 2.2 * 1024 * 1024 * 1024;

/**
 * 看门狗是否在当前设备生效。
 *
 * 手机 / 平板 / 2in1 生效；其余设备（tv、wearable 等）不检测、不重启，
 * 也不显示调试入口。
 */
export function isAppRestartSupportedDevice(): boolean {
  const type: string = deviceInfo.deviceType;
  return type === 'phone' || type === 'tablet' || type === '2in1';
}

/**
 * 是否可以用「保留窗口重启」的 UIAbilityContext.restartApp。
 *
 * 该接口只在 Phone 上可正常调用，其他设备返回 801；平板上必须换成
 * ApplicationContext.restartApp。
 */
function isWindowPreservingRestartDevice(): boolean {
  return deviceInfo.deviceType === 'phone';
}

/** 重启原因，只用于日志排查，不参与恢复逻辑。 */
export enum AppRestartReason {
  /** 显存占用超过阈值 */
  VIDEO_MEMORY = "videoMemory"
}

/** 重启前暂存播放状态的首选项文件。 */
const RESTART_PREF_NAME: string = "app_restart_state";

/** 重启前暂存播放状态的键，值为接续快照 JSON。 */
const KEY_PENDING_PLAYBACK: string = "pending_playback";

/**
 * 应用主动重启（看门狗）与重启后的播放恢复。
 *
 * 重启流程：
 * 1. 通过 [playbackStateStore.refreshCurrent] 向 Dart 拉一次「当前正在播放」
 *    的快照（视频/直播/音频页/专栏，没有播放时为 null）；
 * 2. 有快照时落盘到 Preferences——重启会换新进程，进程内 Store 会丢；
 * 3. 调用系统接口重启进程：手机走 UIAbilityContext.restartApp（保留窗口，
 *    不露出桌面）；平板 / 2in1 走 ApplicationContext.restartApp（会先退出
 *    再拉起，窗口不保留）；
 * 4. 新进程 EntryAbility.onCreate 里 [consumePendingPlaybackState] 把快照
 *    写回 PlaybackStateStore.pending，Dart 首帧后按既有接续恢复流程取走，
 *    跳转原视频页并按原进度继续播放；没有播放内容时不会写快照。
 *
 * 重启接口参考「应用重启」（开发指南/Ability Kit/应用生命周期/应用重启）：
 * - UIAbilityContext.restartApp：API 22+，仅手机可正常调用（其他设备返回
 *   801），重启当前 UIAbility 所在进程并保留应用窗口，不露出桌面；
 * - ApplicationContext.restartApp：API 12+，phone / tablet / 2in1 均支持，
 *   重启整个应用并拉起指定 UIAbility，但窗口不保留，会短暂露出桌面。
 *   平板 / 2in1 上没有保留窗口的重启能力，只能接受这一差异。
 *
 * 重启接口不会触发 Ability 的 onDestroy；3 秒内重复调用会返回 16000064
 * （两个接口共用同一频控），故这里用 [restarting] 做单飞保护。
 */
export class AppRestartManager {
  private restarting: boolean = false;

  /**
   * 冷启动时把上次重启前落盘的播放状态交给公共存储。
   *
   * 必须在 EntryAbility.onCreate 里同步调用：Dart 首帧后主动
   * getPendingContinuation 取走。取到即删除，恢复只发生一次。
   */
  consumePendingPlaybackState(context: common.Context): void {
    const store: preferences.Preferences | null = this.getStore(context);
    if (store === null) {
      return;
    }
    try {
      const cached: preferences.ValueType = store.getSync(KEY_PENDING_PLAYBACK, "");
      if (typeof cached !== "string" || cached.length === 0) {
        return;
      }
      playbackStateStore.setPending(cached);
      store.deleteSync(KEY_PENDING_PLAYBACK);
      store.flush().catch((err: BusinessError): void => {
        console.error(TAG, `clear pending playback state failed: ${err.code} ${err.message}`);
      });
      console.info(TAG, `pending playback state consumed, length=${cached.length}`);
    } catch (err) {
      console.error(TAG, `consume pending playback state failed: ${err}`);
    }
  }

  /**
   * 触发一次重启。
   *
   * @param context UIAbilityContext（调用必须在主线程，且应用处于获焦状态）
   * @param reason 触发原因，仅用于日志
   */
  async restart(context: common.UIAbilityContext, reason: AppRestartReason): Promise<void> {
    // 仅手机 / 平板 / 2in1 生效，其余设备直接忽略，不重启也不做恢复快照
    if (!isAppRestartSupportedDevice()) {
      console.warn(TAG, `app restart unsupported, ignore. deviceType=${deviceInfo.deviceType}, reason=${reason}`);
      return;
    }
    if (this.restarting) {
      console.warn(TAG, `restart already in progress, ignore reason=${reason}`);
      return;
    }
    this.restarting = true;
    try {
      // 重启前先向 Flutter 要一次最新播放状态：正在播放才需要恢复
      const state: string | null = await playbackStateStore.refreshCurrent();
      const hasPlayback: boolean = state !== null && state.length > 0;
      console.info(TAG, `restart requested: reason=${reason}, hasPlayback=${hasPlayback}`);
      try {
        if (hasPlayback) {
          await this.savePendingPlaybackState(context, state as string);
        } else {
          this.clearPendingPlaybackState(context);
        }
      } catch (err) {
        // 落盘失败不阻断重启，只是重启后不会自动回到原页面
        console.error(TAG, `save pending playback state failed: ${err}`);
      }
      try {
        await this.restartAbility(context);
      } catch (err) {
        // 重启失败：撤掉落盘数据，避免下次正常冷启动误跳转
        this.clearPendingPlaybackState(context);
        throw err as Error;
      }
    } finally {
      this.restarting = false;
    }
  }

  /** 把播放快照写入首选项并等待落盘，保证进程被杀前数据已持久化。 */
  private async savePendingPlaybackState(context: common.Context, state: string): Promise<void> {
    const store: preferences.Preferences | null = this.getStore(context);
    if (store === null) {
      return;
    }
    try {
      store.putSync(KEY_PENDING_PLAYBACK, state);
      await store.flush();
      console.info(TAG, `pending playback state saved, length=${state.length}`);
    } catch (err) {
      console.error(TAG, `save pending playback state failed: ${err}`);
      throw new Error(`save pending playback state failed: ${err}`);
    }
  }

  /** 清掉重启前落盘的播放状态。 */
  private clearPendingPlaybackState(context: common.Context): void {
    const store: preferences.Preferences | null = this.getStore(context);
    if (store === null) {
      return;
    }
    try {
      store.deleteSync(KEY_PENDING_PLAYBACK);
      store.flush().catch((err: BusinessError): void => {
        console.error(TAG, `clear pending playback state failed: ${err.code} ${err.message}`);
      });
    } catch (err) {
      console.error(TAG, `clear pending playback state failed: ${err}`);
    }
  }

  private getStore(context: common.Context): preferences.Preferences | null {
    try {
      const options: preferences.Options = { name: RESTART_PREF_NAME };
      return preferences.getPreferencesSync(context, options);
    } catch (err) {
      console.error(TAG, `get preferences failed: ${err}`);
      return null;
    }
  }

  /**
   * 按设备选择重启接口。
   *
   * - 手机：UIAbilityContext.restartApp，保留窗口；
   * - 平板 / 2in1：ApplicationContext.restartApp，会先退出再拉起，窗口不保留。
   */
  private async restartAbility(context: common.UIAbilityContext): Promise<void> {
    if (isWindowPreservingRestartDevice()) {
      await this.restartAbilityWithWindow(context);
      return;
    }
    this.restartApplication(context);
  }

  /**
   * 平板 / 2in1：ApplicationContext.restartApp（同步接口，失败同步抛错）。
   *
   * 16000053 表示 Ability 不在栈顶，16000064 表示 3 秒内重复调用；看门狗只在
   * 前台触发，这里不再重试，避免露出桌面后长时间卡在重启循环里。
   */
  private restartApplication(context: common.UIAbilityContext): void {
    const want: Want = {
      bundleName: context.abilityInfo.bundleName,
      abilityName: context.abilityInfo.name
    };
    try {
      context.getApplicationContext().restartApp(want);
      console.info(TAG, `ApplicationContext.restartApp invoked, deviceType=${deviceInfo.deviceType}`);
    } catch (err) {
      const e = err as BusinessError;
      console.error(TAG, `ApplicationContext.restartApp failed: code=${e.code}, msg=${e.message}`);
      throw new Error(`ApplicationContext.restartApp failed: ${e.code} ${e.message}`);
    }
  }

  /**
   * 手机：调用系统「保留窗口重启」接口（UIAbilityContext.restartApp）。
   *
   * 16000065 表示当前未获焦：从后台回到前台、或看门狗定时触发时，Focus 可能
   * 还没落到窗口上，稍等后重试几次即可，无需退回会露出桌面的重启方式。
   */
  private async restartAbilityWithWindow(context: common.UIAbilityContext): Promise<void> {
    const want: Want = {
      bundleName: context.abilityInfo.bundleName,
      abilityName: context.abilityInfo.name
    };
    const maxAttempts: number = 3;
    for (let attempt: number = 1; attempt <= maxAttempts; attempt++) {
      try {
        await context.restartApp(want);
        console.info(TAG, `restartApp succeeded, attempt=${attempt}`);
        return;
      } catch (err) {
        const e = err as BusinessError;
        if (e.code === 16000065 && attempt < maxAttempts) {
          console.warn(TAG, `restartApp not focused, retry ${attempt}/${maxAttempts}`);
          await this.sleep(800);
          continue;
        }
        console.error(TAG, `restartApp failed: code=${e.code}, msg=${e.message}`);
        throw new Error(`restartApp failed: ${e.code} ${e.message}`);
      }
    }
  }

  private sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void): void => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }
}

/** 全局共享的应用重启管理器。 */
export const appRestart: AppRestartManager = new AppRestartManager();
