import 'dart:io';

import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// StarVision 主屏高定主题背景模式
enum StarBackdropMode implements EnumWithLabel {
  observatory('星环观测厅（内置高定）'),
  custom('相册自定义原画'),
  off('关闭（纯净纯色底）');

  @override
  final String label;

  const StarBackdropMode(this.label);
}

/// 直播间自动点赞点亮模式
enum LiveAutoLikeMode implements EnumWithLabel {
  off('关闭'),
  unlitMedal('仅点亮未点亮粉丝牌（默认）'),
  allLive('进入任意开播直播间自动点赞');

  @override
  final String label;

  const LiveAutoLikeMode(this.label);
}

/// StarVision 个性装扮主题背景引擎（支持内置高定原画、相册自由导入、实时调节柔光护眼强度）
abstract final class StarThemeUtils {
  static const String observatoryAsset =
      'assets/images/themes/star_observatory.jpg';

  static final Rx<StarBackdropMode> backdropMode =
      Pref.starBackdropMode.obs;

  static final RxDouble veilStrength = Pref.starBackdropVeil.obs;

  static final RxInt customImageRev = 0.obs;

  static String get customWallpaperPath =>
      p.join(appSupportDirPath, 'star_theme_custom.jpg');

  static bool get hasCustomFile {
    try {
      return File(customWallpaperPath).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// 当前主屏是否处于主题原画背景模式（读取响应式 Rx，便于 Obx 实时刷新）
  static bool get hasBackdrop {
    final mode = backdropMode.value;
    if (mode == StarBackdropMode.observatory) return true;
    if (mode == StarBackdropMode.custom) return hasCustomFile;
    return false;
  }

  static Future<void> setBackdropMode(StarBackdropMode mode) async {
    if (mode == StarBackdropMode.custom && !hasCustomFile) {
      final ok = await pickCustomWallpaper();
      if (!ok) return;
      return;
    }
    backdropMode.value = mode;
    await GStorage.setting.put(SettingBoxKey.starBackdropMode, mode.index);
  }

  static Future<void> setVeilStrength(double value) async {
    final clamped = value.clamp(0.0, 0.65);
    veilStrength.value = clamped;
    await GStorage.setting.put(SettingBoxKey.starBackdropVeil, clamped);
  }

  /// 从手机相册导入任意高清原画并即时生效，无需重启 App
  static Future<bool> pickCustomWallpaper() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return false;
      final destFile = File(customWallpaperPath);
      await destFile.parent.create(recursive: true);
      final bytes = await picked.readAsBytes();
      await destFile.writeAsBytes(bytes, flush: true);
      await FileImage(destFile).evict();
      customImageRev.value++;
      backdropMode.value = StarBackdropMode.custom;
      await GStorage.setting.put(
        SettingBoxKey.starBackdropMode,
        StarBackdropMode.custom.index,
      );
      SmartDialog.showToast('自定义主题背景已生效');
      return true;
    } catch (e) {
      SmartDialog.showToast('导入背景图失败：$e');
      return false;
    }
  }

  /// 搭配主题原画时的纯净半透明磨砂卡片底色（零脏灰泥感）
  static Color cardColor(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return isDark
        ? const Color(0xFF16161C).withValues(alpha: 0.74)
        : const Color(0xFFFAF7F4).withValues(alpha: 0.84);
  }

  /// 搭配主题原画时的精致细描边圆角卡片形状
  static ShapeBorder cardShape(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return RoundedRectangleBorder(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      side: BorderSide(
        color: isDark
            ? const Color(0xFFF1DDDF).withValues(alpha: 0.16)
            : const Color(0xFF1A1A1D).withValues(alpha: 0.08),
        width: 0.7,
      ),
    );
  }
}

/// 主屏全画幅底层主题画布（无黑边、无脏渐变，纯净呈现星环观测厅或相册原画）
class StarVisionBackdrop extends StatelessWidget {
  const StarVisionBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return Obx(() {
      final mode = StarThemeUtils.backdropMode.value;
      final veil = StarThemeUtils.veilStrength.value;
      final rev = StarThemeUtils.customImageRev.value;

      Widget? image;
      if (mode == StarBackdropMode.observatory) {
        image = Image.asset(
          StarThemeUtils.observatoryAsset,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          filterQuality: FilterQuality.high,
        );
      } else if (mode == StarBackdropMode.custom &&
          StarThemeUtils.hasCustomFile) {
        image = Image.file(
          File(StarThemeUtils.customWallpaperPath),
          key: ValueKey('star_custom_bg_$rev'),
          fit: BoxFit.cover,
          alignment: Alignment.center,
          filterQuality: FilterQuality.high,
        );
      }

      if (image == null) {
        return ColoredBox(color: scheme.surface);
      }

      final overlayColor = isDark
          ? const Color(0xFF0E0E14).withValues(alpha: veil)
          : const Color(0xFFF7F3EE).withValues(alpha: (veil * 1.15).clamp(0.0, 0.72));

      return Stack(
        fit: StackFit.expand,
        children: [
          image,
          if (veil > 0.005) ColoredBox(color: overlayColor),
        ],
      );
    });
  }
}
