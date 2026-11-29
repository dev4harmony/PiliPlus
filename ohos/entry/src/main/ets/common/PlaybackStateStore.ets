/**
 * 一次向 Flutter 拉取当前播放状态的结果。
 * ok=false 表示本次没拿到（引擎未挂载 / 通道异常 / 超时），此时 state 恒为 null。
 */
export interface PlaybackStateFetchResult {
  ok: boolean;
  state: string | null;
}

/** 向 Flutter 拉取当前播放状态的能力，由 HarmonyChannel 注入。 */
export type PlaybackStateProvider = () => Promise<PlaybackStateFetchResult>;

/**
 * 播放状态公共存储（进程内单例）。
 *
 * 存放两类播放状态，供应用接续以外的逻辑读写：
 * - pending：一份待 Flutter 取走的播放状态。应用接续是写入方之一，任何原生
 *   业务都可以 setPending()；Flutter 仍通过 getPendingContinuation 取走
 *   （取走即清空）。
 * - current：最近一次已知的“当前播放状态”。向 Flutter 拉取成功时自动缓存，
 *   其他业务也可以用 setCurrent() 记录；读取用 getCurrent()，需要最新值时
 *   用 refreshCurrent() 主动拉一次。
 *
 * 本类不依赖接续流程与 Flutter 通道：写入方、读取方都只依赖这里。
 */
export class PlaybackStateStore {
  private static instance: PlaybackStateStore | null = null;

  static getInstance(): PlaybackStateStore {
    if (PlaybackStateStore.instance === null) {
      PlaybackStateStore.instance = new PlaybackStateStore();
    }
    return PlaybackStateStore.instance;
  }

  private pending: string | null = null;
  private current: string | null = null;
  private provider: (() => Promise<PlaybackStateFetchResult>) | null = null;

  private constructor() {
  }

  /**
   * 写入一份待 Flutter 取走的播放状态，覆盖上一份未取走的数据。
   *
   * 任何业务可调用。写入不会主动通知 Flutter：Flutter 在冷启动首帧后主动
   * 取走，热启动则由接续入口推送通知后再取走。
   */
  setPending(state: string): void {
    this.pending = state;
  }

  /** 只读查看待取走数据，不消费。 */
  peekPending(): string | null {
    return this.pending;
  }

  /**
   * 取走并清空待取走数据；没有数据时返回 null。
   * 只供 Flutter 桥消费；其他业务读取请用 peekPending()，避免抢走待恢复数据。
   */
  takePending(): string | null {
    const state = this.pending;
    this.pending = null;
    return state;
  }

  /** 清空待取走数据，不返回内容。 */
  clearPending(): void {
    this.pending = null;
  }

  /** 记录最近一次已知的当前播放状态；传 null 表示当前无播放。 */
  setCurrent(state: string | null): void {
    this.current = state;
  }

  /** 读取当前播放状态缓存；从未写入 / 刷新过时返回 null。 */
  getCurrent(): string | null {
    return this.current;
  }

  /** 只由 HarmonyChannel 在引擎挂载 / 卸载时调用，业务侧无需关心。 */
  setProvider(provider: PlaybackStateProvider | null): void {
    this.provider = provider;
  }

  /**
   * 主动向 Flutter 拉一次当前播放状态并更新缓存。
   *
   * 成功返回最新值（null 表示当前无播放），失败返回 null 且保留旧缓存
   * （旧值仍可用 getCurrent() 读）。没有注入拉取能力时同样返回 null。
   */
  async refreshCurrent(): Promise<string | null> {
    const provider = this.provider;
    if (provider === null) {
      return null;
    }
    const result = await provider();
    if (!result.ok) {
      return null;
    }
    this.current = result.state;
    return result.state;
  }
}

/** 全局共享的播放状态存储。 */
export const playbackStateStore: PlaybackStateStore = PlaybackStateStore.getInstance();
