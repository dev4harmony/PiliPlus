import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

/// 保持主窗的 HDR Video 所在位置和 State 固定。只增减上层的画中画纹理，
/// 使 XComponent 不因切换 PiP 布局而卸载，弹幕和字幕仍由外层绘制。
class OhosPipVideo extends StatelessWidget {
  const OhosPipVideo({
    super.key,
    required this.child,
    required this.textureId,
    required this.rect,
    required this.fit,
    required this.alignment,
    required this.aspectRatio,
    required this.fill,
  });

  final Widget child;
  final int? textureId;
  final ValueListenable<Rect?> rect;
  final BoxFit fit;
  final Alignment alignment;
  final double? aspectRatio;
  final Color fill;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      // PiP 只迁移 Flutter 主画布。仍绘制平台视图会让 HCPP 把上层纹理
      // 分到留在主窗的 overlay。透明度为零时保留布局和 State 并跳过绘制。
      Opacity(opacity: textureId == null ? 1 : 0, child: child),
      if (textureId case final id?)
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<Rect?>(
              valueListenable: rect,
              builder: (_, size, texture) {
                if (size == null || size.isEmpty) {
                  return const SizedBox.shrink();
                }
                return ColoredBox(
                  color: fill,
                  child: FittedBox(
                    fit: fit,
                    alignment: alignment,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: aspectRatio == null
                          ? size.width
                          : size.height * aspectRatio!,
                      height: size.height,
                      child: texture,
                    ),
                  ),
                );
              },
              child: Texture(textureId: id),
            ),
          ),
        ),
    ],
  );
}
