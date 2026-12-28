> [!IMPORTANT]
> **提交 PR 前请先确认归属：**
> 本仓库是 [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的 **HarmonyOS / OpenHarmony 移植分支（`ohos`）**。
> - **与鸿蒙平台无关的通用功能新增、通用 UI 改版或上游共有 Bug 修复，请直接向上游仓库提交 PR**，避免造成后续同步上游的长期合并冲突。
> - 提交前请先阅读 [AGENT.md](https://github.com/dev4harmony/PiliPlus/blob/ohos/AGENT.md) 了解鸿蒙适配层边界、核心底座不变式与验证清单。

## 变更类型

- [ ] 鸿蒙端特有 Bug 修复
- [ ] 鸿蒙平台适配 / 鸿蒙独有系统能力增强
- [ ] 同步上游 `bggRGjQaUbCoE/PiliPlus` 更新
- [ ] 鸿蒙构建、CI 或文档改进

## 变更说明

<!-- 请简述本次改动内容、原因以及验证环境（设备型号 / HarmonyOS 版本） -->

- 关联 Issue：`Closes #`（如无请删除）

## 提交前自查清单

- [ ] 本次改动仅涉及鸿蒙适配、鸿蒙专属修复、上游同步或文档，未夹带与鸿蒙无关的通用产品功能
- [ ] 未改动非鸿蒙平台原生代码（`android/`、`ios/`、`windows/`、`linux/`、`macos/`）或非鸿蒙 CI
- [ ] 未提交本机私有配置（`.vscode/settings.json`、`.vscode/env.json`、`ohos/build-profile.json5`）
- [ ] 未随意删除重建 `pubspec.lock`，未引入上游私有 Flutter SDK 补丁 API
- [ ] 已通过 `dart analyze --no-fatal-warnings`（0 error）及必要的鸿蒙构建或真机验证（纯文档改动可忽略此项）
