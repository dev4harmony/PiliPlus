# 鸿蒙看门狗重启与播放恢复

## 1. 目标

应用在以下任一条件下**不退出到桌面地重启进程**，并在新进程启动后恢复到重启前
正在播放的视频（没有播放则不恢复）：

- 本应用显存占用超过 1.5GB；
- 进入后台超过阈值。**测试期临时改为 15 秒**（正式值 3 小时）。

**仅手机生效**：平板 / 2in1 上不轮询显存、不判定后台时长、不重启（系统侧
保留窗口的重启接口本身也只在 Phone 上可用）。

## 2. 文件与职责

| 文件 | 职责 |
| --- | --- |
| [AppRestart.ets](../ohos/entry/src/main/ets/common/AppRestart.ets) | 重启管理器：拉播放快照 → 落盘 → 调系统重启接口；新进程冷启动时把快照写回 `PlaybackStateStore.pending`；设备门槛与阈值常量 |
| [AppRestartWatchdog.ets](../ohos/entry/src/main/ets/common/AppRestartWatchdog.ets) | 看门狗：轮询显存（`hidebug.getGraphicsMemory`）、记录后台时长、超阈值触发重启 |
| [EntryAbility.ets](../ohos/entry/src/main/ets/entryability/EntryAbility.ets) | 生命周期接入：`onCreate` 恢复快照 + attach 看门狗；`onForeground` / `onBackground` 驱动后台时长判定；`onDestroy` detach |
| [PlaybackStateStore.ets](../ohos/entry/src/main/ets/common/PlaybackStateStore.ets) | 播放状态公共存储，见 [harmony-playback-state-store.md](./harmony-playback-state-store.md) |
| [HarmonyChannel.ets](../ohos/entry/src/main/ets/plugins/HarmonyChannel.ets) | 通道桥接：向 Store 注入拉取能力、`getPendingContinuation` 消费待恢复数据 |
| [continuation.dart](../lib/harmony_adapt/continuation.dart) | 既有恢复跳转，本次未改 |

## 3. 重启接口

依据「应用重启」开发指南（Ability Kit / 应用生命周期 / 应用重启）：

| 接口 | 起始版本 | 行为 | 设备限制 |
| --- | --- | --- | --- |
| `UIAbilityContext.restartApp(want)` | API 22 | 重启当前 UIAbility 所在进程，保留应用窗口（刷新至初始状态），**不露出桌面** | 仅 Phone，其他设备返回 801 |
| `ApplicationContext.restartApp(want)` | API 12 | 重启应用并拉起指定 UIAbility，不保留窗口，会看到桌面 | 无（本项目**不使用**） |

实现策略：

1. 设备门槛：`deviceInfo.deviceType === 'phone'` 才生效，平板 / 2in1 直接忽略；
2. 只调 `UIAbilityContext.restartApp`（不露出桌面）。不用会露出桌面的
   `ApplicationContext.restartApp` 兜底——非手机设备按需求根本不该重启；
3. `16000065`（未获焦）时隔 800ms 重试，最多 3 次：从后台回前台或定时触发时，
   焦点可能尚未落到窗口上；
4. 其他错误（频繁重启 16000064 等）记日志并中止，同时撤掉已落盘的快照。

该接口不会触发 Ability 的 onDestroy，且 3 秒内重复调用会返回 16000064，
所以管理器侧用 `restarting`、看门狗用 `triggering` 做单飞保护。

## 4. 播放恢复链路

重启会换新进程，进程内的 `playbackStateStore` 必然丢失，所以快照要落盘到
Preferences（`app_restart_state` / `pending_playback`，同步读、`flush` 后才重启）。

```text
appRestartWatchdog（显存超阈值 / 后台时长超阈值）
  -> appRestart.restart(context, reason)
  -> playbackStateStore.refreshCurrent()        // 通道向 Dart 拉当前播放快照，1500ms 超时
  -> 有快照：putSync + await flush() 落盘
     无快照：清掉旧落盘
  -> UIAbilityContext.restartApp(want)          // 保留窗口，不露出桌面
       └─ 16000065 未获焦 -> 800ms 后重试（最多 3 次）

新进程
  -> EntryAbility.onCreate
  -> appRestart.consumePendingPlaybackState()   // 同步读 Preferences，删除并写入 Store.pending
  -> appRestartWatchdog.attach()                // 重新开始轮询
  -> Dart 首帧后 HarmonyChannel.checkPendingContinuation()
  -> getPendingContinuation -> Store.takePending()
  -> HarmonyContinuation.restore(json)          // 既有接续恢复：按 type 跳视频/直播/音频/专栏
```

快照内容与接续完全一致（`HarmonyContinuation.currentState()` 生成，含 `progress`、
`playing` 等），因此恢复走的也是**应用接续的既有恢复代码**，Dart 侧零改动：
视频页会带 `progress` 续播、`autoPlay` 沿用快照里的播放/暂停状态。

没有正在播放的内容时 `refreshCurrent()` 返回 null，不写快照，重启后正常进入首页。

## 5. 自动触发

### 5.1 显存

- 接口：`hidebug.getGraphicsMemory()`（`@kit.PerformanceAnalysisKit`，API 14，
  返回应用 GL + Graph 显存，单位 KB，异步 IPC）；
- 轮询：前台每 2 秒一次，串行调用；`polling` 防止请求堆积；
- 判定：`kb * 1024 >= WATCHDOG_VIDEO_MEMORY_LIMIT_BYTES`（1.5GB）时触发
  `AppRestartReason.VIDEO_MEMORY`；
- 读取失败只记日志，不触发重启。

### 5.2 后台时长

- `EntryAbility.onBackground` → `appRestartWatchdog.onBackground()` 记录时间戳；
- `EntryAbility.onForeground` → 计算后台时长，`>= WATCHDOG_BACKGROUND_LIMIT_MS`
  时触发 `AppRestartReason.BACKGROUND_TIMEOUT`；
- **测试期 `WATCHDOG_BACKGROUND_LIMIT_MS = 15 * 1000`**（15 秒），正式值恢复为
  `3 * 60 * 60 * 1000`（3 小时）；
- 为什么回到前台才触发：`restartApp` 要求应用获焦，后台期间调用会返回
  `16000065`，因此只能在回前台时补做重启。测试步骤：播放视频 → 按 Home 回到
  桌面停留 15 秒以上 → 回到应用，约 1 秒内应用在窗口内重启并回到该视频续播。

## 6. 边界与限制

- 保留窗口的重启**仅手机可用**（API 22+），平板 / 2in1 上本功能整体不生效；
- 重启接口要求应用处于获焦状态，后台期间不能直接重启，后台时长超阈值只能在
  回到前台时补做；
- 重启不触发 onDestroy：后台任务、播放器、网络连接等旧状态由系统随进程清理，
  不在应用层收尾；
- 落盘只有一份快照，后一次覆盖前一次；消费即删除，恢复只发生一次；
- 显存轮询会持续产生轻量 IPC，正式上线前应结合看门狗开关/采样策略评估开销。
