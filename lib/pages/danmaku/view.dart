import 'dart:convert';
import 'dart:io' show Platform;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:material_ui/material_ui.dart';

/// 传入播放器控制器，监听播放进度，加载对应弹幕
class PlDanmaku extends StatefulWidget {
  final int cid;
  final PlPlayerController playerController;
  final bool isPipMode;
  final bool isFullScreen;
  final bool isFileSource;

  const PlDanmaku({
    super.key,
    required this.cid,
    required this.playerController,
    this.isPipMode = false,
    required this.isFullScreen,
    required this.isFileSource,
  });

  @override
  State<PlDanmaku> createState() => _PlDanmakuState();

  bool get notFullscreen => !isFullScreen || isPipMode;
}

class _PlDanmakuState extends State<PlDanmaku> {
  PlPlayerController get playerController => widget.playerController;

  late final PlDanmakuController _plDanmakuController;
  DanmakuController<DanmakuExtra>? _controller;
  int latestAddedPosition = -1;

  @override
  void initState() {
    super.initState();
    _plDanmakuController = PlDanmakuController(
      widget.cid,
      playerController,
      widget.isFileSource,
    );
    if (playerController.enableShowDanmaku.value) {
      if (widget.isFileSource) {
        _plDanmakuController.initFileDmIfNeeded();
      } else {
        _plDanmakuController.queryDanmaku(
          DmUtils.calcSegment(playerController.positionInMilliseconds),
        );
      }
    }
    playerController
      ..addStatusLister(playerListener)
      ..addPositionListener(videoPositionListen);
  }

  @override
  void didUpdateWidget(PlDanmaku oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notFullscreen != widget.notFullscreen &&
        !DanmakuOptions.sameFontScale) {
      _controller?.updateOption(
        DanmakuOptions.get(
          notFullscreen: widget.notFullscreen,
          speed: playerController.playbackSpeed,
        ),
      );
    }
    if (widget.cid != oldWidget.cid) {
      _plDanmakuController.reset(widget.cid);
      if (Platform.isIOS && IOSPipHelper.isActive) {
        IOSPipHelper.clearDanmaku();
      }
    }
  }

  // 播放器状态监听
  void playerListener(PlayerStatus status) {
    if (_controller case final controller?) {
      if (status.isPlaying) {
        controller.resume();
      } else {
        controller.pause();
      }
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  void videoPositionListen(Duration position) {
    if (!playerController.enableShowDanmaku.value) {
      return;
    }

    final bool iosPipDanmaku =
        Platform.isIOS && IOSPipHelper.isActive && !Pref.pipNoDanmaku;
    final bool renderToCanvas =
        _controller != null && (playerController.showDanmaku || widget.isPipMode);

    if (!renderToCanvas && !iosPipDanmaku) {
      return;
    }

    if (!playerController.playerStatus.isPlaying) {
      return;
    }

    int currentPosition = position.inMilliseconds;
    currentPosition -= currentPosition % 100; //取整百的毫秒数
    if (currentPosition == latestAddedPosition) {
      return;
    }
    latestAddedPosition = currentPosition;

    List<DanmakuElem>? currentDanmakuList = _plDanmakuController
        .getCurrentDanmaku(currentPosition);
    if (currentDanmakuList != null) {
      final blockColorful = DanmakuOptions.blockColorful;
      final danmakuWeight = DanmakuOptions.danmakuWeight;
      final blockTypes = DanmakuOptions.blockTypes;
      final bool hideScroll = blockTypes.contains(2);
      final bool hideBottom = blockTypes.contains(4);
      final bool hideTop = blockTypes.contains(5);
      final bool static2Scroll = DanmakuOptions.danmakuStatic2Scroll;
      final List<Map<String, Object>>? pipBatch = iosPipDanmaku
          ? <Map<String, Object>>[]
          : null;

      for (DanmakuElem e in currentDanmakuList) {
        if (e.weight < danmakuWeight) continue;
        if (e.mode == 7) {
          if (renderToCanvas) {
            try {
              _controller!.addDanmaku(
                SpecialDanmakuContentItem.fromList(
                  DmUtils.decimalToColor(e.color),
                  e.fontsize.toDouble(),
                  jsonDecode(e.content.replaceAll('\n', '\\n')),
                  extra: VideoDanmaku(
                    id: e.id.toInt(),
                    mid: e.midHash,
                    like: e.likeCount.toInt(),
                  ),
                ),
              );
            } catch (_) {}
          }
        } else {
          final color = blockColorful
              ? Colors.white
              : DmUtils.decimalToColor(e.color);
          final dmType = DmUtils.getPosition(e.mode);

          if (renderToCanvas) {
            _controller!.addDanmaku(
              DanmakuContentItem(
                e.content,
                color: color,
                type: dmType,
                isColorful:
                    playerController.showVipDanmaku &&
                    e.colorful == DmColorfulType.VipGradualColor,
                count: e.count > 1 ? e.count : null,
                selfSend: e.isSelf,
                extra: VideoDanmaku(
                  id: e.id.toInt(),
                  mid: e.midHash,
                  like: e.likeCount.toInt(),
                ),
              ),
            );
          }

          if (pipBatch != null && e.content.isNotEmpty) {
            final int nativeMode;
            if (dmType == DanmakuItemType.top) {
              if (hideTop) continue;
              nativeMode = static2Scroll ? 0 : 1;
            } else if (dmType == DanmakuItemType.bottom) {
              if (hideBottom) continue;
              nativeMode = static2Scroll ? 0 : 2;
            } else {
              if (hideScroll) continue;
              nativeMode = 0;
            }
            final String text = e.count > 1
                ? '${e.content} (${e.count})'
                : e.content;
            pipBatch.add({
              'text': text,
              'color': color.toARGB32(),
              'mode': nativeMode,
              'selfSend': e.isSelf,
            });
          }
        }
      }

      if (pipBatch != null && pipBatch.isNotEmpty) {
        IOSPipHelper.addDanmakuBatch(pipBatch);
      }
    }
  }

  @override
  void dispose() {
    playerController
      ..removePositionListener(videoPositionListen)
      ..removeStatusLister(playerListener);
    _plDanmakuController.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final option = DanmakuOptions.get(
      notFullscreen: widget.notFullscreen,
      speed: playerController.playbackSpeed,
    );
    return DanmakuScreen<DanmakuExtra>(
      createdController: (e) {
        playerController.danmakuController = _controller = e;
      },
      option: option,
    );
  }
}
