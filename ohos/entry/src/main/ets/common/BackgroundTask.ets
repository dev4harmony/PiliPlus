import { common, wantAgent, WantAgent } from "@kit.AbilityKit";
import { backgroundTaskManager } from "@kit.BackgroundTasksKit";
import { BusinessError } from "@kit.BasicServicesKit";
import notificationManager from "@ohos.notificationManager";
import Want from "@ohos.app.ability.Want";

/// 进度更新驱动申请的最小重试间隔：申请失败时避免每个进度回调都重试
const PROGRESS_APPLY_MIN_INTERVAL_MS = 1000;

/// 与系统对账长时任务状态的最小间隔。
/// 系统取消长时任务时不一定回调 HAP，只靠回调会让 running 长期停留在 true，
/// 因此在进度上报/进后台时按该间隔主动查询系统任务。
const TASK_STATE_CHECK_INTERVAL_MS = 5 * 1000;

/**
 * dataTransfer 长时任务封装（后台下载用），实现严格对照官方文档：
 * - 申请成功后系统自动挂出任务通知，应用不得用同 id 通知覆盖它，
 *   否则系统视为通知被删除并自动停止任务；
 * - dataTransfer 首次进度更新超过 10 分钟未上报会被系统取消
 *   (SYSTEM_CANCEL_DATA_TRANSFER_NOT_UPDATE)，
 *   有真实进度时按文档 updateProcess 示例经实况窗通知更新。
 */
export class BackgroundTask {
  private static instance: BackgroundTask | null = null;

  static getInstance(): BackgroundTask {
    if (!BackgroundTask.instance) {
      BackgroundTask.instance = new BackgroundTask();
    }
    return BackgroundTask.instance;
  }

  private running: boolean = false;
  private wanted: boolean = false;
  private queue: Promise<void> = Promise.resolve();
  private notificationId: number = -1;
  /// 长时任务 Id（startBackgroundRunning 返回的 continuousTaskId）。
  /// continuousTaskCancel 回调回传的是长时任务 Id，而不是通知 Id，
  /// 两者必须分别保存，否则取消事件匹配不上会留下僵尸 running 状态。
  private continuousTaskId: number = -1;
  private lastProgress: number = -1;
  private remaining: string = '';
  private lastPublish: number = 0;
  private keepAliveTimer: number = -1;
  /// 已 publish 的进度通知 id（downloadTemplate 与任务通知共用 id，但
  /// 系统移除任务通知不会移除我们 publish 的进度通知，需自行跟踪清理）
  private progressNotificationIds: number[] = [];
  /// Stage 模型下长时任务只能由 UIAbility 申请；getContext(this) 仅在
  /// ArkUI 组件内有效，纯 TS 类里返回 undefined，必须由插件注入 context
  private uiContext: common.UIAbilityContext | null = null;
  /// 「申请在途」单飞标志：进度更新驱动的重申请在前一次尚未落地时不重复发起，
  /// 保证重申请是幂等的（最多只会成功申请一次）。
  private backgroundApplying: boolean = false;
  /// 上一次由下载进度更新驱动的申请时间（1s 节流，防止失败重试风暴）
  private lastProgressApplyAt: number = 0;
  /// 上一次与系统对账的时间（最小间隔见 TASK_STATE_CHECK_INTERVAL_MS）
  private lastStateCheckAt: number = 0;
  /// 对账查询是否在途（避免高频进度回调叠加查询）
  private stateChecking: boolean = false;

  private constructor() {
    this.listenSystemCancel();
  }

  /// 由 FlutterPlugin（onAttachedToAbility）注入，见 HarmonyChannel
  static init(context: common.UIAbilityContext): void {
    BackgroundTask.getInstance().uiContext = context;
  }

  isRunning(): boolean {
    return this.running;
  }

  setRunning(wanted: boolean): Promise<void> {
    if (this.wanted === wanted) {
      return this.queue;
    }
    this.wanted = wanted;
    this.queue = this.queue.then(async (): Promise<void> => {
      if (this.wanted === this.running) {
        return;
      }
      if (this.wanted) {
        await this.start();
        // 申请失败要清 wanted，否则后续 setRunning(true) 会被幂等门吞掉
        if (!this.running) {
          this.wanted = false;
        }
      } else {
        await this.stop();
      }
    });
    return this.queue;
  }

  /**
   * 应用进入后台时（EntryAbility.onBackground 调用）与系统对账一次长时任务状态。
   *
   * 这里不再申请长时任务：任务只由 Dart 侧的 setRunning（开始下载）与下载进度
   * 更新驱动的幂等重申请（见 [requestOnProgress]）负责，进后台不再多次幂等申请。
   * 保留对账是因为系统取消长时任务时不一定会回调 HAP，若不主动确认，本地
   * running 会长期停留在 true，挡住后续进度更新驱动的重申请。
   */
  onBackground(): void {
    this.reconcileTaskState(true);
  }

  /**
   * 下载任务进度更新时（BackgroundTask.updateProgress）幂等重新申请一次：
   * 下载仍在推进说明应该持有 dataTransfer 长时任务，若任务已被系统取消则在这里自愈。
   *
   * 幂等：已运行 / 上一次申请在途时直接返回；失败重试做 1s 节流，
   * 避免高频进度回调在申请失败时形成重试风暴。
   */
  private requestOnProgress(): void {
    if (this.running || this.backgroundApplying) {
      return;
    }
    if (this.uiContext === null) {
      return;
    }
    const now: number = Date.now();
    if (now - this.lastProgressApplyAt < PROGRESS_APPLY_MIN_INTERVAL_MS) {
      return;
    }
    this.lastProgressApplyAt = now;
    this.enqueueApply();
  }

  /// 串行入队一次申请（幂等由调用方在入队前判定）。
  private enqueueApply(): void {
    this.backgroundApplying = true;
    this.queue = this.queue.then(async (): Promise<void> => {
      try {
        // 排队期间状态可能已变化（任务已重新运行、Dart 已自行申请等），
        // 这里补一次判定，保证只在该生效的时候申请。
        if (this.running) {
          return;
        }
        await this.start();
      } finally {
        this.backgroundApplying = false;
      }
    }).catch((error: BusinessError): void => {
      this.backgroundApplying = false;
      console.error("BackgroundTask",
        `apply failed, code: ${error.code}, msg: ${error.message}`);
    });
  }

  updateProgress(progress: number, remaining: string): void {
    // 先与系统对账：取消回调覆盖不到的原因（系统静默取消）靠这里发现并清状态
    this.reconcileTaskState();
    // 更新下载任务时顺带幂等重新申请一次长时任务：
    // 系统在后台取消过任务时，靠持续到来的进度回调自愈。
    this.requestOnProgress();
    if (!this.running) {
      return;
    }
    this.lastProgress = progress;
    this.remaining = remaining;
    this.publish();
  }

  private getContext(): common.UIAbilityContext {
    if (this.uiContext === null) {
      throw new Error("BackgroundTask not initialized: call BackgroundTask.init(uiAbilityContext) first");
    }
    return this.uiContext;
  }

  private async start(): Promise<void> {
    const context = this.getContext();
    try {
      await this.doStart(context);
    } catch (error) {
      const code = (error as BusinessError).code;
      // 9800005: 同一 UIAbility 已存在未结束的长时任务。它通常就是本应用
      // 早前申请、只是本地状态丢失/失步的那个任务，直接采纳即可。
      // 注意这里绝不能 stop 后再 start：会把正在保活的任务拆掉，而应用已在
      // 后台时重申请还可能失败，导致任务彻底消失（hilog 中 Apply 后 ~0.5s
      // 被拆、随后再无新任务的现场）。
      if (code === 9800005) {
        await this.adoptExistingTask(context);
      } else {
        console.error("BackgroundTask",
          `start failed, code: ${code}, msg: ${(error as BusinessError).message}`);
      }
    }
  }

  /// 9800005 时采纳系统侧已存在的 dataTransfer 任务，不停止也不重建。
  private async adoptExistingTask(context: common.UIAbilityContext): Promise<void> {
    this.running = true;
    this.lastStateCheckAt = Date.now();
    this.lastPublish = 0;
    if (this.keepAliveTimer === -1) {
      this.startKeepAlive();
    }
    try {
      const task = await this.queryDataTransferTask(context);
      if (task === null) {
        // 已有任务是其它类型（如 audioPlayback），并不是我们要的 dataTransfer 任务，
        // 不能假装持有；保持 stopped，交给下一次进度更新/对账重试。
        this.running = false;
        if (this.keepAliveTimer !== -1) {
          clearInterval(this.keepAliveTimer);
          this.keepAliveTimer = -1;
        }
        console.warn("BackgroundTask", "9800005 but no dataTransfer task found, keep stopped");
        return;
      }
      this.notificationId = task.notificationId;
      this.continuousTaskId = task.continuousTaskId;
      console.warn("BackgroundTask",
        `adopt existing dataTransfer task, notificationId: ${this.notificationId}, continuousTaskId: ${this.continuousTaskId}`);
    } catch (error) {
      // 查询失败时无法区分任务类型，按「就是自己的任务」处理，后续对账会纠正
      console.warn("BackgroundTask",
        `adopt existing task: query failed, code: ${(error as BusinessError).code}, msg: ${(error as BusinessError).message}`);
    }
  }

  /// 查询系统侧本应用持有的 dataTransfer 长时任务；没有则返回 null。
  /// 包含挂起中的任务，避免把暂停态误判成「任务不存在」。
  private queryDataTransferTask(context: common.UIAbilityContext): Promise<backgroundTaskManager.ContinuousTaskInfo | null> {
    return backgroundTaskManager.getAllContinuousTasks(context, true)
      .then((list: backgroundTaskManager.ContinuousTaskInfo[]): backgroundTaskManager.ContinuousTaskInfo | null => {
        for (const task of list) {
          if (this.continuousTaskId >= 0 && task.continuousTaskId === this.continuousTaskId) {
            return task;
          }
        }
        for (const task of list) {
          if (task.backgroundModes.indexOf("dataTransfer") >= 0) {
            return task;
          }
        }
        return null;
      });
  }

  /// 与系统实际持有的长时任务对账（系统取消不一定回调 HAP，需要主动纠正状态）。
  /// force：进后台时无视最小间隔强制检查一次。
  private reconcileTaskState(force: boolean = false): void {
    if (!this.running || this.stateChecking || this.uiContext === null) {
      return;
    }
    const now: number = Date.now();
    if (!force && now - this.lastStateCheckAt < TASK_STATE_CHECK_INTERVAL_MS) {
      return;
    }
    this.lastStateCheckAt = now;
    this.stateChecking = true;
    // 记录发起查询时的任务 Id：查询期间如果已经重新申请/切换任务，结果作废
    const checkingTaskId: number = this.continuousTaskId;
    this.queryDataTransferTask(this.getContext())
      .then((task: backgroundTaskManager.ContinuousTaskInfo | null): void => {
        this.stateChecking = false;
        if (!this.running || this.continuousTaskId !== checkingTaskId) {
          return;
        }
        if (task === null) {
          console.warn("BackgroundTask", "system has no dataTransfer task, clear stale running state");
          this.clearRunningState("reconcile");
          return;
        }
        // 用系统侧数据修正本地 Id（采纳任务后、或通知 Id 变化时）
        this.notificationId = task.notificationId;
        this.continuousTaskId = task.continuousTaskId;
      })
      .catch((error: BusinessError): void => {
        this.stateChecking = false;
        console.warn("BackgroundTask",
          `query continuous task failed, code: ${error.code}, msg: ${error.message}`);
      });
  }

  private async doStart(context: common.UIAbilityContext): Promise<void> {
    const wantAgentInfo: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: context.abilityInfo.bundleName,
          abilityName: context.abilityInfo.name,
        } as Want,
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
    };
    const wantAgentObj: WantAgent = await wantAgent.getWantAgent(wantAgentInfo);
    const res = await backgroundTaskManager.startBackgroundRunning(
      context, ["dataTransfer"], wantAgentObj,
    );
    this.notificationId = res?.notificationId ?? -1;
    this.continuousTaskId = res?.continuousTaskId ?? -1;
    this.lastStateCheckAt = Date.now();
    this.running = true;
    this.lastProgress = -1;
    this.lastPublish = 0;
    this.progressNotificationIds = [];
    this.startKeepAlive();
    // 不在此处 publish：系统申请成功后会自行挂出任务通知，
    // 应用立即发同 id 通知会顶掉它并导致任务被系统停止
    console.info("BackgroundTask", "started (dataTransfer), notificationId: " + this.notificationId);
  }

  private async stop(): Promise<void> {
    if (this.keepAliveTimer !== -1) {
      clearInterval(this.keepAliveTimer);
      this.keepAliveTimer = -1;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.getContext());
      console.info("BackgroundTask", "stopped");
    } catch (error) {
      console.error("BackgroundTask",
        `stop failed, code: ${(error as BusinessError).code}, msg: ${(error as BusinessError).message}`);
    }
    this.running = false;
    this.notificationId = -1;
    this.continuousTaskId = -1;
    this.lastProgress = -1;
    this.lastPublish = 0;
    this.cancelProgressNotifications();
  }

  /// 统一清理进度通知。dataTransfer 任务通知随任务结束被系统移除，
  /// 但 downloadTemplate 进度通知是我们自己 publish 的，必须自行撤销。
  /// 幂等：重复调用/无通知时静默返回。
  private cancelProgressNotifications(): void {
    const ids = this.progressNotificationIds;
    this.progressNotificationIds = [];
    for (const id of ids) {
      notificationManager.cancel(id).catch((error: BusinessError): void => {
        // 1600002: 通知已不存在，视为清理成功
        if (error.code !== 1600002) {
          console.error("BackgroundTask",
            `cancel notification failed, id: ${id}, code: ${error.code}, msg: ${error.message}`);
        }
      });
    }
  }

  private startKeepAlive(): void {
    this.keepAliveTimer = setInterval((): void => {
      this.publish();
    }, 4 * 60 * 1000);
  }

  private listenSystemCancel(): void {
    try {
      backgroundTaskManager.on("continuousTaskCancel",
        (info: backgroundTaskManager.ContinuousTaskCancelInfo) => {
          // info.id 是「被取消的长时任务 Id」，与通知 Id 不同（hilog 现场：任务 25499、
          // 通知 26x），不能只拿 notificationId 比。且并非所有取消原因都会回调 HAP，
          // 所以 Id 匹配不能作为「清理状态」的唯一入口：
          // - 长时任务 Id 已知：能对上才清理；对不上可能是同应用其它类型的任务
          //   （如 audioPlayback），交给对账兜底；
          // - 长时任务 Id 未知：无法区分任务，按「就是本应用当前任务」清理，
          //   宁可多清理一次，也避免僵尸 running 挡住后续申请。
          const idVerifiable: boolean = this.continuousTaskId >= 0;
          const matched: boolean = !idVerifiable ||
            info.id === this.continuousTaskId || info.id === this.notificationId;
          console.warn("BackgroundTask",
            `continuousTaskCancel: id ${info.id}, reason ${info.reason}, localTask ${this.continuousTaskId}, ` +
            `notification ${this.notificationId}, matched ${matched}`);
          if (matched) {
            this.clearRunningState("continuousTaskCancel");
          }
        });
    } catch (error) {
      console.error("BackgroundTask", `listen cancel failed: ${(error as BusinessError).message}`);
    }
  }

  /// 只清本地「任务在运行」的状态，不调用系统接口。
  /// 用于取消回调与对账发现任务已不存在时，避免僵尸状态挡住后续幂等申请。
  private clearRunningState(reason: string): void {
    this.running = false;
    this.notificationId = -1;
    this.continuousTaskId = -1;
    if (this.keepAliveTimer !== -1) {
      clearInterval(this.keepAliveTimer);
      this.keepAliveTimer = -1;
    }
    this.cancelProgressNotifications();
    console.warn("BackgroundTask", "running state cleared: " + reason);
  }

  /// 按文档 updateProcess 示例更新实况窗进度，3s 节流。
  /// 三方应用不能直接发 NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW（系统应用
  /// 专属，会报 202）；任务申请成功后系统已代为创建系统实况窗，三方只
  /// 需携带同 id + downloadTemplate 模板 publish 即可更新其进度。
  private publish(): void {
    if (!this.running || this.notificationId < 0 || this.lastProgress < 0) {
      return;
    }
    const now: number = Date.now();
    if (now - this.lastPublish < 3 * 1000) {
      return;
    }
    this.lastPublish = now;
    const progress: number = Math.floor(this.lastProgress);
    const request: notificationManager.NotificationRequest = {
      id: this.notificationId,
      notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
      // 内容占位：实际展示样式由 downloadTemplate 模板渲染
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: '后台下载',
          text: `进度 ${progress}%`,
        },
      },
      template: {
        name: 'downloadTemplate',
        data: {
          title: '离线缓存中...',
          fileName: this.remaining,
          progressValue: progress,
        },
      },
    };
    notificationManager.publish(request).then((): void => {
      if (!this.progressNotificationIds.includes(this.notificationId)) {
        this.progressNotificationIds.push(this.notificationId);
      }
    }).catch((error: BusinessError): void => {
      console.error("BackgroundTask",
        `publish progress failed, code: ${error.code}, msg: ${error.message}`);
    });
  }
}
