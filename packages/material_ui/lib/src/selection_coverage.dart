/// 选区手柄 / 工具栏的「本行被其他组件完全覆盖」检测。
///
/// ## 为什么需要
///
/// 选区手柄和工具栏都画在 Overlay 里，层级高于页面内容。当它们所属的那一行文字
/// 被别的组件盖住时（浮层、贴片、另一个选区的手柄层、半透明遮罩……），手柄会孤零零
/// 浮在遮罩上方，看起来像「错误位置」；工具栏同理，压在被遮住的位置上毫无意义。
///
/// ## 怎么判定「覆盖」
///
/// 用真实渲染树的命中测试（`WidgetsBinding.hitTestInView`）取该点自上而下的命中链：
///
/// 1. 跳过**我们自己**的手柄 / 工具栏（它们也在 Overlay 里，必然压在最上面）。
///    靠 [RenderSelectionChrome] 这层标记渲染对象认出来。
/// 2. 命中链里第一个非自身的对象，如果属于**当前选区的文字段落**，说明文字在上面
///    → 没被覆盖。
/// 3. 若第一个非自身对象是别的组件，说明有东西压在文字上方 → 判定为覆盖。
///
/// 只做**视觉隐藏**，不改选区状态。
library;

import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/src/compat/paragraph.dart' as compat;
import 'package:flutter/widgets.dart';

/// 标记「这是本包自己画的选区装饰」（手柄、工具栏）。
class RenderSelectionChrome extends RenderProxyBox {
  /// 创建标记。
  RenderSelectionChrome();
}

/// 给选区装饰套一层标记（见 [RenderSelectionChrome]）。
class SelectionChromeScope extends SingleChildRenderObjectWidget {
  /// 创建标记层。
  const SelectionChromeScope({super.key, required super.child});

  @override
  RenderSelectionChrome createRenderObject(BuildContext context) =>
      RenderSelectionChrome();

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSelectionChrome renderObject,
  ) {}
}

/// 选区装饰（手柄/工具栏）的强制重查信号。
///
/// 覆盖状态主要因**页面滚动**而变：内容滑走之后，原来遮住的浮层可能露出手柄，
/// 或反过来。滚动不会让手柄的 widget 重建，Overlay 里的手柄也收不到页面子树里的
/// [ScrollNotification]，所以由选区作用域（在页面子树里）监听滚动，结束后把信号
/// 推给所有正在显示的手柄。
class SelectionCoverageSignal extends ChangeNotifier {
  SelectionCoverageSignal._();

  static final SelectionCoverageSignal instance = SelectionCoverageSignal._();

  /// 请求所有选区装饰重新检测覆盖状态（滚动结束、页面尺寸变化等时候调用）。
  void requestRecheck() => notifyListeners();
}

/// 当前选区的文字段落注册表。
class SelectionTextRegistry {
  const SelectionTextRegistry._();

  static final Set<RenderObject> _paragraphs = <RenderObject>{};

  /// 用最新的一批段落替换注册表内容。
  static void update(Iterable<RenderObject> paragraphs) {
    _paragraphs
      ..clear()
      ..addAll(paragraphs);
  }

  /// 清空注册表（选区取消 / 作用域销毁时调用）。
  static void clear() => _paragraphs.clear();

  /// 当前登记的段落集合（只读视图）。
  static Iterable<RenderObject> get paragraphs => _paragraphs;

  /// 找出包含 [globalPosition] 的段落。
  static RenderObject? paragraphAt(Rect rect) => _paragraphAt(rect.center) ??
      _paragraphAt(Offset(rect.left, rect.center.dy)) ??
      _paragraphAt(Offset(rect.right, rect.center.dy));

  /// 段落内 [dy] 那一行的**文字**矩形（已收进段落可视范围）。
  ///
  /// 行信息来自 [RenderParagraph] 的逐行 box：直接对整段取 box 再按 dy 命中。
  /// 取到的矩形是文字真实占用的横向范围，用来做命中测试才不会被手柄盒子干扰。
  static Rect? textRectOf(RenderObject paragraph, double dy) {
    if (!paragraph.attached) {
      return null;
    }
    // shim 接管 Text 后，业务文本由 compat.RenderParagraph 渲染；专栏/纯 SDK 路径
    // 仍是 SDK 的 RenderParagraph。两套都要能取行框。
    final String plainText = switch (paragraph) {
      RenderParagraph p => p.text.toPlainText(),
      compat.RenderParagraph p => p.text.toPlainText(),
      _ => '',
    };
    if (plainText.isEmpty) {
      return null;
    }
    const TextSelection entire = TextSelection(baseOffset: 0, extentOffset: 1);
    final List<TextBox> boxes = switch (paragraph) {
      RenderParagraph p => p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: plainText.length),
        boxHeightStyle: BoxHeightStyle.max,
      ),
      compat.RenderParagraph p => p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: plainText.length),
        boxHeightStyle: BoxHeightStyle.max,
      ),
      _ => const <TextBox>[],
    };
    final Matrix4 transform = paragraph.getTransformTo(null);
    for (final TextBox box in boxes) {
      final Rect globalBox =
          MatrixUtils.transformRect(transform, box.toRect());
      if (dy < globalBox.top || dy > globalBox.bottom) {
        continue;
      }
      return globalBox;
    }
    return null;
  }

  /// [node] 自身或它的任一祖先是已注册的文字段落。
  static bool containsAncestorOf(RenderObject node) {
    if (_paragraphs.isEmpty) {
      return false;
    }
    RenderObject? current = node;
    while (current != null) {
      if (_paragraphs.contains(current)) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// 命中测试；树里还有未布局的节点时返回 false（跳过这一帧的检测）。
bool _safeHitTest(HitTestResult result, Offset position, int viewId) {
  try {
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    return true;
  } on Object {
    // 菜单/手柄刚插入、或某节点 NEEDS-LAYOUT 时，命中测试会断言；跳过即可。
    return false;
  }
}

bool _isSelectionChrome(RenderObject node) {
  RenderObject? current = node;
  while (current != null) {
    if (current is RenderSelectionChrome) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

/// [globalPosition] 是否落在某个已注册的文字段落上。
///
/// 用段落的全局矩形判断，而不是命中测试：手柄的盒子比文字宽（球+热区），
/// 盒子边缘常常落在文字区域之外，那种位置谈不上「被盖住」。
RenderObject? _paragraphAt(Offset globalPosition) {
  for (final RenderObject paragraph in SelectionTextRegistry.paragraphs) {
    if (paragraph is! RenderBox || !paragraph.attached || !paragraph.hasSize) {
      continue;
    }
    final Rect rect =
        paragraph.localToGlobal(Offset.zero) & paragraph.size;
    if (rect.contains(globalPosition)) {
      return paragraph;
    }
  }
  return null;
}

/// [globalPosition] 处，文字是否被**别的组件**压住了。
///
/// 判定方式：取该点的命中链（自上而下）。若链里在我们自己的选区装饰之后，
/// 还有**任何**非文字对象排在「该点的文字段落」之前，就说明有东西压在文字上方。
///
/// - 点在文字范围之外（[paragraph] 为 null）→ 不算被盖住；
/// - 命中链里没有文字（被完全挡死，比如不透明浮层）→ 算被盖住。
bool isPointCoveredByOthers(Offset globalPosition, int viewId) {
  final RenderObject? paragraph = _paragraphAt(globalPosition);
  if (paragraph == null) {
    return false;
  }
  // 命中测试必须**从这里真正的文字位置**出发才公平：手柄盒子和工具栏都在 Overlay
  // 里、层级最高，用它们自己的坐标去命中测试会永远先命中它们自己，看不到下层。
  // 而手柄盒子恰好压在它所属那一行文字上，所以这里换成该行文字的坐标来测。
  final HitTestResult result = HitTestResult();
  if (!_safeHitTest(result, globalPosition, viewId)) {
    return false;
  }
  for (final HitTestEntry entry in result.path) {
    final Object target = entry.target;
    if (target is! RenderObject) {
      continue;
    }
    // 命中链上「文字之前」的那些层里，绝大多数是布局 / 语义 / 动画的包装
    // （RenderPadding、RenderPositionedBox、AnimatedOpacity、Semantics……）：它们只是
    // 经过，不代表有东西压在上面。真正会遮挡内容的只有**会画出可见内容**的层。
    if (_isSelectionChrome(target)) {
      // 我们自己画的手柄 / 工具栏，本来就在最上层。
      continue;
    }
    if (SelectionTextRegistry.containsAncestorOf(target)) {
      // 走到了本段文字 => 文字没有被挡住。
      return false;
    }
    if (_drawsVisibleContent(target)) {
      return true;
    }
  }
  // 链上只有包装层（例如被 ClipRect 裁掉那一截）：按未覆盖处理，
  // 免得把「手柄伸到文字外的那一小块」误判成被遮住。
  return false;
}

/// [node] 是否是一个会**画出可见内容**的层（用来区分「包装层」和「真遮罩」）。
bool _drawsVisibleContent(RenderObject node) {
  if (node is RenderImage) {
    return true;
  }
  // Container / ColoredBox / DecoratedBox / PhysicalModel 都会填一块底色。
  final String typeName = node.runtimeType.toString();
  return typeName.contains('DecoratedBox') ||
      typeName.contains('ColoredBox') ||
      typeName.contains('PhysicalModel') ||
      typeName.contains('PhysicalShape');
}

/// [rowRect] 这一行是否被其他组件**完全**覆盖（全局坐标）。
///
/// 先把这个矩形收进实际文字区域（手柄盒子比文字宽），再沿水平取三个采样点
/// （左 / 中 / 右）：只有**全部**被覆盖才算「完全覆盖」。纵向取行的中线，
/// 避开行距与相邻行。
bool isRowFullyCoveredByOthers(Rect rowRect, int viewId) {
  if (rowRect.isEmpty) {
    return false;
  }
  if (!rowRect.top.isFinite ||
      !rowRect.bottom.isFinite ||
      !rowRect.left.isFinite ||
      !rowRect.right.isFinite) {
    return false;
  }
  final double y = (rowRect.top + rowRect.bottom) / 2;
  // 行中线落在哪个段落上：只在这个段落的水平范围内采样。
  final RenderObject? paragraph =
      _paragraphAt(Offset(rowRect.center.dx, y)) ??
          _paragraphAt(Offset(rowRect.left, y)) ??
          _paragraphAt(Offset(rowRect.right, y));
  if (paragraph == null) {
    return false;
  }
  final Rect paragraphRect =
      (paragraph as RenderBox).localToGlobal(Offset.zero) & paragraph.size;
  final double left = math.max(rowRect.left, paragraphRect.left);
  final double right = math.min(rowRect.right, paragraphRect.right);
  if (right - left <= 0) {
    return false;
  }
  final double inset = (right - left) < 24 ? (right - left) / 4 : 8;
  final List<double> xs = <double>[
    left + inset,
    (left + right) / 2,
    right - inset,
  ];
  for (final double x in xs) {
    if (!isPointCoveredByOthers(Offset(x, y), viewId)) {
      return false;
    }
  }
  return true;
}

/// [textRect]（**文字**的矩形，不是手柄盒子）这一行是否被其他组件完全覆盖。
///
/// 与 [isRowFullyCoveredByOthers] 的区别：本函数相信传入的就是文字区域，
/// 内部先把命中链里属于「我们自己」的部分剥掉再看有没有别的东西压在最上面。
/// 手柄调用它时要传**它所属那一行文字**的矩形 —— 传手柄自己的盒子永远是错的
/// （手柄在 Overlay 最上层，命中测试只会命中它自己）。
///
/// [paragraph] 是该行所属的文字段落；命中链里遇到它（或其祖先）就算没被遮住。
bool isTextRectCoveredByOthers(
  Rect textRect,
  int viewId, {
  required RenderObject paragraph,
}) {
  if (textRect.isEmpty) {
    return false;
  }
  final double y = (textRect.top + textRect.bottom) / 2;
  final double inset = textRect.width < 24 ? textRect.width / 4 : 8;
  final List<double> xs = <double>[
    textRect.left + inset,
    (textRect.left + textRect.right) / 2,
    textRect.right - inset,
  ];
  for (final double x in xs) {
    if (!_isPointCoveredByOthersIgnoringChrome(
      Offset(x, y),
      viewId,
      paragraph,
    )) {
      return false;
    }
  }
  return true;
}

bool _isPointCoveredByOthersIgnoringChrome(
  Offset globalPosition,
  int viewId,
  RenderObject paragraph,
) {
  final HitTestResult result = HitTestResult();
  if (!_safeHitTest(result, globalPosition, viewId)) {
    return false;
  }
  for (final HitTestEntry entry in result.path) {
    final Object target = entry.target;
    if (target is! RenderObject) {
      continue;
    }
    if (_isSelectionChrome(target)) {
      continue;
    }
    if (target == paragraph ||
        SelectionTextRegistry.containsAncestorOf(target) ||
        _isDescendantOf(target, paragraph)) {
      // 走到了这段文字本身 => 没被别的组件挡住。
      return false;
    }
    if (_drawsVisibleContent(target)) {
      // 有会画东西的层压在文字前面 => 被挡住。
      return true;
    }
    if (!_isPureWrapper(target)) {
      // 不是纯包装层（有自己命中逻辑的组件）且排在文字之前 =>
      // 它先接到了这一点，说明它盖在这里。
      return true;
    }
  }
  return false;
}

/// 常见的「只做布局/语义、不画内容」的包装层。
///
/// 这些层在命中链里出现只代表走过，不代表有东西遮挡；除它们之外的对象若排在
/// 文字之前，就认为确实有组件压在上面。
bool _isPureWrapper(RenderObject node) {
  final String name = node.runtimeType.toString();
  return name.contains('Padding') ||
      name.contains('PositionedBox') ||
      name.contains('ConstrainedBox') ||
      name.contains('Semantics') ||
      name.contains('AnimatedOpacity') ||
      name.contains('TapRegion') ||
      name.contains('IgnorePointer') ||
      name.contains('RepaintBoundary') ||
      name.contains('Offstage') ||
      name.contains('View') ||
      name.contains('Stack') ||
      name.contains('InkFeatures') ||
      name.contains('LayoutBuilder') ||
      name.contains('AutoFitScale') ||
      name.contains('TapRegionSurface') ||
      name.contains('Theater') ||
      name.contains('MultiChildLayout') ||
      name.contains('AbsorbPointer') ||
      name.contains('PointerListener') ||
      name.contains('MouseRegion') ||
      name.contains('LeaderLayer') ||
      name.contains('Visibility');
}

/// [node] 是否是 [ancestor] 的后代。
bool _isDescendantOf(RenderObject node, RenderObject ancestor) {
  RenderObject? current = node;
  while (current != null) {
    if (current == ancestor) {
      return true;
    }
    current = current.parent;
  }
  return false;
}
