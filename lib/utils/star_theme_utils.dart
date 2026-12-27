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

/// StarVision 四套手工高定纯色撞色主题（绕开 Material 3 单色混灰算法，双色精准分层）
enum StarColorPreset implements EnumWithLabel {
  charcoalPink('炭黑 × 甜酷粉'),
  oceanMilk('深海蓝 × 柔奶白'),
  pomegranatePeach('石榴红 × 雾粉桃'),
  beigeBurgundy('米白 × 勃艮第红'),
  custom('关闭（使用原版单色主题）');

  @override
  final String label;

  const StarColorPreset(this.label);
}

/// StarVision 主屏背景模式（默认关闭以纯粹撞色呈现，保留原画/相册导入为可选）
enum StarBackdropMode implements EnumWithLabel {
  observatory('星环观测厅（内置原画）'),
  custom('相册自定义原画'),
  off('关闭（纯粹高定撞色底）');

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

/// StarVision 主题与装扮引擎：
/// - 4 套手工调校高定纯色撞色 ColorScheme（支持日/夜间自适应与即时热切换）
/// - 可选主屏原画背景与相册导入
abstract final class StarThemeUtils {
  static const String observatoryAsset =
      'assets/images/themes/star_observatory.jpg';

  static final Rx<StarColorPreset> colorPreset = Pref.starColorPreset.obs;

  static final Rx<StarBackdropMode> backdropMode = Pref.starBackdropMode.obs;

  static final RxDouble veilStrength = Pref.starBackdropVeil.obs;

  static final RxInt customImageRev = 0.obs;

  static bool get hasColorPreset =>
      colorPreset.value != StarColorPreset.custom;

  static String get customWallpaperPath =>
      p.join(appSupportDirPath, 'star_theme_custom.jpg');

  static bool get hasCustomFile {
    try {
      return File(customWallpaperPath).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// 当前主屏是否处于图片背景模式
  static bool get hasBackdrop {
    final mode = backdropMode.value;
    if (mode == StarBackdropMode.observatory) return true;
    if (mode == StarBackdropMode.custom) return hasCustomFile;
    return false;
  }

  static Future<void> setColorPreset(StarColorPreset preset) async {
    colorPreset.value = preset;
    await GStorage.setting.put(SettingBoxKey.starColorPreset, preset.index);
    if (preset != StarColorPreset.custom &&
        backdropMode.value != StarBackdropMode.off) {
      backdropMode.value = StarBackdropMode.off;
      await GStorage.setting.put(
        SettingBoxKey.starBackdropMode,
        StarBackdropMode.off.index,
      );
    }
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

  /// 从手机相册导入任意高清原画并即时生效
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

  /// 构造 4 套手工纯色撞色 ColorScheme（每一级底色/卡片/描边/胶囊/强调色均精确手工指定）
  static ColorScheme? buildColorScheme(
    StarColorPreset preset,
    Brightness brightness,
  ) {
    final isDark = brightness == Brightness.dark;
    switch (preset) {
      case StarColorPreset.charcoalPink:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF0E0E12),
                card: const Color(0xFF1A1A21),
                searchBg: const Color(0xFF23232D),
                border: const Color(0xFF2F2F3B),
                ink: const Color(0xFFF5EFEA),
                subInk: const Color(0xFF9E99A3),
                accent: const Color(0xFFE6397C),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFF3A192A),
                pillInk: const Color(0xFFFF9EC5),
                tertiary: const Color(0xFFF1DDDF),
                onTertiary: const Color(0xFF26141B),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFEDE8E3),
                card: const Color(0xFFFFFFFF),
                searchBg: const Color(0xFFE3DCD6),
                border: const Color(0xFFDDD5CE),
                ink: const Color(0xFF1A1A1D),
                subInk: const Color(0xFF6B666F),
                accent: const Color(0xFFE6397C),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFFF9DCE7),
                pillInk: const Color(0xFFB81D5A),
                tertiary: const Color(0xFF1A1A1D),
                onTertiary: const Color(0xFFF5EFEA),
              );

      case StarColorPreset.oceanMilk:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF091126),
                card: const Color(0xFF132145),
                searchBg: const Color(0xFF1A2C59),
                border: const Color(0xFF263D73),
                ink: const Color(0xFFF5EFEA),
                subInk: const Color(0xFF9AAAD1),
                accent: const Color(0xFF6B93FF),
                onAccent: const Color(0xFF091126),
                pillBg: const Color(0xFF1D3570),
                pillInk: const Color(0xFFE7CD79),
                tertiary: const Color(0xFFE7CD79),
                onTertiary: const Color(0xFF091126),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFECE3D7),
                card: const Color(0xFFFFFFFF),
                searchBg: const Color(0xFFE2D7C9),
                border: const Color(0xFFD8CEC0),
                ink: const Color(0xFF121C38),
                subInk: const Color(0xFF566384),
                accent: const Color(0xFF122E8A),
                onAccent: const Color(0xFFF5EFEA),
                pillBg: const Color(0xFFD8E2FA),
                pillInk: const Color(0xFF122E8A),
                tertiary: const Color(0xFFB38E35),
                onTertiary: const Color(0xFFFFFFFF),
              );

      case StarColorPreset.pomegranatePeach:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF160E11),
                card: const Color(0xFF24171C),
                searchBg: const Color(0xFF2D1C23),
                border: const Color(0xFF3F2731),
                ink: const Color(0xFFF7ECEE),
                subInk: const Color(0xFFBA9DA5),
                accent: const Color(0xFFF24C66),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFF461C2B),
                pillInk: const Color(0xFFF1DDDF),
                tertiary: const Color(0xFFF1DDDF),
                onTertiary: const Color(0xFF241419),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFF1DADF),
                card: const Color(0xFFFFFDFD),
                searchBg: const Color(0xFFE8CDD4),
                border: const Color(0xFFE2C5CC),
                ink: const Color(0xFF211519),
                subInk: const Color(0xFF765D66),
                accent: const Color(0xFFE72D48),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFFFBD2DA),
                pillInk: const Color(0xFFB91834),
                tertiary: const Color(0xFF211519),
                onTertiary: const Color(0xFFF1DADF),
              );

      case StarColorPreset.beigeBurgundy:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF140E10),
                card: const Color(0xFF22171B),
                searchBg: const Color(0xFF2B1D22),
                border: const Color(0xFF3D272E),
                ink: const Color(0xFFEFE7DF),
                subInk: const Color(0xFFB09D9F),
                accent: const Color(0xFFD84967),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFF4A1625),
                pillInk: const Color(0xFFDCD2C6),
                tertiary: const Color(0xFFDCD2C6),
                onTertiary: const Color(0xFF1F1417),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFE7DDD0),
                card: const Color(0xFFFCF9F5),
                searchBg: const Color(0xFFDDD1C3),
                border: const Color(0xFFD4C7B8),
                ink: const Color(0xFF1D1716),
                subInk: const Color(0xFF6B5D58),
                accent: const Color(0xFF800020),
                onAccent: const Color(0xFFFCF9F5),
                pillBg: const Color(0xFFEED6DC),
                pillInk: const Color(0xFF800020),
                tertiary: const Color(0xFF1D1716),
                onTertiary: const Color(0xFFE7DDD0),
              );

      case StarColorPreset.custom:
        return null;
    }
  }

  static ColorScheme _makeScheme({
    required Brightness brightness,
    required Color canvas,
    required Color card,
    required Color searchBg,
    required Color border,
    required Color ink,
    required Color subInk,
    required Color accent,
    required Color onAccent,
    required Color pillBg,
    required Color pillInk,
    required Color tertiary,
    required Color onTertiary,
  }) {
    final isDark = brightness == Brightness.dark;
    return ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: pillBg,
      onPrimaryContainer: pillInk,
      secondary: accent,
      onSecondary: onAccent,
      secondaryContainer: pillBg,
      onSecondaryContainer: pillInk,
      tertiary: tertiary,
      onTertiary: onTertiary,
      tertiaryContainer: searchBg,
      onTertiaryContainer: ink,
      error: isDark ? const Color(0xFFFF6B7A) : const Color(0xFFBA1A2A),
      onError: const Color(0xFFFFFFFF),
      errorContainer: isDark ? const Color(0xFF4F131B) : const Color(0xFFFFDAD9),
      onErrorContainer: isDark ? const Color(0xFFFFDAD9) : const Color(0xFF410008),
      surface: canvas,
      onSurface: ink,
      onSurfaceVariant: subInk,
      surfaceDim: canvas,
      surfaceBright: card,
      surfaceContainerLowest: card,
      surfaceContainerLow: card,
      surfaceContainer: card,
      surfaceContainerHigh: searchBg,
      surfaceContainerHighest: searchBg,
      outline: subInk,
      outlineVariant: border,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: ink,
      onInverseSurface: canvas,
      inversePrimary: pillInk,
      surfaceTint: Colors.transparent,
    );
  }

  /// 搭配图片背景时的半透明磨砂卡片底色
  static Color cardColor(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return isDark
        ? const Color(0xFF16161C).withValues(alpha: 0.74)
        : const Color(0xFFFAF7F4).withValues(alpha: 0.84);
  }

  /// 搭配图片背景时的细描边圆角卡片形状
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

/// 主屏底层画布：默认纯粹纯色高定底色，如用户在设置里开启原画/相册图则平滑切换为全幅背景图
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
          : const Color(0xFFF7F3EE).withValues(
              alpha: (veil * 1.15).clamp(0.0, 0.72),
            );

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
