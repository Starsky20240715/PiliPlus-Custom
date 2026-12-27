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
                canvas: const Color(0xFF121215),
                card: const Color(0xFF1B1B20),
                searchBg: const Color(0xFF212128),
                border: const Color(0xFF2B2B34),
                ink: const Color(0xFFF5EFEA),
                subInk: const Color(0xFF9E99A3),
                accent: const Color(0xFFE6397C),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFF2E1924),
                pillInk: const Color(0xFFF6A6C4),
                tertiary: const Color(0xFFF1DDDF),
                onTertiary: const Color(0xFF26141B),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFF6F3F0),
                card: const Color(0xFFFFFFFF),
                searchBg: const Color(0xFFECE6E1),
                border: const Color(0xFFE6E0DB),
                ink: const Color(0xFF1A1A1D),
                subInk: const Color(0xFF6F6A73),
                accent: const Color(0xFFE6397C),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFFF7E2EA),
                pillInk: const Color(0xFFB8225D),
                tertiary: const Color(0xFF1A1A1D),
                onTertiary: const Color(0xFFF5EFEA),
              );

      case StarColorPreset.oceanMilk:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF0C142B),
                card: const Color(0xFF132042),
                searchBg: const Color(0xFF182850),
                border: const Color(0xFF24386B),
                ink: const Color(0xFFF5EFEA),
                subInk: const Color(0xFF9AAAD1),
                accent: const Color(0xFF6B93FF),
                onAccent: const Color(0xFF0B1329),
                pillBg: const Color(0xFF1C3166),
                pillInk: const Color(0xFFE7CD79),
                tertiary: const Color(0xFFE7CD79),
                onTertiary: const Color(0xFF0C142B),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFF5EFEA),
                card: const Color(0xFFFFFDFB),
                searchBg: const Color(0xFFECE4DC),
                border: const Color(0xFFE4DCD3),
                ink: const Color(0xFF141D38),
                subInk: const Color(0xFF5C6887),
                accent: const Color(0xFF122E8A),
                onAccent: const Color(0xFFF5EFEA),
                pillBg: const Color(0xFFE1E8FA),
                pillInk: const Color(0xFF122E8A),
                tertiary: const Color(0xFFB38E35),
                onTertiary: const Color(0xFFFFFFFF),
              );

      case StarColorPreset.pomegranatePeach:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF191114),
                card: const Color(0xFF24181D),
                searchBg: const Color(0xFF2C1E24),
                border: const Color(0xFF3C2730),
                ink: const Color(0xFFF7ECEE),
                subInk: const Color(0xFFBA9DA5),
                accent: const Color(0xFFF24C66),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFF3D1D27),
                pillInk: const Color(0xFFF1DDDF),
                tertiary: const Color(0xFFF1DDDF),
                onTertiary: const Color(0xFF241419),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFF4E4E6),
                card: const Color(0xFFFFFDFD),
                searchBg: const Color(0xFFECDBDE),
                border: const Color(0xFFE8D2D6),
                ink: const Color(0xFF21161A),
                subInk: const Color(0xFF7A626A),
                accent: const Color(0xFFE72D48),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFFFAD6DC),
                pillInk: const Color(0xFFC61E39),
                tertiary: const Color(0xFF21161A),
                onTertiary: const Color(0xFFF4E4E6),
              );

      case StarColorPreset.beigeBurgundy:
        return isDark
            ? _makeScheme(
                brightness: Brightness.dark,
                canvas: const Color(0xFF171113),
                card: const Color(0xFF22181B),
                searchBg: const Color(0xFF2A1E22),
                border: const Color(0xFF3A272D),
                ink: const Color(0xFFEFE7DF),
                subInk: const Color(0xFFB09D9F),
                accent: const Color(0xFFD44865),
                onAccent: const Color(0xFFFFFFFF),
                pillBg: const Color(0xFF421622),
                pillInk: const Color(0xFFDCD2C6),
                tertiary: const Color(0xFFDCD2C6),
                onTertiary: const Color(0xFF1F1417),
              )
            : _makeScheme(
                brightness: Brightness.light,
                canvas: const Color(0xFFECE4DA),
                card: const Color(0xFFFBF8F4),
                searchBg: const Color(0xFFE3D9CD),
                border: const Color(0xFFDDD3C7),
                ink: const Color(0xFF1E1918),
                subInk: const Color(0xFF6F625D),
                accent: const Color(0xFF800020),
                onAccent: const Color(0xFFFBF8F4),
                pillBg: const Color(0xFFEEDCE0),
                pillInk: const Color(0xFF800020),
                tertiary: const Color(0xFF1E1918),
                onTertiary: const Color(0xFFECE4DA),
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
