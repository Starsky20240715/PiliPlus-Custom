import Flutter
import UIKit

/// Native iOS 26/27 Liquid Glass plugin providing:
/// 1. `com.example.piliplus/liquid_glass_surface`: reusable native UIGlassEffect backdrop surface.
/// 2. `com.example.piliplus/liquid_glass_tabbar`: slim 52pt interactive draggable Liquid Glass tab bar
///    with native liquid lens morphing, SF Symbols, badge support, and Taptic feedback.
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

// MARK: - 1. Reusable Liquid Glass Surface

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
    container.isUserInteractionEnabled = false

    let effectView = UIVisualEffectView(effect: nil)
    effectView.translatesAutoresizingMaskIntoConstraints = false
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

// MARK: - 2. Slim 52pt Draggable Native Liquid Glass TabBar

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
  private let tabBarView: SlimLiquidGlassTabBarView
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
    self.tabBarView = SlimLiquidGlassTabBarView(frame: frame, initialArgs: args) { index in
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

private struct TabDescriptor {
  let id: String
  let label: String
}

private final class SlimLiquidGlassTabBarView: UIView {
  private let onSelect: (Int) -> Void
  private let outerGlassView = UIVisualEffectView(effect: nil)
  private let lensView = UIVisualEffectView(effect: nil)
  private let itemsStack = UIStackView()

  private var itemViews: [SlimTabItemView] = []
  private var tabs: [TabDescriptor] = []
  private var selectedIndex: Int = 0
  private var visualIndex: Int = 0
  private var isDark: Bool = false
  private var accentColor: UIColor = UIColor(red: 0.19, green: 0.53, blue: 0.93, alpha: 1.0)
  private var badgeCount: Int = 0
  private var badgeIsDot: Bool = false

  private var isDragging = false
  private var dragLensCenterX: CGFloat = 0
  private var lastPanX: CGFloat = 0
  private var velocityX: CGFloat = 0
  private let haptic = UISelectionFeedbackGenerator()

  private let insetH: CGFloat = 4.0
  private let insetV: CGFloat = 3.5

  init(frame: CGRect, initialArgs: [String: Any], onSelect: @escaping (Int) -> Void) {
    self.onSelect = onSelect
    super.init(frame: frame)
    backgroundColor = .clear
    clipsToBounds = false

    outerGlassView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(outerGlassView)
    NSLayoutConstraint.activate([
      outerGlassView.leadingAnchor.constraint(equalTo: leadingAnchor),
      outerGlassView.trailingAnchor.constraint(equalTo: trailingAnchor),
      outerGlassView.topAnchor.constraint(equalTo: topAnchor),
      outerGlassView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    // Floating liquid lens pill inside the outer glass capsule
    lensView.isUserInteractionEnabled = false
    outerGlassView.contentView.addSubview(lensView)

    itemsStack.axis = .horizontal
    itemsStack.distribution = .fillEqually
    itemsStack.alignment = .fill
    itemsStack.translatesAutoresizingMaskIntoConstraints = false
    itemsStack.isUserInteractionEnabled = false
    outerGlassView.contentView.addSubview(itemsStack)
    NSLayoutConstraint.activate([
      itemsStack.leadingAnchor.constraint(equalTo: outerGlassView.contentView.leadingAnchor, constant: insetH),
      itemsStack.trailingAnchor.constraint(equalTo: outerGlassView.contentView.trailingAnchor, constant: -insetH),
      itemsStack.topAnchor.constraint(equalTo: outerGlassView.contentView.topAnchor, constant: insetV),
      itemsStack.bottomAnchor.constraint(equalTo: outerGlassView.contentView.bottomAnchor, constant: -insetV),
    ])

    let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    outerGlassView.addGestureRecognizer(tap)

    let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    pan.maximumNumberOfTouches = 1
    outerGlassView.addGestureRecognizer(pan)

    applyUpdate(initialArgs)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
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

    if let rawTabs = args["tabs"] as? [[String: Any]] {
      let parsed = rawTabs.map {
        TabDescriptor(
          id: $0["id"] as? String ?? "home",
          label: $0["label"] as? String ?? ""
        )
      }
      if parsed.count != tabs.count || zip(parsed, tabs).contains(where: { $0.id != $1.id || $0.label != $1.label }) {
        tabs = parsed
        rebuildItems()
      }
    }

    if let idx = (args["selectedIndex"] as? NSNumber)?.intValue,
       idx >= 0, idx < max(tabs.count, 1) {
      let changed = idx != selectedIndex
      selectedIndex = idx
      if !isDragging {
        visualIndex = idx
        if changed && bounds.width > 0 {
          animateLensTo(index: idx, dragging: false)
        }
      }
    }

    applyAppearance()
    updateItemStates()
    setNeedsLayout()
  }

  private func rebuildItems() {
    itemViews.forEach { $0.removeFromSuperview() }
    itemViews.removeAll()
    for tab in tabs {
      let item = SlimTabItemView(tabId: tab.id, label: tab.label)
      itemsStack.addArrangedSubview(item)
      itemViews.append(item)
    }
  }

  private func applyAppearance() {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    overrideUserInterfaceStyle = style
    outerGlassView.overrideUserInterfaceStyle = style
    lensView.overrideUserInterfaceStyle = style

    if #available(iOS 26.0, *) {
      let outerGlass = UIGlassEffect(style: .regular)
      outerGlass.isInteractive = true
      outerGlassView.effect = outerGlass
      outerGlassView.cornerConfiguration = .capsule()

      let lensGlass = UIGlassEffect(style: .clear)
      lensGlass.isInteractive = true
      lensGlass.tintColor = isDark
        ? UIColor.white.withAlphaComponent(0.14)
        : UIColor.white.withAlphaComponent(0.55)
      lensView.effect = lensGlass
      lensView.cornerConfiguration = .capsule()
    } else {
      outerGlassView.effect = UIBlurEffect(
        style: isDark ? .systemThinMaterialDark : .systemThinMaterialLight
      )
      outerGlassView.clipsToBounds = true
      outerGlassView.layer.cornerCurve = .continuous
      outerGlassView.layer.cornerRadius = bounds.height / 2

      lensView.effect = nil
      lensView.backgroundColor = isDark
        ? UIColor.white.withAlphaComponent(0.16)
        : UIColor.black.withAlphaComponent(0.08)
      lensView.clipsToBounds = true
      lensView.layer.cornerCurve = .continuous
      lensView.layer.cornerRadius = max(0, (bounds.height - insetV * 2) / 2)
    }
  }

  private func updateItemStates() {
    let inactiveColor: UIColor = isDark
      ? UIColor.white.withAlphaComponent(0.68)
      : UIColor.label.withAlphaComponent(0.66)

    for (i, item) in itemViews.enumerated() {
      let isSelected = i == visualIndex
      item.update(
        selected: isSelected,
        activeColor: accentColor,
        inactiveColor: inactiveColor
      )
      if item.tabId == "dynamics" {
        item.updateBadge(count: badgeCount, isDot: badgeIsDot)
      } else {
        item.updateBadge(count: 0, isDot: false)
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if #unavailable(iOS 26.0) {
      outerGlassView.layer.cornerRadius = bounds.height / 2
      lensView.layer.cornerRadius = max(0, (bounds.height - insetV * 2) / 2)
    }
    guard !tabs.isEmpty, bounds.width > insetH * 2 else { return }
    if !isDragging {
      let slotW = (bounds.width - insetH * 2) / CGFloat(tabs.count)
      let lensH = max(0, bounds.height - insetV * 2)
      lensView.transform = .identity
      lensView.frame = CGRect(
        x: insetH + slotW * CGFloat(visualIndex),
        y: insetV,
        width: slotW,
        height: lensH
      )
    }
  }

  private func indexForX(_ x: CGFloat) -> Int {
    guard !tabs.isEmpty else { return 0 }
    let usableW = max(1, bounds.width - insetH * 2)
    let ratio = (x - insetH) / usableW
    return max(0, min(tabs.count - 1, Int(floor(ratio * CGFloat(tabs.count)))))
  }

  private func animateLensTo(index: Int, dragging: Bool) {
    guard !tabs.isEmpty, bounds.width > insetH * 2 else { return }
    let slotW = (bounds.width - insetH * 2) / CGFloat(tabs.count)
    let lensH = max(0, bounds.height - insetV * 2)
    let targetCenter = CGPoint(
      x: insetH + slotW * (CGFloat(index) + 0.5),
      y: insetV + lensH * 0.5
    )

    UIView.animate(
      withDuration: 0.36,
      delay: 0,
      usingSpringWithDamping: 0.78,
      initialSpringVelocity: 0.6,
      options: [.allowUserInteraction, .beginFromCurrentState]
    ) {
      self.lensView.transform = .identity
      self.lensView.bounds = CGRect(x: 0, y: 0, width: slotW, height: lensH)
      self.lensView.center = targetCenter
    }
  }

  @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
    let point = gesture.location(in: outerGlassView)
    let idx = indexForX(point.x)
    haptic.selectionChanged()
    visualIndex = idx
    selectedIndex = idx
    updateItemStates()
    animateLensTo(index: idx, dragging: false)
    onSelect(idx)
  }

  @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
    guard !tabs.isEmpty, bounds.width > insetH * 2 else { return }
    let slotW = (bounds.width - insetH * 2) / CGFloat(tabs.count)
    let lensH = max(0, bounds.height - insetV * 2)
    let point = gesture.location(in: outerGlassView)
    let minCenterX = insetH + slotW * 0.5
    let maxCenterX = bounds.width - insetH - slotW * 0.5

    switch gesture.state {
    case .began:
      isDragging = true
      haptic.prepare()
      lastPanX = point.x
      velocityX = 0
      dragLensCenterX = max(minCenterX, min(maxCenterX, point.x))
      let hoverIdx = indexForX(point.x)
      if hoverIdx != visualIndex {
        visualIndex = hoverIdx
        haptic.selectionChanged()
        updateItemStates()
      }
      UIView.animate(
        withDuration: 0.22,
        delay: 0,
        usingSpringWithDamping: 0.72,
        initialSpringVelocity: 0.9,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        self.lensView.bounds = CGRect(x: 0, y: 0, width: slotW, height: lensH)
        self.lensView.center = CGPoint(x: self.dragLensCenterX, y: self.insetV + lensH * 0.5)
        self.lensView.transform = CGAffineTransform(scaleX: 1.12, y: 1.16)
      }

    case .changed:
      let dx = point.x - lastPanX
      lastPanX = point.x
      velocityX = velocityX * 0.65 + dx * 0.35
      // Subtle rubber-band at edges
      let clamped: CGFloat
      if point.x < minCenterX {
        clamped = minCenterX + (point.x - minCenterX) * 0.25
      } else if point.x > maxCenterX {
        clamped = maxCenterX + (point.x - maxCenterX) * 0.25
      } else {
        clamped = point.x
      }
      dragLensCenterX = clamped
      let stretch = min(0.14, abs(velocityX) * 0.011)
      lensView.center = CGPoint(x: dragLensCenterX, y: insetV + lensH * 0.5)
      lensView.transform = CGAffineTransform(
        scaleX: 1.12 + stretch,
        y: 1.16 - stretch * 0.42
      )

      let hoverIdx = indexForX(point.x)
      if hoverIdx != visualIndex {
        visualIndex = hoverIdx
        haptic.selectionChanged()
        updateItemStates()
      }

    case .ended, .cancelled, .failed:
      isDragging = false
      let targetIdx = indexForX(point.x)
      visualIndex = targetIdx
      selectedIndex = targetIdx
      updateItemStates()
      animateLensTo(index: targetIdx, dragging: false)
      onSelect(targetIdx)

    default:
      break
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

private final class SlimTabItemView: UIView {
  let tabId: String
  private let iconView = UIImageView()
  private let titleLabel = UILabel()
  private let badgeLabel = UILabel()

  private let normalSymbol: String
  private let selectedSymbol: String

  init(tabId: String, label: String) {
    self.tabId = tabId
    switch tabId {
    case "home":
      self.normalSymbol = "house"
      self.selectedSymbol = "house.fill"
    case "dynamics":
      self.normalSymbol = "play.circle"
      self.selectedSymbol = "play.circle.fill"
    case "mine":
      self.normalSymbol = "person"
      self.selectedSymbol = "person.fill"
    default:
      self.normalSymbol = "square.grid.2x2"
      self.selectedSymbol = "square.grid.2x2.fill"
    }
    super.init(frame: .zero)
    isUserInteractionEnabled = false

    iconView.contentMode = .scaleAspectFit
    iconView.translatesAutoresizingMaskIntoConstraints = false

    titleLabel.text = label
    titleLabel.font = UIFont.systemFont(ofSize: 9.5, weight: .semibold)
    titleLabel.textAlignment = .center
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    badgeLabel.font = UIFont.systemFont(ofSize: 9, weight: .bold)
    badgeLabel.textColor = .white
    badgeLabel.backgroundColor = .systemRed
    badgeLabel.textAlignment = .center
    badgeLabel.clipsToBounds = true
    badgeLabel.isHidden = true
    badgeLabel.translatesAutoresizingMaskIntoConstraints = false

    addSubview(iconView)
    addSubview(titleLabel)
    addSubview(badgeLabel)

    NSLayoutConstraint.activate([
      iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
      iconView.topAnchor.constraint(equalTo: topAnchor, constant: 4.5),
      iconView.widthAnchor.constraint(equalToConstant: 21),
      iconView.heightAnchor.constraint(equalToConstant: 21),

      titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 1.5),
      titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),

      badgeLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: -4),
      badgeLabel.topAnchor.constraint(equalTo: iconView.topAnchor, constant: -2),
    ])
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func update(selected: Bool, activeColor: UIColor, inactiveColor: UIColor) {
    let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: selected ? .semibold : .medium)
    let sym = selected ? selectedSymbol : normalSymbol
    iconView.image = UIImage(systemName: sym, withConfiguration: cfg)
    let tint = selected ? activeColor : inactiveColor
    iconView.tintColor = tint
    titleLabel.textColor = tint
  }

  func updateBadge(count: Int, isDot: Bool) {
    if count <= 0 {
      badgeLabel.isHidden = true
      return
    }
    badgeLabel.isHidden = false
    badgeLabel.constraints.filter { $0.firstAttribute == .width || $0.firstAttribute == .height }.forEach {
      badgeLabel.removeConstraint($0)
    }
    if isDot {
      badgeLabel.text = ""
      badgeLabel.layer.cornerRadius = 3.5
      NSLayoutConstraint.activate([
        badgeLabel.widthAnchor.constraint(equalToConstant: 7),
        badgeLabel.heightAnchor.constraint(equalToConstant: 7),
      ])
    } else {
      let text = count > 99 ? "99+" : "\(count)"
      badgeLabel.text = text
      badgeLabel.layer.cornerRadius = 6.5
      let minW: CGFloat = text.count <= 1 ? 13 : (text.count == 2 ? 18 : 24)
      NSLayoutConstraint.activate([
        badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: minW),
        badgeLabel.heightAnchor.constraint(equalToConstant: 13),
      ])
    }
  }
}
