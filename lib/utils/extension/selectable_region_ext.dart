// 上游 2.2.1 的 `SelectableRegionStateExt` 直接实现在本文件里，但依赖
// `lib/scripts/selectable_region.patch` 把 `SelectableRegionState` 的私有成员
// （`selectable` / `selectionDelegate`）放出来。
//
// 鸿蒙用的 Flutter SDK 不打这个补丁，应用层拿不到这两个私有字段，所以扩展的
// 等价实现放在 material_ui 鸿蒙 fork 里 —— 选中文字改由 fork 的 `SelectionArea`
// 容器缓存提供，其余方法与上游逐字一致。
//
// 这里只做转出，所有调用点保持上游写法：
//   state.selectedText / state.isUncollapsed / state.addLaunchMenuIfNeeded(...)
// 等价实现见 material_ui fork 的 lib/src/selection_region_ext.dart。
export 'package:material_ui/selection_region_ext.dart'
    show SelectableRegionStateExt;
