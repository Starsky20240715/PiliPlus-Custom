import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

class RcmdController extends CommonListController with RefreshImplMixin {
  /// 单次刷新最多连续补拉次数，避免过滤规则过严时死循环或触发风控
  static const int _maxFetchAttempts = 4;

  late bool enableSaveLastData = Pref.enableSaveLastData;

  /// 可在设置页切换后立即生效，无需重启
  RcmdSource rcmdSource = Pref.rcmdSource;

  /// 单次下拉刷新目标视频数量（0 表示沿用接口原始返回数量）
  late int refreshCount = Pref.rcmdRefreshCount;

  /// 余量缓冲池：补拉超出的视频暂存此处，下次刷新或上滑加载优先消费
  final List<dynamic> _buffer = <dynamic>[];
  int _fetchIdx = 0;

  int? lastRefreshAt;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  @override
  bool get isEnd => false;

  @override
  void onInit() {
    super.onInit();
    page = 0;
    queryData();
  }

  void clearBuffer() {
    _buffer.clear();
    _fetchIdx = 0;
  }

  Future<LoadingState<List<dynamic>>> _fetchBatch(int freshIdx) {
    return switch (rcmdSource) {
      RcmdSource.app => VideoHttp.rcmdVideoListApp(freshIdx: freshIdx),
      // 桌面端：与官方 Windows 客户端一致，每次请求 30 条
      RcmdSource.desktop => VideoHttp.rcmdVideoList(
        freshIdx: freshIdx,
        ps: 30,
        desktop: true,
      ),
      RcmdSource.web => VideoHttp.rcmdVideoList(freshIdx: freshIdx, ps: 20),
    };
  }

  Object? _itemKey(dynamic item) {
    if (item is RcmdVideoItemAppModel) {
      return item.bvid ?? item.aid ?? item.param;
    }
    if (item is BaseVideoItemModel) {
      return item.bvid ?? item.aid;
    }
    if (item is BaseSimpleVideoItemModel) {
      return item.bvid;
    }
    return item.hashCode;
  }

  bool _isBlockedUp(dynamic item) {
    if (item is BaseSimpleVideoItemModel) {
      final mid = item.owner.mid;
      if (mid != null &&
          (GlobalData().blackMids.contains(mid) ||
              GlobalData().isNotInterestedUp(mid))) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<LoadingState> customGetData() async {
    final int target = refreshCount;
    if (target <= 0) {
      return _fetchBatch(page);
    }

    // 收集当前列表头部已展示视频的去重键，避免刷出重复卡片
    final seen = <Object>{};
    if (loadingState.value case Success(:final response) when response != null) {
      for (final existing in response.take(60)) {
        final key = _itemKey(existing);
        if (key != null) seen.add(key);
      }
    }

    final collected = <dynamic>[];

    void absorb(Iterable<dynamic> items) {
      for (final item in items) {
        if (_isBlockedUp(item)) continue;
        final key = _itemKey(item);
        if (key != null && !seen.add(key)) continue;
        collected.add(item);
      }
    }

    // 先消费余量缓冲池中的视频（零浪费）
    if (_buffer.isNotEmpty) {
      final cached = List<dynamic>.from(_buffer);
      _buffer.clear();
      absorb(cached);
    }

    final bool isRefreshBatch = page == 0;
    final int needCount = isRefreshBatch ? target : target;
    LoadingState? lastError;

    // 数量不足时静默补拉，直至凑够目标数量或达到安全上限
    int attempts = 0;
    while (collected.length < needCount && attempts < _maxFetchAttempts) {
      attempts++;
      final int idx = _fetchIdx++;
      final res = await _fetchBatch(idx);
      if (res case Success(:final response)) {
        absorb(response);
        if (response.isEmpty && attempts >= 2) {
          break;
        }
      } else {
        lastError = res;
        break;
      }
    }

    if (collected.isEmpty) {
      return lastError ?? const Success(<dynamic>[]);
    }

    // 下拉刷新时精准截取目标数量，多余视频压回缓冲池头部供下次秒出
    if (isRefreshBatch && collected.length > target) {
      _buffer.insertAll(0, collected.sublist(target));
      return Success(collected.sublist(0, target));
    }

    return Success(collected);
  }

  @override
  bool handleError(String? errMsg) {
    return enableSaveLastData;
  }

  @override
  void handleListResponse(List dataList) {
    if (enableSaveLastData && page == 0) {
      if (loadingState.value case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          if (savedRcmdTip) {
            lastRefreshAt = dataList.length;
          }
          if (response.length > 200) {
            dataList.addAll(response.take(50));
          } else {
            dataList.addAll(response);
          }
        }
      }
    }
  }

  @override
  Future<void> onRefresh() {
    page = 0;
    isEnd = false;
    return queryData();
  }

  @override
  Future<void> onReload() {
    clearBuffer();
    return super.onReload();
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}
