import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get recommendSettings => [
  NormalModel(
    title: '首页推荐来源',
    getSubtitle: () => Pref.rcmdSource.label,
    leading: const Icon(Icons.swap_horiz_outlined),
    onTap: _showRcmdSourceDialog,
  ),
  NormalModel(
    title: '单次刷新视频数量',
    getSubtitle: () {
      final count = Pref.rcmdRefreshCount;
      return count <= 0 ? '默认（按接口原始返回）' : '每次刷新 $count 个视频（不足自动补拉）';
    },
    leading: const Icon(Icons.view_module_outlined),
    onTap: _showRcmdRefreshCountDialog,
  ),
  NormalModel(
    title: '不感兴趣的 UP 主',
    getSubtitle: () {
      final count = GlobalData().notInterestedUps.length;
      return count == 0
          ? '暂无（不拉黑账号，仅屏蔽首页推荐、热门与相关视频）'
          : '已屏蔽 $count 位 UP 主（不拉黑账号，点击管理或恢复）';
    },
    leading: const Icon(Icons.thumb_down_off_alt_outlined),
    onTap: _showNotInterestedUpsDialog,
  ),
  SwitchModel(
    title: '保留首页推荐刷新',
    subtitle: '下拉刷新时保留上次内容',
    leading: const Icon(Icons.refresh),
    setKey: SettingBoxKey.enableSaveLastData,
    defaultVal: true,
    onChanged: (value) {
      try {
        Get.find<RcmdController>()
          ..enableSaveLastData = value
          ..lastRefreshAt = null;
      } catch (e) {
        if (kDebugMode) debugPrint('$e');
      }
    },
  ),
  SwitchModel(
    title: '显示上次看到位置提示',
    subtitle: '保留上次推荐时，在上次刷新位置显示提示',
    leading: const Icon(Icons.tips_and_updates_outlined),
    setKey: SettingBoxKey.savedRcmdTip,
    defaultVal: true,
    onChanged: (value) {
      try {
        Get.find<RcmdController>()
          ..savedRcmdTip = value
          ..lastRefreshAt = null;
      } catch (e) {
        if (kDebugMode) debugPrint('$e');
      }
    },
  ),
  getVideoFilterSelectModel(
    title: '点赞率',
    suffix: '%',
    key: SettingBoxKey.minLikeRatioForRecommend,
    values: [0, 1, 2, 3, 4],
    onChanged: (value) => RecommendFilter.minLikeRatioForRecommend = value,
    filterScope: 'Web推荐、热门、分区',
  ),
  getBanWordModel(
    title: '标题关键词过滤',
    key: SettingBoxKey.banWordForRecommend,
    onChanged: (value) {
      RecommendFilter.rcmdRegExp = value;
      RecommendFilter.enableFilter = value.pattern.isNotEmpty;
    },
    banScope: '推荐、热门、分区、相关视频',
  ),
  getBanWordModel(
    title: '分区关键词过滤',
    key: SettingBoxKey.banWordForZone,
    onChanged: (value) {
      VideoHttp.zoneRegExp = value;
      VideoHttp.enableFilter = value.pattern.isNotEmpty;
    },
    banScope: 'App推荐、热门、分区',
  ),
  getVideoFilterSelectModel(
    title: '视频时长',
    suffix: 's',
    key: SettingBoxKey.minDurationForRcmd,
    values: [0, 30, 60, 90, 120],
    onChanged: (value) => RecommendFilter.minDurationForRcmd = value,
    filterScope: '推荐、相关视频',
  ),
  getVideoFilterSelectModel(
    title: '播放量',
    key: SettingBoxKey.minPlayForRcmd,
    values: [0, 50, 100, 500, 1000],
    onChanged: (value) => RecommendFilter.minPlayForRcmd = value,
    filterScope: '推荐、热门、分区、相关视频',
  ),
  SwitchModel(
    title: '已关注UP豁免推荐过滤',
    subtitle: '推荐中已关注用户发布的内容不会被过滤',
    leading: const Icon(Icons.favorite_border_outlined),
    setKey: SettingBoxKey.exemptFilterForFollowed,
    defaultVal: true,
    onChanged: (value) => RecommendFilter.exemptFilterForFollowed = value,
  ),
  SwitchModel(
    title: '过滤器也应用于详情页相关视频',
    subtitle: '其它（如热门视频、搜索等）均不受过滤器影响，无法豁免相关视频中的已关注UP',
    leading: const Icon(Icons.explore_outlined),
    setKey: SettingBoxKey.applyFilterToRelatedVideos,
    defaultVal: true,
    onChanged: (value) => RecommendFilter.applyFilterToRelatedVideos = value,
  ),
];

Future<void> _showRcmdSourceDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<RcmdSource>(
    context: context,
    builder: (context) => SelectDialog<RcmdSource>(
      title: '首页推荐来源',
      value: Pref.rcmdSource,
      values: RcmdSource.values.map((e) => (e, e.label)).toList(),
      subtitleBuilder: (context, index, type) {
        if (type == .desktop) {
          return const Text(
            '沿用公开的网页推荐接口，按哔哩哔哩官方 Windows 客户端'
            '首页实际发送的参数组合请求，不涉及私有接口与设备指纹',
          );
        }
        return null;
      },
    ),
  );
  if (res != null) {
    _switchRcmdSource(res, setState);
  }
}

void _switchRcmdSource(RcmdSource value, VoidCallback setState) {
  // 同步旧键（旧版本只有 app / web 二选一），保证降级后语义一致
  GStorage.setting
      .put(SettingBoxKey.appRcmd, value == RcmdSource.app)
      .whenComplete(setState);
  GStorage.setting.put(SettingBoxKey.rcmdSource, value.index);
  try {
    Get.find<RcmdController>()
      ..rcmdSource = value
      ..lastRefreshAt = null
      // 用 onReload 而不是 onRefresh：切换来源后不应把旧来源的列表
      // 拼到新来源的数据前面（"保留上次内容"只在同一来源内生效）
      ..onReload();
  } catch (e) {
    if (kDebugMode) debugPrint('$e');
  }
  SmartDialog.showToast('已切换为${value.label}');
}

Future<void> _showRcmdRefreshCountDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final current = Pref.rcmdRefreshCount;
  final presetValues = <int>[0, 4, 6, 8, 10, 12];
  if (!presetValues.contains(current)) {
    presetValues.add(current);
    presetValues.sort();
  }
  var result = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '单次刷新视频数量',
      value: current,
      values: [
        for (final v in presetValues)
          (v, v == 0 ? '默认（按接口原始返回）' : '$v 个'),
        (-1, '自定义'),
      ],
    ),
  );
  if (result == null) return;
  if (result == -1 && context.mounted) {
    String valueStr = current > 0 ? current.toString() : '6';
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自定义单次刷新数量'),
        content: TextFormField(
          autofocus: true,
          initialValue: valueStr,
          onChanged: (v) => valueStr = v,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            hintText: '输入 0 表示不限制，建议 4~20',
            suffixText: '个',
          ),
        ),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              '取消',
              style: TextStyle(color: ColorScheme.of(context).outline),
            ),
          ),
          TextButton(
            onPressed: () {
              final parsed = int.tryParse(valueStr.trim());
              if (parsed == null || parsed > 50) {
                SmartDialog.showToast('请输入 0 ~ 50 之间的整数');
                return;
              }
              result = parsed;
              Get.back();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
  if (result != null && result != -1) {
    await GStorage.setting.put(SettingBoxKey.rcmdRefreshCount, result);
    setState();
    try {
      Get.find<RcmdController>().refreshCount = result!;
    } catch (e) {
      if (kDebugMode) debugPrint('$e');
    }
    SmartDialog.showToast(
      result == 0 ? '已恢复默认刷新数量' : '已设为每次刷新 $result 个视频',
    );
  }
}

Future<void> _showNotInterestedUpsDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final entries = GlobalData().notInterestedUps.entries.toList();
          final colorScheme = ColorScheme.of(context);
          return AlertDialog(
            title: Text('不感兴趣的 UP 主（${entries.length}）'),
            content: SizedBox(
              width: double.maxFinite,
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        '暂无已屏蔽的 UP 主\n在首页或热门点击视频右下角菜单 → 不感兴趣 → 不再推荐此UP即可添加',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.outline,
                        ),
                      ),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 360),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              entry.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              'UID: ${entry.key}',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.outline,
                              ),
                            ),
                            onTap: () {
                              Get.back();
                              Get.toNamed('/member?mid=${entry.key}');
                            },
                            trailing: TextButton(
                              onPressed: () {
                                Pref.removeNotInterestedUp(entry.key);
                                setDialogState(() {});
                                setState();
                                SmartDialog.showToast('已恢复推荐「${entry.value}」');
                              },
                              child: const Text('恢复'),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            actions: [
              if (entries.isNotEmpty)
                TextButton(
                  onPressed: () {
                    Pref.clearNotInterestedUps();
                    setDialogState(() {});
                    setState();
                    SmartDialog.showToast('已清空不感兴趣名单');
                  },
                  child: Text(
                    '全部清空',
                    style: TextStyle(color: colorScheme.error),
                  ),
                ),
              TextButton(
                onPressed: Get.back,
                child: const Text('关闭'),
              ),
            ],
          );
        },
      );
    },
  );
}
