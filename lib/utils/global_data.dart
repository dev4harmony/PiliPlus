import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:os_type/os_type.dart';

class GlobalData {
  late int imgQuality = Pref.picQuality;

  num? coins;

  void afterCoin(num coin) {
    if (coins != null) {
      coins = coins! - coin;
    }
  }

  late Set<int> blackMids = Pref.blackMids;

  late bool dynamicsWaterfallFlow = Pref.dynamicsWaterfallFlow;

  late bool showMedal = Pref.showMedal;

  // 鸿蒙横屏适配由设备形态与折展状态实时决定，不能缓存启动旧值。
  late bool _horizontalScreen = Pref.horizontalScreen;
  bool get horizontalScreen =>
      OS.isHarmony ? Pref.horizontalScreen : _horizontalScreen;
  set horizontalScreen(bool value) => _horizontalScreen = value;

  // 私有构造函数
  GlobalData._();

  // 单例实例
  static final GlobalData _instance = GlobalData._();

  // 获取全局实例
  factory GlobalData() => _instance;
}

extension IterableExt<E> on Iterable<E> {
  Iterable<E> whereNotBlocked(Object? /* mid */ Function(E element) test) =>
      where((e) => !GlobalData().blackMids.contains(test(e)));
}
