part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveLikeMixin on GetxController, _LiveDataMixin, _LiveMedalMixin {
  Timer? _likeClickTimer;
  final RxInt likeClickTime = 0.obs;
  bool _autoLikeTriggered = false;

  void _stopLiveLikeTimer() {
    _likeClickTimer?.cancel();
    _likeClickTimer = null;
  }

  void onLikeTapDown(_) {
    _stopLiveLikeTimer();
    likeClickTime.value++;
  }

  void onLikeTapUp([_]) {
    _likeClickTimer ??= Timer(const Duration(milliseconds: 800), onLike);
  }

  Future<void> onLike() async {
    if (!isMainLogin) {
      likeClickTime.value = 0;
      return;
    }
    final res = await LiveHttp.liveLikeReport(
      clickTime: likeClickTime.value,
      roomId: roomId,
      uid: mid,
      anchorId: roomInfoH5.value?.roomInfo?.uid ?? ruid,
    );
    if (res.isSuccess) {
      SmartDialog.showToast('点赞成功');
    } else {
      res.toast();
    }
    likeClickTime.value = 0;
  }

  /// 进开播直播间自动点赞点亮（支持仅灰牌模式/全开播间模式，内置每日同房去重与防风控分批上报）
  Future<void> tryAutoLike({UinfoMedal? lookupMedal}) async {
    if (_autoLikeTriggered || !isMainLogin || ruid == null) return;
    _autoLikeTriggered = true;

    final mode = Pref.liveAutoLikeMode;
    if (mode == LiveAutoLikeMode.off) return;

    if (mode == LiveAutoLikeMode.unlitMedal) {
      if (lookupMedal == null || lookupMedal.isLight == 1) {
        return;
      }
    }

    final now = DateTime.now();
    final todayPrefix =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}:';
    final roomKey = '$todayPrefix$roomId';

    final rawList =
        (GStorage.localCache.get(LocalCacheKey.liveAutoLikeLog) as List?)
            ?.whereType<String>()
            .where((e) => e.startsWith(todayPrefix))
            .toList() ??
        <String>[];
    if (rawList.contains(roomKey)) {
      return;
    }

    // 自然延迟 1.5 秒并分两批上报，降低 412 风控概率
    await Future.delayed(const Duration(milliseconds: 1500));
    if (isClosed) return;

    final total = Pref.liveAutoLikeCount;
    final firstBatch = total ~/ 2;
    final secondBatch = total - firstBatch;
    final anchor = roomInfoH5.value?.roomInfo?.uid ?? ruid;

    final res1 = await LiveHttp.liveLikeReport(
      clickTime: firstBatch,
      roomId: roomId,
      uid: mid,
      anchorId: anchor,
    );
    if (isClosed || !res1.isSuccess) return;

    if (secondBatch > 0) {
      await Future.delayed(const Duration(milliseconds: 900));
      if (isClosed) return;
      final res2 = await LiveHttp.liveLikeReport(
        clickTime: secondBatch,
        roomId: roomId,
        uid: mid,
        anchorId: anchor,
      );
      if (isClosed || !res2.isSuccess) return;
    }

    rawList.add(roomKey);
    await GStorage.localCache.put(LocalCacheKey.liveAutoLikeLog, rawList);

    if (!isClosed) {
      getUserMedal();
      SmartDialog.showToast(
        mode == LiveAutoLikeMode.unlitMedal
            ? '已自动点赞 $total 次点亮粉丝牌'
            : '已自动点赞 $total 次',
      );
    }
  }

  @override
  void onClose() {
    _stopLiveLikeTimer();
    super.onClose();
  }
}
