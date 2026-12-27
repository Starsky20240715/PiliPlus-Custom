import Flutter
import UIKit

/// 苹果 iOS 26/27 原生液态玻璃插件：
/// 1. `com.example.piliplus/liquid_glass_surface`：单层原生 UIGlassEffect 玻璃底板（不嵌套、不裁剪外溢色散）
/// 2. `com.example.piliplus/liquid_glass_tabbar`：真正的苹果原生独立 UITabBar（完整保留系统色散、边框折射与拖动液态放大透镜）
final class LiquidGlassPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(
      LiquidGlassSurfaceFactory(messenger: registrar.messenger()),
      withId: "com.example.piliplus/liquid_glass_surface"
    )
    registrar.register(
      LiquidGlassTabBarFactory(messenger: registrar.messenger()),
      withId: "com.example.piliplus/liquid_glass_tabbar"
    )
  }
}

// MARK: - 1. 单层原生 Liquid Glass 玻璃底板（用于首页静态搜索胶囊等）

private final class LiquidGlassSurfaceFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    LiquidGlassSurfacePlatformView(
      frame: frame,
      viewId: viewId,
      args: args as? [String: Any] ?? [:],
      messenger: messenger
    )
  }
}

private final class LiquidGlassSurfacePlatformView: NSObject, FlutterPlatformView {
  private let container: UIView
  private let effectView: UIVisualEffectView
  private let channel: FlutterMethodChannel
  private var isCapsule: Bool
  private var cornerRadius: CGFloat
  private var isClear: Bool
  private var isInteractive: Bool

  init(
    frame: CGRect,
    viewId: Int64,
    args: [String: Any],
    messenger: FlutterBinaryMessenger
  ) {
    self.isCapsule = args["isCapsule"] as? Bool ?? true
    self.cornerRadius = CGFloat((args["cornerRadius"] as? NSNumber)?.doubleValue ?? 22.0)
    self.isClear = args["clear"] as? Bool ?? false
    self.isInteractive = args["interactive"] as? Bool ?? true
    let isDark = args["isDark"] as? Bool ?? false

    let container = PassthroughContainerView(frame: frame)
    container.backgroundColor = .clear
    container.isOpaque = false
    container.clipsToBounds = false
    container.isUserInteractionEnabled = false

    let effectView = UIVisualEffectView(effect: nil)
    effectView.translatesAutoresizingMaskIntoConstraints = false
    effectView.isOpaque = false
    effectView.backgroundColor = .clear
    effectView.isUserInteractionEnabled = false
    container.addSubview(effectView)
    NSLayoutConstraint.activate([
      effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      effectView.topAnchor.constraint(equalTo: container.topAnchor),
      effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])

    self.container = container
    self.effectView = effectView
    self.channel = FlutterMethodChannel(
      name: "com.example.piliplus/liquid_glass_surface_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    applyEffect(isDark: isDark)

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "update", let params = call.arguments as? [String: Any] {
        if let v = params["isCapsule"] as? Bool { self.isCapsule = v }
        if let v = (params["cornerRadius"] as? NSNumber)?.doubleValue {
          self.cornerRadius = CGFloat(v)
        }
        if let v = params["clear"] as? Bool { self.isClear = v }
        if let v = params["interactive"] as? Bool { self.isInteractive = v }
        let dark = params["isDark"] as? Bool ?? (self.container.overrideUserInterfaceStyle == .dark)
        self.applyEffect(isDark: dark)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func applyEffect(isDark: Bool) {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    container.overrideUserInterfaceStyle = style
    effectView.overrideUserInterfaceStyle = style

    if #available(iOS 26.0, *) {
      let glass = UIGlassEffect(style: isClear ? .clear : .regular)
      glass.isInteractive = isInteractive
      effectView.effect = glass
      if isCapsule {
        effectView.cornerConfiguration = .capsule()
      } else {
        effectView.cornerConfiguration = .capsule(maximumRadius: cornerRadius)
      }
    } else {
      effectView.effect = UIBlurEffect(
        style: isDark ? .systemThinMaterialDark : .systemThinMaterialLight
      )
      effectView.clipsToBounds = true
      effectView.layer.cornerCurve = .continuous
      effectView.layer.cornerRadius = isCapsule ? min(container.bounds.height / 2, cornerRadius) : cornerRadius
    }
  }

  func view() -> UIView {
    container
  }
}

private final class PassthroughContainerView: UIView {
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    nil
  }
}

// MARK: - 2. 真正的苹果原生独立 UITabBar（完整保留 iOS 26/27 原生 Liquid Glass 与拖动折射透镜）

private final class LiquidGlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    LiquidGlassTabBarPlatformView(
      frame: frame,
      viewId: viewId,
      args: args as? [String: Any] ?? [:],
      messenger: messenger
    )
  }
}

private final class LiquidGlassTabBarPlatformView: NSObject, FlutterPlatformView {
  private let tabBarView: NativeLiquidGlassTabBarView
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: [String: Any],
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "com.example.piliplus/liquid_glass_tabbar_\(viewId)",
      binaryMessenger: messenger
    )
    self.channel = channel
    self.tabBarView = NativeLiquidGlassTabBarView(frame: frame, initialArgs: args) { index in
      channel.invokeMethod("onSelect", arguments: index)
    }
    super.init()

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "update", let params = call.arguments as? [String: Any] {
        self.tabBarView.applyUpdate(params)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    tabBarView
  }
}

private struct TabDescriptor: Equatable {
  let id: String
  let label: String
}

/// 承载苹果真正原生 UITabBar 的透明容器：
/// - 绝不嵌套自定义 UIGlassEffect，完整交给系统渲染 iOS 26/27 原生液态玻璃与拖动光学放大透镜
/// - 保留顶部与四周非裁剪留白，避免外溢折射边框与阴影被裁断
/// - 容器内非 UITabBar 区域穿透点击，不影响底层视频流滑动与点击
private final class NativeLiquidGlassTabBarView: UIView, UITabBarDelegate {
  private let onSelect: (Int) -> Void
  private let tabBar = UITabBar()

  private var tabs: [TabDescriptor] = []
  private var selectedIndex: Int = 0
  private var isDark: Bool = false
  private var accentColor: UIColor = UIColor(red: 0.90, green: 0.22, blue: 0.49, alpha: 1.0)
  private var badgeCount: Int = 0
  private var badgeIsDot: Bool = false

  init(frame: CGRect, initialArgs: [String: Any], onSelect: @escaping (Int) -> Void) {
    self.onSelect = onSelect
    super.init(frame: frame)

    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false

    tabBar.delegate = self
    tabBar.backgroundColor = .clear
    tabBar.isOpaque = false
    tabBar.clipsToBounds = false
    tabBar.isTranslucent = true
    tabBar.itemPositioning = .centered

    if #unavailable(iOS 26.0) {
      let appearance = UITabBarAppearance()
      appearance.configureWithDefaultBackground()
      tabBar.standardAppearance = appearance
      if #available(iOS 15.0, *) {
        tabBar.scrollEdgeAppearance = appearance
      }
    }

    addSubview(tabBar)
    applyUpdate(initialArgs)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let converted = convert(point, to: tabBar)
    if tabBar.bounds.insetBy(dx: -6, dy: -6).contains(converted) {
      return super.hitTest(point, with: event)
    }
    return nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, bounds.height > 0 else { return }

    // 让系统原生 UITabBar 按其固有高度贴底排布，上方留出空间供液态放大透镜自然伸展不被裁切
    let fitted = tabBar.sizeThatFits(CGSize(width: bounds.width, height: bounds.height))
    let barHeight = max(fitted.height, 49.0)
    let y = max(0, bounds.height - barHeight)
    tabBar.frame = CGRect(x: 0, y: y, width: bounds.width, height: barHeight)
  }

  func applyUpdate(_ args: [String: Any]) {
    if let dark = args["isDark"] as? Bool {
      isDark = dark
    }
    if let argb = (args["accentColor"] as? NSNumber)?.uint32Value {
      accentColor = Self.colorFromARGB(argb)
    }
    if let count = (args["badgeCount"] as? NSNumber)?.intValue {
      badgeCount = count
    }
    if let isDot = args["badgeIsDot"] as? Bool {
      badgeIsDot = isDot
    }

    var rebuilt = false
    if let rawTabs = args["tabs"] as? [[String: Any]] {
      let parsed = rawTabs.map {
        TabDescriptor(
          id: $0["id"] as? String ?? "home",
          label: $0["label"] as? String ?? ""
        )
      }
      if parsed != tabs {
        tabs = parsed
        rebuildTabItems()
        rebuilt = true
      }
    }

    if let idx = (args["selectedIndex"] as? NSNumber)?.intValue,
       idx >= 0, idx < max(tabs.count, 1) {
      selectedIndex = idx
    }

    applyAppearance()
    updateBadges()
    syncSelectedItem(force: rebuilt)
    setNeedsLayout()
  }

  private func rebuildTabItems() {
    let items: [UITabBarItem] = tabs.enumerated().map { idx, tab in
      let (normalImg, selectedImg) = Self.tabImages(for: tab.id)
      let item = UITabBarItem(title: tab.label, image: normalImg, selectedImage: selectedImg)
      item.tag = idx
      return item
    }
    tabBar.setItems(items, animated: false)
  }

  private func applyAppearance() {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    overrideUserInterfaceStyle = style
    tabBar.overrideUserInterfaceStyle = style
    tabBar.tintColor = accentColor
  }

  private func updateBadges() {
    guard let items = tabBar.items else { return }
    for (idx, item) in items.enumerated() where idx < tabs.count {
      if tabs[idx].id == "dynamics" && badgeCount > 0 {
        item.badgeValue = badgeIsDot ? "" : (badgeCount > 99 ? "99+" : "\(badgeCount)")
        item.badgeColor = accentColor
      } else {
        item.badgeValue = nil
      }
    }
  }

  private func syncSelectedItem(force: Bool) {
    guard let items = tabBar.items, selectedIndex >= 0, selectedIndex < items.count else { return }
    let target = items[selectedIndex]
    if force || tabBar.selectedItem !== target {
      tabBar.selectedItem = target
    }
  }

  // MARK: - UITabBarDelegate

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    let idx = item.tag
    selectedIndex = idx
    onSelect(idx)
  }

  private static func tabImages(for tabId: String) -> (UIImage?, UIImage?) {
    switch tabId {
    case "home":
      let n = UIImage(named: "TabHome")?.withRenderingMode(.alwaysTemplate)
      let s = UIImage(named: "TabHomeFill")?.withRenderingMode(.alwaysTemplate)
      return (n ?? UIImage(systemName: "house"), s ?? n ?? UIImage(systemName: "house.fill"))
    case "dynamics":
      let n = UIImage(named: "TabDynamics")?.withRenderingMode(.alwaysTemplate)
      let s = UIImage(named: "TabDynamicsFill")?.withRenderingMode(.alwaysTemplate)
      return (n ?? UIImage(systemName: "sparkles"), s ?? n ?? UIImage(systemName: "sparkles"))
    case "mine":
      let n = UIImage(named: "TabMine")?.withRenderingMode(.alwaysTemplate)
      let s = UIImage(named: "TabMineFill")?.withRenderingMode(.alwaysTemplate)
      return (n ?? UIImage(systemName: "person"), s ?? n ?? UIImage(systemName: "person.fill"))
    case "live":
      let img = UIImage(systemName: "dot.radiowaves.left.and.right")
      return (img, img)
    case "hot":
      return (UIImage(systemName: "flame"), UIImage(systemName: "flame.fill"))
    case "bangumi":
      return (UIImage(systemName: "play.tv"), UIImage(systemName: "play.tv.fill"))
    default:
      return (UIImage(systemName: "circle"), UIImage(systemName: "circle.fill"))
    }
  }

  private static func colorFromARGB(_ argb: UInt32) -> UIColor {
    let a = CGFloat((argb >> 24) & 0xFF) / 255.0
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: a)
  }
}
