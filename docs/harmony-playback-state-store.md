# 鸿蒙播放状态公共存储（PlaybackStateStore）

## 1. 背景与目标

应用接续（跨设备流转）需要把本机当前播放内容的标识、进度、播放/暂停状态
交给对端。改动前，这份 JSON 播放状态有两个私有落点：

- 对端收到的数据存在 `HarmonyChannel` 的私有字段 `pendingContinuation`，
  由 Dart 通过方法通道 `getPendingContinuation` 取走；
- 源端在 `onContinue` 时临时向 Flutter 拉一次当前状态，用完即丢。

由此带来三个问题：

1. 只有接续链路能访问这份数据，其他原生业务无法记录/读取当前播放状态；
2. 命名带 `Continuation`，与“接续”语义强绑定，容易误用；
3. 存储逻辑和 Flutter 通道逻辑混在插件类里，职责不清。

本次改动做的是**纯抽取 + 改名**：

- 新增 `ohos/entry/src/main/ets/common/PlaybackStateStore.ets`，作为进程内
  公共存储；
- `HarmonyChannel` 只保留通道桥接与通知；
- Dart 侧方法名、协议、行为均不变，也没有新增 Dart 接口。

## 2. 文件与职责

| 文件 | 职责 |
| --- | --- |
| [PlaybackStateStore.ets](../ohos/entry/src/main/ets/common/PlaybackStateStore.ets) | 公共存储：待取走播放状态、当前播放状态缓存、向 Flutter 拉取的能力注入 |
| [HarmonyChannel.ets](../ohos/entry/src/main/ets/plugins/HarmonyChannel.ets) | 通道桥接：读写公共存储、注入 provider、热启动通知 Dart |
| [EntryAbility.ets](../ohos/entry/src/main/ets/entryability/EntryAbility.ets) | 系统回调入口：对端接续数据写入公共存储（`setPendingPlaybackState`），源端从公共存储取当前状态（`getContinuationState`） |
| [continuation.dart](../lib/harmony_adapt/continuation.dart) | Dart 侧快照生成与跳转恢复（本次未改） |
| [harmony_channel.dart](../lib/harmony_adapt/harmony_channel.dart) | Dart 侧通道 handler（本次未改） |

## 3. 数据结构

存储内有两个槽：

### 3.1 pending：待 Flutter 取走的播放状态

- 内容：一段播放状态 JSON（视频/直播/音频/专栏等，`type` 区分）；
- 写入：任何原生业务都可 `setPending()`；当前接续入口是主要写入方；
- 消费：Flutter 桥调用 `takePending()`，取走即清空；
- 特点：写入本身不会主动通知 Flutter。Flutter 在**冷启动首帧后**主动取走；
  热启动由接续入口推送 `onContinuationRestore` 后再取走。
- 注意：其他业务写入 pending 后，Flutter 会按接续恢复流程处理这份数据，
  可能触发一次页面跳转；不需要立即恢复时请只写 `current`。

### 3.2 current：最近一次已知的当前播放状态

- 内容：同上，JSON 字符串；
- 写入：`setCurrent()`（业务直接记录）或 `refreshCurrent()`（向 Flutter
  拉取成功后自动缓存）；
- 读取：`getCurrent()` 读缓存；需要最新值时 `refreshCurrent()`；
- 特点：缓存不自动过期。只在 `refreshCurrent()`（含接续 `onContinue`）
  成功时更新；拉取失败不会清空旧缓存。

## 4. 公共 API

```ts
import { playbackStateStore } from '../common/PlaybackStateStore';
```

| 方法 | 说明 |
| --- | --- |
| `setPending(state: string): void` | 写入待 Flutter 取走的播放状态，覆盖上一份未取走的数据 |
| `peekPending(): string \| null` | 只读查看待取走数据，不消费 |
| `takePending(): string \| null` | 取走并清空，供 Flutter 桥消费；其他业务不要调用 |
| `clearPending(): void` | 清空待取走数据 |
| `setCurrent(state: string \| null): void` | 记录最近一次已知的当前播放状态；`null` 表示当前无播放 |
| `getCurrent(): string \| null` | 读取缓存，可能为空或过期 |
| `refreshCurrent(): Promise<string \| null>` | 向 Flutter 拉一次并更新缓存；成功返回最新值，失败返回 `null` 且保留旧缓存 |
| `setProvider(provider: PlaybackStateProvider \| null): void` | 仅 `HarmonyChannel` 在引擎挂载/卸载时调用，业务侧无需关心 |

`PlaybackStateFetchResult` 是内部拉取结果：

```ts
interface PlaybackStateFetchResult {
  ok: boolean;   // false：通道未就绪 / 异常 / 1500ms 超时
  state: string | null; // 播放状态 JSON；ok=true 时为 null 表示当前无播放
}
```

## 5. 典型用法（接续以外的业务）

```ts
import { playbackStateStore } from '../common/PlaybackStateStore';

// 1. 只读当前缓存，不触发通道调用
const cached: string | null = playbackStateStore.getCurrent();

// 2. 需要最新状态时主动拉一次（1500ms 超时兜底）
const latest: string | null = await playbackStateStore.refreshCurrent();
if (latest !== null) {
  // 自行解析 JSON
}

// 3. 业务侧已知当前播放状态时直接记录
playbackStateStore.setCurrent(somePlaybackJson);

// 4. 交给 Flutter 按接续恢复流程处理（冷启动首帧后取走）
playbackStateStore.setPending(somePlaybackJson);
```

## 6. 接续链路

### 6.1 源端：系统发起接续

```
EntryAbility.onContinue
  -> HarmonyChannel.getContinuationState()
  -> PlaybackStateStore.refreshCurrent()
  -> provider -> HarmonyChannel.pullPlaybackState()
  -> 通道方法 getContinuationState（Dart 生成快照，1500ms 超时）
  -> 成功：缓存 current 并返回 JSON；失败/超时：返回 null
  -> onContinue 按 null / 非 null 决定 REJECT / AGREE
```

### 6.2 对端：冷启动

```
EntryAbility.onCreate
  -> handleContinuation(want, notify=false)
  -> 保存到 Store.pending（不通知）
  -> restoreWindowStage
  -> Dart 首帧后主动 getPendingContinuation
  -> Store.takePending()（取走清空）
  -> Dart 跳转并恢复播放状态
```

### 6.3 对端：热启动

```
EntryAbility.onNewWant
  -> handleContinuation(want, notify=true)
  -> Store.setPending(data)
  -> 通道通知 onContinuationRestore
  -> Dart 拉取 getPendingContinuation
  -> Store.takePending()
  -> Dart 跳转并恢复播放状态
```

## 7. 行为兼容性

抽取前后以下行为保持不变：

- 冷启动只暂存、不推送；Dart 首帧后主动取走；
- 热启动暂存后推送 `onContinuationRestore`；
- 向 Flutter 拉当前状态仍有 1500ms 超时兜底；
- 拉取失败/超时/无播放时 `onContinue` 仍得到 `null` 并返回 `REJECT`；
- Dart 侧 `getContinuationState` / `getPendingContinuation` /
  `onContinuationRestore` 方法名和参数均未变化。

新增的 `current` 缓存只服务于公共接口，不参与 `onContinue` 的判定
（每次仍会重新拉取），因此不会因缓存过期而误发起接续。

## 8. 边界与限制

- **进程内**：Store 是 UIAbility 进程内单例。卡片 `FormAbility`、
  ExtensionAbility 等独立进程不共享内存；如需跨进程，应另加持久化实现，
  公共接口保持不变。
- **不主动推送**：`setPending()` 不会通知 Flutter，适合“等下次启动/下次
  接续时再恢复”的场景。
- **缓存时效**：`getCurrent()` 可能返回过期数据；需要准实时状态时用
  `refreshCurrent()`。
- **消费唯一性**：`takePending()` 只应由 Flutter 桥调用，业务侧读取用
  `peekPending()`，否则会抢走待恢复数据。
- **无 Dart 新接口**：Dart 侧仍是原有方法通道协议，其他原生业务不需要、
  也不能新增 Dart 侧公共 API。

## 9. 静态验证

本次改动未构建应用，只做静态检查：

- `dart analyze lib/harmony_adapt`：`No issues found!`
- `devecocli check lint` 检查
  [PlaybackStateStore.ets](../ohos/entry/src/main/ets/common/PlaybackStateStore.ets)、
  [HarmonyChannel.ets](../ohos/entry/src/main/ets/plugins/HarmonyChannel.ets)、
  [EntryAbility.ets](../ohos/entry/src/main/ets/entryability/EntryAbility.ets)：
  均无缺陷。项目当前未入库 `code-linter.json5`，验证时使用 DevEco 默认规则集的
  临时配置，跑完已删除。

Dart 侧未修改，因此接续恢复逻辑不受影响。
