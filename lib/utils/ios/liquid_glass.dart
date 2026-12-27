import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, OneSequenceGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 通用苹果原生单层液态玻璃底板（iOS 26/27 调用真实 UIGlassEffect，不拦截 Flutter 触摸）
class IOSLiquidGlassSurface extends StatefulWidget {
  const IOSLiquidGlassSurface({
    super.key,
    required this.child,
    this.isCapsule = true,
    this.cornerRadius = 22.0,
    this.interactive = true,
    this.clear = false,
  });

  final Widget child;
  final bool isCapsule;
  final double cornerRadius;
  final bool interactive;
  final bool clear;

  static bool get enabled => Platform.isIOS && Pref.enableLiquidGlass;

  @override
  State<IOSLiquidGlassSurface> createState() => _IOSLiquidGlassSurfaceState();
}

class _IOSLiquidGlassSurfaceState extends State<IOSLiquidGlassSurface> {
  MethodChannel? _channel;
  bool? _lastIsDark;

  Map<String, Object> _params(bool isDark) => {
    'isCapsule': widget.isCapsule,
    'cornerRadius': widget.cornerRadius,
    'interactive': widget.interactive,
    'clear': widget.clear,
    'isDark': isDark,
  };

  void _syncIfNeeded(bool isDark) {
    if (_channel != null && _lastIsDark != isDark) {
      _lastIsDark = isDark;
      _channel!.invokeMethod('update', _params(isDark));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!IOSLiquidGlassSurface.enabled) {
      return widget.child;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _syncIfNeeded(isDark);

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: UiKitView(
              viewType: 'com.example.piliplus/liquid_glass_surface',
              creationParams: _params(isDark),
              creationParamsCodec: const StandardMessageCodec(),
              onPlatformViewCreated: (id) {
                _lastIsDark = isDark;
                _channel = MethodChannel(
                  'com.example.piliplus/liquid_glass_surface_$id',
                );
              },
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// 真正的苹果原生独立 UITabBar 液态玻璃底栏（保留系统完整边框色散、光学折射与拖动放大透镜）
class IOSLiquidGlassTabBar extends StatefulWidget {
  const IOSLiquidGlassTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelect,
    this.badgeCount = 0,
    this.badgeIsDot = false,
  });

  final List<NavigationBarType> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final int badgeCount;
  final bool badgeIsDot;

  @override
  State<IOSLiquidGlassTabBar> createState() => _IOSLiquidGlassTabBarState();
}

class _IOSLiquidGlassTabBarState extends State<IOSLiquidGlassTabBar> {
  MethodChannel? _channel;
  bool? _lastIsDark;
  int? _lastAccent;

  Map<String, Object> _buildArgs(bool isDark, int accentArgb) => {
    'tabs': [
      for (final tab in widget.tabs)
        {
          'id': tab.name,
          'label': tab.label,
        },
    ],
    'selectedIndex': widget.selectedIndex,
    'isDark': isDark,
    'accentColor': accentArgb,
    'badgeCount': widget.badgeCount,
    'badgeIsDot': widget.badgeIsDot,
  };

  void _pushUpdate(bool isDark, int accentArgb) {
    _lastIsDark = isDark;
    _lastAccent = accentArgb;
    _channel?.invokeMethod('update', _buildArgs(isDark, accentArgb));
  }

  @override
  void didUpdateWidget(IOSLiquidGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_channel != null &&
        (oldWidget.selectedIndex != widget.selectedIndex ||
            oldWidget.badgeCount != widget.badgeCount ||
            oldWidget.badgeIsDot != widget.badgeIsDot ||
            oldWidget.tabs.length != widget.tabs.length)) {
      final theme = Theme.of(context);
      _pushUpdate(
        theme.brightness == Brightness.dark,
        theme.colorScheme.primary.toARGB32(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accentArgb = theme.colorScheme.primary.toARGB32();

    if (_channel != null &&
        (_lastIsDark != isDark || _lastAccent != accentArgb)) {
      _pushUpdate(isDark, accentArgb);
    }

    // 两侧收窄 22pt 使悬浮玻璃胶囊更精悍修长，同时保留 76pt 垂直空间让原生液态透镜与色散边框绝不裁切
    return ViewSafeArea.horizontal(
      bottom: true,
      minBottom: 4.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22.0),
        child: SizedBox(
          height: 76.0,
          width: double.infinity,
          child: UiKitView(
            viewType: 'com.example.piliplus/liquid_glass_tabbar',
            creationParams: _buildArgs(isDark, accentArgb),
            creationParamsCodec: const StandardMessageCodec(),
            gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
              Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
            },
            onPlatformViewCreated: (id) {
              _lastIsDark = isDark;
              _lastAccent = accentArgb;
              _channel = MethodChannel(
                'com.example.piliplus/liquid_glass_tabbar_$id',
              )..setMethodCallHandler((call) async {
                  if (call.method == 'onSelect' && call.arguments is int) {
                    widget.onSelect(call.arguments as int);
                  }
                });
            },
          ),
        ),
      ),
    );
  }
}
