// 上游 `lib/common/widgets/flutter/text/text.dart` 提供 `BaseText` 与
// `createRichText` 钩子，`TextMore` / `TextEllipsis` 通过重写它替换 render object。
//
// 鸿蒙侧活跃的 `Text` 是 material_ui shim 的 compat `Text`（带选中高亮修正），
// 为不复制第二套 Text 实现，`BaseText` 放在
// `packages/material_ui/lib/src/compat/text.dart`，这里只做转出，保持上游 import 路径。
export 'package:material_ui/material_ui.dart' show BaseText;
