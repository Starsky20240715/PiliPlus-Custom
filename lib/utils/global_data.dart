import 'package:PiliPlus/utils/storage_pref.dart';

class GlobalData {
  int imgQuality = Pref.picQuality;

  num? coins;

  void afterCoin(num coin) {
    if (coins != null) {
      coins = coins! - coin;
    }
  }

  Set<int> blackMids = Pref.blackMids;

  /// 本地标记为「不感兴趣」的 UP 主（不拉黑账号，仅屏蔽首页推荐、热门与相关视频）
  Map<int, String> notInterestedUps = Pref.notInterestedUps;

  bool isNotInterestedUp(Object? mid) {
    if (notInterestedUps.isEmpty || mid == null) return false;
    final int? parsedMid = switch (mid) {
      int v => v,
      String s => int.tryParse(s),
      _ => null,
    };
    return parsedMid != null && notInterestedUps.containsKey(parsedMid);
  }

  bool dynamicsWaterfallFlow = Pref.dynamicsWaterfallFlow;

  bool showMedal = Pref.showMedal;

  bool horizontalScreen = Pref.horizontalScreen;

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
