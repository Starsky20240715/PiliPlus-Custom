import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/custom_height_widget.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/ios/liquid_glass.dart';
import 'package:PiliPlus/utils/star_theme_utils.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends CommonPageState<HomePage>
    with AutomaticKeepAliveClientMixin {
  late ColorScheme _colorScheme;
  final _homeController = Get.putOrFind(HomeController.new);
  final _mainController = Get.find<MainController>();

  @override
  bool get needsCorrection => _homeController.hideTopBar;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _colorScheme = ColorScheme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    Widget tabBar;
    if (_homeController.tabs.length > 1) {
      tabBar = Padding(
        padding: const EdgeInsets.only(top: 4),
        child: SizedBox(
          height: 42,
          width: double.infinity,
          child: TabBar(
            controller: _homeController.tabController,
            tabs: _homeController.tabs.map((e) => Tab(text: e.label)).toList(),
            isScrollable: true,
            dividerColor: Colors.transparent,
            dividerHeight: 0,
            splashBorderRadius: Style.mdRadius,
            tabAlignment: TabAlignment.center,
            onTap: (_) {
              feedBack();
              if (!_homeController.tabController.indexIsChanging) {
                _homeController.animateToTop();
              }
            },
          ),
        ),
      );
      if (_homeController.hideTopBar &&
          _mainController.barHideType == .instant) {
        tabBar = Obx(() {
          final hasBg = StarThemeUtils.hasBackdrop;
          return Material(
            color: hasBg
                ? _colorScheme.surface.withValues(alpha: 0.65)
                : _colorScheme.surface,
            child: tabBar,
          );
        });
      }
    } else {
      tabBar = const SizedBox(height: 6);
    }
    return Column(
      children: [
        if (!_mainController.useSideBar && MediaQuery.isPortraitOf(context))
          customAppBar(),
        tabBar,
        Expanded(
          child: onBuild(
            tabBarView(
              controller: _homeController.tabController,
              children: _homeController.tabs.map((e) => e.page).toList(),
            ),
          ),
        ),
      ],
    );
  }

  Widget customAppBar() {
    const padding = EdgeInsets.fromLTRB(14, 6, 14, 0);
    final child = Row(
      children: [
        searchBar(),
        const SizedBox(width: 4),
        msgBadge(_mainController),
        const SizedBox(width: 8),
        userAvatar(colorScheme: _colorScheme, mainController: _mainController),
      ],
    );
    if (_homeController.hideTopBar) {
      if (_mainController.barOffset case final barOffset?) {
        return Obx(
          () {
            final offset = barOffset.value;
            return CustomHeightWidget(
              offset: Offset(0, -offset),
              height: Style.topBarHeight - offset,
              child: Padding(
                padding: padding,
                child: child,
              ),
            );
          },
        );
      }
      if (_homeController.showTopBar case final showTopBar?) {
        return Obx(() {
          final showSearchBar = showTopBar.value;
          return AnimatedOpacity(
            opacity: showSearchBar ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: AnimatedContainer(
              curve: Curves.easeInOutCubicEmphasized,
              duration: const Duration(milliseconds: 500),
              height: showSearchBar ? Style.topBarHeight : 0,
              padding: padding,
              child: child,
            ),
          );
        });
      }
    }
    return Container(
      height: Style.topBarHeight,
      padding: padding,
      child: child,
    );
  }

  Widget searchBar() {
    const borderRadius = BorderRadius.all(Radius.circular(25));
    final useGlass = IOSLiquidGlassSurface.enabled;
    final useStar = StarThemeUtils.hasColorPreset;
    final content = Material(
      borderRadius: borderRadius,
      color: useGlass
          ? (useStar
              ? _colorScheme.surfaceContainerHigh.withValues(alpha: 0.55)
              : Colors.transparent)
          : (useStar
              ? _colorScheme.surfaceContainerHigh
              : _colorScheme.onSecondaryContainer.withValues(alpha: 0.05)),
      shape: useStar
          ? RoundedRectangleBorder(
              borderRadius: borderRadius,
              side: BorderSide(color: _colorScheme.outlineVariant, width: 0.8),
            )
          : null,
      child: InkWell(
        borderRadius: borderRadius,
        splashColor: _colorScheme.primaryContainer.withValues(
          alpha: 0.3,
        ),
        onTap: () => Get.toNamed(
          '/search',
          parameters: _homeController.enableSearchWord
              ? {'hintText': _homeController.defaultSearch.value}
              : null,
        ),
        child: Row(
          children: [
            const SizedBox(width: 14),
            Icon(
              Icons.search_outlined,
              color: useStar
                  ? _colorScheme.primary
                  : _colorScheme.onSecondaryContainer,
              semanticLabel: '搜索',
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Obx(
                () => Text(
                  _homeController.defaultSearch.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _colorScheme.outline),
                ),
              ),
            ),
            const SizedBox(width: 5),
          ],
        ),
      ),
    );
    return Expanded(
      child: SizedBox(
        height: 42,
        child: useGlass
            ? IOSLiquidGlassSurface(
                isCapsule: true,
                interactive: true,
                child: content,
              )
            : content,
      ),
    );
  }
}

Widget userAvatar({
  required ColorScheme colorScheme,
  required MainController mainController,
}) {
  final useGlass = IOSLiquidGlassSurface.enabled;
  return Semantics(
    label: "我的",
    child: Obx(
      () {
        if (mainController.accountService.isLogin.value) {
          final avatar = Container(
            padding: StarThemeUtils.hasColorPreset
                ? const EdgeInsets.all(1.5)
                : EdgeInsets.zero,
            decoration: StarThemeUtils.hasColorPreset
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colorScheme.primary,
                      width: 1.6,
                    ),
                  )
                : null,
            child: Stack(
              clipBehavior: .none,
              children: [
                NetworkImgLayer(
                  type: .avatar,
                  width: 34,
                  height: 34,
                  src: mainController.accountService.face.value,
                ),
                Positioned.fill(
                  child: Material(
                    type: .transparency,
                    child: InkWell(
                      onTap: mainController.toMinePage,
                      splashColor: colorScheme.primaryContainer.withValues(
                        alpha: 0.3,
                      ),
                      customBorder: const CircleBorder(),
                    ),
                  ),
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Obx(
                    () => MineController.anonymity.value
                        ? IgnorePointer(
                            child: Container(
                              padding: const .all(2),
                              decoration: BoxDecoration(
                                shape: .circle,
                                color: colorScheme.secondaryContainer,
                              ),
                              child: Icon(
                                size: 14,
                                MdiIcons.incognito,
                                color: colorScheme.onSecondaryContainer,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          );
          if (useGlass) {
            return SizedBox(
              width: 40,
              height: 40,
              child: IOSLiquidGlassSurface(
                isCapsule: true,
                interactive: true,
                child: Center(child: avatar),
              ),
            );
          }
          return avatar;
        }
        final loginBtn = SizedBox(
          width: 38,
          height: 38,
          child: IconButton(
            tooltip: '点击登录',
            style: IconButton.styleFrom(
              padding: .zero,
              backgroundColor: useGlass
                  ? Colors.transparent
                  : colorScheme.onInverseSurface,
            ),
            onPressed: mainController.toMinePage,
            icon: Icon(
              Icons.person_rounded,
              size: 22,
              color: colorScheme.primary,
            ),
          ),
        );
        return useGlass
            ? IOSLiquidGlassSurface(
                isCapsule: true,
                interactive: true,
                child: loginBtn,
              )
            : loginBtn;
      },
    ),
  );
}

Widget msgBadge(MainController mainController) {
  final useGlass = IOSLiquidGlassSurface.enabled;
  return Obx(
    () {
      if (mainController.accountService.isLogin.value) {
        final count = mainController.msgUnReadCount.value;
        final isNumBadge = mainController.msgBadgeMode == .number;
        final useStar = StarThemeUtils.hasColorPreset;
        return Builder(
          builder: (context) {
            final scheme = ColorScheme.of(context);
            final btn = IconButton(
              tooltip: '消息',
              style: useStar
                  ? IconButton.styleFrom(
                      backgroundColor: useGlass
                          ? scheme.secondaryContainer.withValues(alpha: 0.72)
                          : scheme.secondaryContainer,
                      foregroundColor: scheme.onSecondaryContainer,
                    )
                  : null,
              onPressed: () {
                mainController
                  ..clearUnreadMsg()
                  ..lastCheckUnreadAt = DateTime.now().millisecondsSinceEpoch;
                Get.toNamed('/whisper');
              },
              icon: Badge(
                isLabelVisible:
                    mainController.msgBadgeMode != .hidden && count != null,
                backgroundColor: useStar ? scheme.primary : null,
                textColor: useStar ? scheme.onPrimary : null,
                alignment: isNumBadge
                    ? const Alignment(0.0, -0.85)
                    : const Alignment(1.0, -0.85),
                label: isNumBadge && count != null ? Text(count) : null,
                child: Icon(
                  Icons.notifications_none,
                  color: useStar ? scheme.onSecondaryContainer : null,
                ),
              ),
            );
            if (useGlass) {
              return SizedBox(
                width: 40,
                height: 40,
                child: IOSLiquidGlassSurface(
                  isCapsule: true,
                  interactive: true,
                  child: btn,
                ),
              );
            }
            return btn;
          },
        );
      }
      return const SizedBox.shrink();
    },
  );
}
