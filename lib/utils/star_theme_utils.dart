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

/// 媒体三阶纯双色调滤镜作用角色（用于独立开关精准分流）
enum StarMediaRole {
  /// 视频/直播/番剧等封面缩略图
  cover,

  /// UP 主与个人头像
  avatar,

  /// 动态九宫格图文配图
  dynPic,

  /// 不应用滤镜（表情包、挂件、大图保存预览等）
  none,
}

/// 三阶高反差纯双色调参数定义
final class _DuotoneSpec {
  const _DuotoneSpec({
    required this.midR,
    required this.midG,
    required this.midB,
    required this.liftR,
    required this.liftG,
    required this.liftB,
    required this.gainR,
    required this.gainG,
    required this.gainB,
    required this.bias,
  });

  final double midR, midG, midB;
  final double liftR, liftG, liftB;
  final double gainR, gainG, gainB;
  final double bias;
}

/// 缓存好的三层原生 GPU ColorFilter 组合（120Hz 滑动零分配）
final class _MediaFilterBundle {
  const _MediaFilterBundle({
    required this.gray,
    required this.overlay,
    required this.tone,
  });

  final ColorFilter gray;
  final ColorFilter? overlay;
  final ColorFilter tone;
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

  /// 媒体滤镜独立开关与双参数（默认：封面开 / 头像开 / 动态配图关，对比度 1.35，主色浓度 45%）
  static bool filterCover = Pref.starFilterCover;
  static bool filterAvatar = Pref.starFilterAvatar;
  static bool filterDynPic = Pref.starFilterDynPic;
  static double filterContrast = Pref.starFilterContrast;
  static double filterChroma = Pref.starFilterChroma;

  /// 轻量修订号：任意滤镜开关/滑块/主题变更时自增，O(1) 触发屏幕内所有 NetworkImgLayer 即时热刷新
  static final ValueNotifier<int> mediaFilterRev = ValueNotifier<int>(0);
  static final Map<int, _MediaFilterBundle> _filterCache = {};

  static void notifyMediaFilterChanged() {
    mediaFilterRev.value++;
  }

  static Future<void> setFilterCover(bool enabled) async {
    filterCover = enabled;
    await GStorage.setting.put(SettingBoxKey.starFilterCover, enabled);
    notifyMediaFilterChanged();
  }

  static Future<void> setFilterAvatar(bool enabled) async {
    filterAvatar = enabled;
    await GStorage.setting.put(SettingBoxKey.starFilterAvatar, enabled);
    notifyMediaFilterChanged();
  }

  static Future<void> setFilterDynPic(bool enabled) async {
    filterDynPic = enabled;
    await GStorage.setting.put(SettingBoxKey.starFilterDynPic, enabled);
    notifyMediaFilterChanged();
  }

  static Future<void> setFilterContrast(double value) async {
    final clamped = value.clamp(1.05, 1.55);
    filterContrast = clamped;
    await GStorage.setting.put(SettingBoxKey.starFilterContrast, clamped);
    notifyMediaFilterChanged();
  }

  static Future<void> setFilterChroma(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    filterChroma = clamped;
    await GStorage.setting.put(SettingBoxKey.starFilterChroma, clamped);
    notifyMediaFilterChanged();
  }

  static bool shouldFilterRole(StarMediaRole role) {
    switch (role) {
      case StarMediaRole.cover:
        return filterCover;
      case StarMediaRole.avatar:
        return filterAvatar;
      case StarMediaRole.dynPic:
        return filterDynPic;
      case StarMediaRole.none:
        return false;
    }
  }

  static _DuotoneSpec _duotoneSpec(StarColorPreset preset, bool isDark) {
    switch (preset) {
      case StarColorPreset.oceanMilk:
        return isDark
            ? const _DuotoneSpec(
                midR: 0.14,
                midG: 0.35,
                midB: 0.88,
                liftR: 0.012,
                liftG: 0.038,
                liftB: 0.145,
                gainR: 0.89,
                gainG: 0.92,
                gainB: 0.98,
                bias: -0.02,
              )
            : const _DuotoneSpec(
                midR: 0.07,
                midG: 0.22,
                midB: 0.76,
                liftR: 0.015,
                liftG: 0.045,
                liftB: 0.165,
                gainR: 0.985,
                gainG: 0.955,
                gainB: 0.900,
                bias: -0.02,
              );
      case StarColorPreset.beigeBurgundy:
        return isDark
            ? const _DuotoneSpec(
                midR: 0.68,
                midG: 0.10,
                midB: 0.24,
                liftR: 0.085,
                liftG: 0.010,
                liftB: 0.028,
                gainR: 0.93,
                gainG: 0.87,
                gainB: 0.83,
                bias: -0.02,
              )
            : const _DuotoneSpec(
                midR: 0.58,
                midG: 0.04,
                midB: 0.16,
                liftR: 0.115,
                liftG: 0.010,
                liftB: 0.032,
                gainR: 0.985,
                gainG: 0.945,
                gainB: 0.885,
                bias: -0.02,
              );
      case StarColorPreset.pomegranatePeach:
        return isDark
            ? const _DuotoneSpec(
                midR: 0.88,
                midG: 0.18,
                midB: 0.35,
                liftR: 0.095,
                liftG: 0.012,
                liftB: 0.036,
                gainR: 0.95,
                gainG: 0.85,
                gainB: 0.89,
                bias: -0.02,
              )
            : const _DuotoneSpec(
                midR: 0.86,
                midG: 0.14,
                midB: 0.30,
                liftR: 0.140,
                liftG: 0.012,
                liftB: 0.042,
                gainR: 0.995,
                gainG: 0.935,
                gainB: 0.948,
                bias: -0.01,
              );
      case StarColorPreset.charcoalPink:
        return isDark
            ? const _DuotoneSpec(
                midR: 0.88,
                midG: 0.22,
                midB: 0.50,
                liftR: 0.032,
                liftG: 0.024,
                liftB: 0.045,
                gainR: 0.980,
                gainG: 0.855,
                gainB: 0.915,
                bias: -0.02,
              )
            : const _DuotoneSpec(
                midR: 0.84,
                midG: 0.18,
                midB: 0.45,
                liftR: 0.050,
                liftG: 0.020,
                liftB: 0.042,
                gainR: 0.990,
                gainG: 0.930,
                gainB: 0.955,
                bias: -0.01,
              );
      case StarColorPreset.custom:
        return const _DuotoneSpec(
          midR: 0.5,
          midG: 0.5,
          midB: 0.5,
          liftR: 0.02,
          liftG: 0.02,
          liftB: 0.02,
          gainR: 0.97,
          gainG: 0.97,
          gainB: 0.97,
          bias: -0.02,
        );
    }
  }

  static _MediaFilterBundle _getFilterBundle(bool isDark) {
    final preset = colorPreset.value;
    final contrast = filterContrast;
    final chroma = preset == StarColorPreset.custom ? 0.0 : filterChroma;
    final key = Object.hash(
      preset,
      isDark,
      (contrast * 100).round(),
      (chroma * 100).round(),
    );
    return _filterCache.putIfAbsent(key, () {
      final spec = _duotoneSpec(preset, isDark);
      double lerpC(double base, double target) => base + (target - base) * chroma;

      // Pass 1: 高反差银盐纯灰度矩阵
      final c = contrast;
      final grayOff = (0.5 * (1.0 - c) + spec.bias) * 255.0;
      final grayFilter = ColorFilter.matrix(<double>[
        c * 0.2126, c * 0.7152, c * 0.0722, 0, grayOff,
        c * 0.2126, c * 0.7152, c * 0.0722, 0, grayOff,
        c * 0.2126, c * 0.7152, c * 0.0722, 0, grayOff,
        0, 0, 0, 1, 0,
      ]);

      // Pass 2: 浓郁中调 Overlay 着色（chroma 极低时跳过以减少一次 GPU pass）
      ColorFilter? overlayFilter;
      if (chroma > 0.005) {
        final midR = (lerpC(0.5, spec.midR).clamp(0.0, 1.0) * 255).round();
        final midG = (lerpC(0.5, spec.midG).clamp(0.0, 1.0) * 255).round();
        final midB = (lerpC(0.5, spec.midB).clamp(0.0, 1.0) * 255).round();
        overlayFilter = ColorFilter.mode(
          Color.fromARGB(255, midR, midG, midB),
          BlendMode.overlay,
        );
      }

      // Pass 3: 暗极墨色与高光纸白定标矩阵
      final liftR = lerpC(0.02, spec.liftR);
      final liftG = lerpC(0.02, spec.liftG);
      final liftB = lerpC(0.02, spec.liftB);
      final gainR = lerpC(0.97, spec.gainR);
      final gainG = lerpC(0.97, spec.gainG);
      final gainB = lerpC(0.97, spec.gainB);
      final toneFilter = ColorFilter.matrix(<double>[
        gainR - liftR, 0, 0, 0, liftR * 255.0,
        0, gainG - liftG, 0, 0, liftG * 255.0,
        0, 0, gainB - liftB, 0, liftB * 255.0,
        0, 0, 0, 1, 0,
      ]);

      return _MediaFilterBundle(
        gray: grayFilter,
        overlay: overlayFilter,
        tone: toneFilter,
      );
    });
  }

  /// 为指定角色的网络图片套用三阶高反差纯双色调 GPU 滤镜（未开启对应开关时零额外开销直出原图）
  static Widget wrapMediaFilter(
    BuildContext context, {
    required StarMediaRole role,
    required Widget child,
  }) {
    if (role == StarMediaRole.none) return child;
    StarMediaFilterScope.watch(context);
    if (!shouldFilterRole(role)) return child;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bundle = _getFilterBundle(isDark);
    Widget result = ColorFiltered(colorFilter: bundle.gray, child: child);
    if (bundle.overlay != null) {
      result = ColorFiltered(colorFilter: bundle.overlay!, child: result);
    }
    return ColorFiltered(colorFilter: bundle.tone, child: result);
  }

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
    notifyMediaFilterChanged();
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

/// 轻量 InheritedNotifier 作用域：将媒体滤镜开关与滑块变更实时广播到全屏可见的 NetworkImgLayer
class StarMediaFilterScope extends InheritedNotifier<ValueNotifier<int>> {
  const StarMediaFilterScope({
    super.key,
    required super.notifier,
    required super.child,
  });

  static void watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<StarMediaFilterScope>();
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
