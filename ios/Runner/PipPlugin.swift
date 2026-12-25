import AVKit
import CoreImage
import Flutter
import UIKit

/// Picture-in-Picture for the video texture rendered by media_kit (mpv).
///
/// mpv renders into `CVPixelBuffer`s owned by a `FlutterTexture` that is
/// private to media_kit_video, so the engine's texture registry is hooked to
/// map texture ids to textures and to get notified of new frames. Frames of the
/// tracked texture are copied and fed to an `AVSampleBufferDisplayLayer`, which
/// is used as the PiP content source (iOS 15+).
final class PipPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.example.piliplus/pip"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = PipPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    TextureTracker.install(on: registrar.textures())
  }

  private let channel: FlutterMethodChannel
  private var _session: AnyObject?

  @available(iOS 15.0, *)
  private var session: PipSession? {
    get { _session as? PipSession }
    set { _session = newValue }
  }

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    TextureTracker.onFrameAvailable = { [weak self] textureId in
      guard #available(iOS 15.0, *), let session = self?.session,
        session.textureId == textureId
      else { return }
      session.frameAvailable()
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard #available(iOS 15.0, *) else {
      result(call.method == "isAvailable" ? false : nil)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "isAvailable":
      result(AVPictureInPictureController.isPictureInPictureSupported())
    case "enter":
      guard let textureId = (args["textureId"] as? NSNumber)?.int64Value else {
        result(FlutterError(code: "ARGS", message: "textureId is required", details: nil))
        return
      }
      let session: PipSession
      if let current = self.session, current.textureId == textureId {
        session = current
      } else {
        tearDown()
        session = PipSession(textureId: textureId) { [weak self] method, arguments in
          self?.channel.invokeMethod(method, arguments: arguments)
        }
        session.onStop = { [weak self, weak session] in
          // Keep the session alive while armed for auto-enter.
          guard let self, let session, self.session === session,
            !session.autoEnter
          else { return }
          self.tearDown()
        }
        self.session = session
      }
      session.configure(
        width: (args["width"] as? NSNumber)?.doubleValue ?? 16,
        height: (args["height"] as? NSNumber)?.doubleValue ?? 9
      )
      session.update(args)
      if args["autoEnter"] as? Bool == true {
        session.autoEnter = true
      } else {
        session.start()
      }
      result(nil)
    case "update":
      session?.update(args)
      result(nil)
    case "addDanmaku":
      if let items = args["items"] as? [[String: Any]] {
        session?.enqueueDanmaku(items)
      }
      result(nil)
    case "clearDanmaku":
      session?.clearDanmaku()
      result(nil)
    case "disableAutoEnter":
      if let session {
        session.autoEnter = false
        if !session.isActive {
          tearDown()
        }
      }
      result(nil)
    case "dispose":
      tearDown()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  @available(iOS 15.0, *)
  private func tearDown() {
    session?.invalidate()
    session = nil
  }
}

// MARK: - Session

@available(iOS 15.0, *)
private final class PipSession: NSObject {
  /// Upper bound of the longest side of the frames sent to PiP.
  private static let maxDimension = 1920.0
  /// Frame interval used while armed for auto-enter but not yet in PiP.
  private static let idleFrameInterval = 0.25

  let textureId: Int64
  var onStop: (() -> Void)?
  private(set) var isActive = false

  var autoEnter = false {
    didSet { updateAutoEnter() }
  }

  private let sendEvent: (String, Any?) -> Void
  private let sourceView: SampleBufferView
  private let displayLayer: AVSampleBufferDisplayLayer
  private let timebase: CMTimebase
  private var controller: AVPictureInPictureController!
  private var possibleObservation: NSKeyValueObservation?
  private var observers: [NSObjectProtocol] = []
  private var enteredBackground = false

  private var isPlaying = false
  private var isLive = false
  private var speed = 1.0
  private var duration = CMTime.zero
  private var pendingStart = false
  private var stopRequested = false
  private var restoring = false
  /// Whether to leave the app once PiP has started, see `start()`.
  private var backgroundOnStart = false
  private var frameInFlight = false
  private var lastFrameTime: CFTimeInterval = 0
  /// Whether a frame has been enqueued, PiP shows a black window otherwise.
  private var hasFrame = false

  // Accessed on `frameQueue` only.
  private let frameQueue = DispatchQueue(label: "com.example.piliplus.pip.frame")
  private let ciContext = CIContext(options: [
    .workingColorSpace: NSNull(),
    .outputColorSpace: NSNull(),
    .cacheIntermediates: false,
  ])
  private var pool: CVPixelBufferPool?
  private var poolSize = CGSize.zero
  private var formatDescription: CMVideoFormatDescription?
  /// Size of the PiP window in pixels, zero until known.
  private var renderSize = CGSize.zero
  /// Native danmaku overlay engine, accessed on `frameQueue` only.
  private let danmakuRenderer = PipDanmakuRenderer()
  private var fqIsActive = false
  private var fqIsPlaying = false
  private var fqSpeed = 1.0

  init(textureId: Int64, sendEvent: @escaping (String, Any?) -> Void) {
    let sourceView = SampleBufferView()
    let displayLayer = sourceView.layer as! AVSampleBufferDisplayLayer
    displayLayer.videoGravity = .resizeAspect
    var timebase: CMTimebase?
    CMTimebaseCreateWithSourceClock(
      allocator: kCFAllocatorDefault,
      sourceClock: CMClockGetHostTimeClock(),
      timebaseOut: &timebase
    )
    // Drives the progress shown in the PiP window.
    displayLayer.controlTimebase = timebase

    self.textureId = textureId
    self.sendEvent = sendEvent
    self.sourceView = sourceView
    self.displayLayer = displayLayer
    self.timebase = timebase!
    super.init()

    controller = AVPictureInPictureController(
      contentSource: .init(sampleBufferDisplayLayer: displayLayer, playbackDelegate: self)
    )
    controller.delegate = self
    controller.canStartPictureInPictureAutomaticallyFromInline = false
    possibleObservation = controller.observe(\.isPictureInPicturePossible) {
      [weak self] _, _ in
      DispatchQueue.main.async { self?.startIfPending() }
    }
    // The video is shown inline again once the app is back in the foreground.
    // Starting PiP also posts foreground notifications, and stopping it is
    // ignored until the scene is active, hence `didActivate` after background.
    observers = [
      NotificationCenter.default.addObserver(
        forName: UIScene.didEnterBackgroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        // Also posted while active when PiP stops.
        if UIApplication.shared.applicationState == .background {
          self?.enteredBackground = true
        }
      },
      NotificationCenter.default.addObserver(
        forName: UIScene.didActivateNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        guard let self, self.enteredBackground else { return }
        self.enteredBackground = false
        if self.controller.isPictureInPictureActive {
          self.stopRequested = true
          self.controller.stopPictureInPicture()
        }
      },
    ]
  }

  /// Places the (hidden) source layer where the player usually is, so the
  /// system's start/stop animation roughly matches the inline video.
  func configure(width: Double, height: Double) {
    guard let window = Self.hostWindow() else { return }
    if sourceView.superview !== window {
      // Below the Flutter view: it must be in the window, but not visible.
      window.insertSubview(sourceView, at: 0)
    }
    let aspectRatio = width > 0 && height > 0 ? width / height : 16 / 9
    let bounds = window.bounds
    var size = CGSize(width: bounds.width, height: bounds.width / aspectRatio)
    if size.height > bounds.height {
      size = CGSize(width: bounds.height * aspectRatio, height: bounds.height)
    }
    let y =
      bounds.height > bounds.width
      ? window.safeAreaInsets.top : (bounds.height - size.height) / 2
    sourceView.frame = CGRect(
      x: (bounds.width - size.width) / 2,
      y: y,
      width: size.width,
      height: size.height
    )
    frameAvailable(force: true)
  }

  func update(_ args: [String: Any]) {
    if let value = args["isPlaying"] as? Bool { isPlaying = value }
    if let value = args["isLive"] as? Bool { isLive = value }
    if let value = (args["duration"] as? NSNumber)?.int64Value {
      duration = CMTime(value: value, timescale: 1000)
    }
    if let value = (args["speed"] as? NSNumber)?.doubleValue { speed = value }
    if let position = (args["position"] as? NSNumber)?.int64Value {
      let isBuffering = args["isBuffering"] as? Bool ?? false
      CMTimebaseSetRateAndAnchorTime(
        timebase,
        rate: isPlaying && !isBuffering ? speed : 0,
        anchorTime: CMTime(value: position, timescale: 1000),
        immediateSourceTime: CMClockGetTime(CMClockGetHostTimeClock())
      )
    }
    let playingSnapshot = isPlaying
    let speedSnapshot = speed
    let dmEnabled = args["danmakuEnabled"] as? Bool
    let dmOpacity = (args["danmakuOpacity"] as? NSNumber)?.doubleValue
    let dmArea = (args["danmakuArea"] as? NSNumber)?.doubleValue
    let dmFontScale = (args["danmakuFontScale"] as? NSNumber)?.doubleValue
    let dmDuration = (args["danmakuDuration"] as? NSNumber)?.doubleValue
    let dmStaticDuration = (args["danmakuStaticDuration"] as? NSNumber)?.doubleValue
    let dmStrokeWidth = (args["danmakuStrokeWidth"] as? NSNumber)?.doubleValue
    frameQueue.async { [weak self] in
      guard let self else { return }
      self.fqIsPlaying = playingSnapshot
      self.fqSpeed = speedSnapshot
      self.danmakuRenderer.updateConfig(
        enabled: dmEnabled,
        opacity: dmOpacity,
        area: dmArea,
        fontScale: dmFontScale,
        duration: dmDuration,
        staticDuration: dmStaticDuration,
        strokeWidth: dmStrokeWidth
      )
    }
    controller.invalidatePlaybackState()
  }

  func enqueueDanmaku(_ rawItems: [[String: Any]]) {
    guard !rawItems.isEmpty else { return }
    var parsed: [PipPendingDanmaku] = []
    parsed.reserveCapacity(rawItems.count)
    for item in rawItems {
      guard let text = item["text"] as? String, !text.isEmpty else { continue }
      let color = (item["color"] as? NSNumber)?.uint32Value ?? 0xFFFFFFFF
      let mode = (item["mode"] as? NSNumber)?.intValue ?? 0
      let selfSend = item["selfSend"] as? Bool ?? false
      parsed.append(
        PipPendingDanmaku(text: text, colorARGB: color, mode: mode, selfSend: selfSend)
      )
    }
    guard !parsed.isEmpty else { return }
    frameQueue.async { [weak self] in
      self?.danmakuRenderer.enqueue(parsed)
    }
  }

  func clearDanmaku() {
    frameQueue.async { [weak self] in
      self?.danmakuRenderer.clear()
    }
  }

  /// Enters PiP and then leaves the app, so that the video only plays in the
  /// PiP window, as on Android where the whole activity becomes the window.
  func start() {
    guard !controller.isPictureInPictureActive else { return }
    pendingStart = true
    backgroundOnStart = true
    startIfPending()
    // Give up if PiP doesn't become possible shortly, so a stale request
    // doesn't start PiP unexpectedly later.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, self.pendingStart else { return }
      self.pendingStart = false
      self.backgroundOnStart = false
      self.sendEvent("onStateChanged", ["active": false, "error": "PiP is not possible"])
      self.onStop?()
    }
  }

  private func startIfPending() {
    guard pendingStart, hasFrame, controller.isPictureInPicturePossible else { return }
    pendingStart = false
    controller.startPictureInPicture()
  }

  private func updateAutoEnter() {
    // AVKit may start PiP as soon as the app goes to background.
    controller.canStartPictureInPictureAutomaticallyFromInline = autoEnter && hasFrame
  }

  func invalidate() {
    pendingStart = false
    possibleObservation?.invalidate()
    observers.forEach(NotificationCenter.default.removeObserver)
    controller.delegate = nil
    if controller.isPictureInPictureActive {
      controller.stopPictureInPicture()
    }
    if isActive {
      isActive = false
      sendEvent("onStateChanged", ["active": false])
    }
    // The content source retains its playback delegate (`self`).
    controller.contentSource = nil
    sourceView.removeFromSuperview()
    frameQueue.async { [weak self] in
      self?.fqIsActive = false
      self?.danmakuRenderer.clear()
    }
  }

  // MARK: Frames

  /// Must be called on the main thread.
  func frameAvailable(force: Bool = false) {
    guard !frameInFlight, let texture = TextureTracker.texture(for: textureId) else {
      return
    }
    let now = CACurrentMediaTime()
    if !force && !isActive && now - lastFrameTime < Self.idleFrameInterval {
      return
    }
    guard let source = texture.copyPixelBuffer()?.takeRetainedValue() else { return }
    lastFrameTime = now
    frameInFlight = true
    // The source buffer is reused by mpv a few frames later, so it is copied
    // (and downscaled if needed) instead of being handed to the layer as is.
    frameQueue.async { [weak self] in
      guard let self else { return }
      var enqueued = false
      if let copy = self.copy(source), let sampleBuffer = self.makeSampleBuffer(copy) {
        enqueued = self.enqueue(sampleBuffer)
      }
      DispatchQueue.main.async {
        self.frameInFlight = false
        if enqueued && !self.hasFrame {
          self.hasFrame = true
          self.updateAutoEnter()
          self.startIfPending()
        }
      }
    }
  }

  private func copy(_ source: CVPixelBuffer) -> CVPixelBuffer? {
    let sourceWidth = Double(CVPixelBufferGetWidth(source))
    let sourceHeight = Double(CVPixelBufferGetHeight(source))
    guard sourceWidth > 0, sourceHeight > 0 else { return nil }
    var scale = min(1, Self.maxDimension / max(sourceWidth, sourceHeight))
    if renderSize.width > 0 && renderSize.height > 0 {
      // No need for more pixels than the PiP window has.
      scale = min(
        scale,
        max(renderSize.width / sourceWidth, renderSize.height / sourceHeight)
      )
    }
    let size = CGSize(
      width: (sourceWidth * scale).rounded(),
      height: (sourceHeight * scale).rounded()
    )

    if pool == nil || poolSize != size {
      pool = nil
      poolSize = size
      let attributes: [CFString: Any] = [
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey: Int(size.width),
        kCVPixelBufferHeightKey: Int(size.height),
        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        kCVPixelBufferMetalCompatibilityKey: true,
      ]
      CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
    }
    guard let pool else { return nil }

    var output: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output)
    guard let output else { return nil }

    var image = CIImage(cvPixelBuffer: source)
    if scale < 1 {
      image = image.transformed(
        by: CGAffineTransform(
          scaleX: size.width / sourceWidth,
          y: size.height / sourceHeight
        )
      )
    }
    if fqIsActive {
      image = danmakuRenderer.composite(
        onto: image,
        canvasSize: size,
        isPlaying: fqIsPlaying,
        speed: fqSpeed
      )
    }
    ciContext.render(image, to: output)
    return output
  }

  private func makeSampleBuffer(_ pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
    let matches =
      formatDescription.map {
        CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: pixelBuffer)
      } ?? false
    if !matches {
      formatDescription = nil
      CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: nil,
        imageBuffer: pixelBuffer,
        formatDescriptionOut: &formatDescription
      )
    }
    guard let formatDescription else { return nil }

    var timing = CMSampleTimingInfo(
      duration: .invalid,
      presentationTimeStamp: CMTimebaseGetTime(timebase),
      decodeTimeStamp: .invalid
    )
    var sampleBuffer: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
      allocator: nil,
      imageBuffer: pixelBuffer,
      formatDescription: formatDescription,
      sampleTiming: &timing,
      sampleBufferOut: &sampleBuffer
    )
    guard let sampleBuffer else { return nil }

    // Frames are already paced by mpv.
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(
      sampleBuffer,
      createIfNecessary: true
    ), CFArrayGetCount(attachments) > 0 {
      let dict = unsafeBitCast(
        CFArrayGetValueAtIndex(attachments, 0),
        to: CFMutableDictionary.self
      )
      CFDictionarySetValue(
        dict,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
      )
    }
    return sampleBuffer
  }

  private func enqueue(_ sampleBuffer: CMSampleBuffer) -> Bool {
    if #available(iOS 17.0, *) {
      let renderer = displayLayer.sampleBufferRenderer
      if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
        renderer.flush()
      }
      renderer.enqueue(sampleBuffer)
      return renderer.status != .failed
    } else {
      if displayLayer.status == .failed || displayLayer.requiresFlushToResumeDecoding {
        displayLayer.flush()
      }
      displayLayer.enqueue(sampleBuffer)
      return displayLayer.status != .failed
    }
  }

  /// Same as the home gesture. There is no public API for this, `suspend` is
  /// a private method of `UIApplication`.
  private static func moveToBackground() {
    UIControl().sendAction(#selector(URLSessionTask.suspend), to: UIApplication.shared, for: nil)
  }

  private static func hostWindow() -> UIWindow? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    return windows.first { $0.rootViewController is FlutterViewController }
      ?? windows.first { $0.isKeyWindow }
  }
}

@available(iOS 15.0, *)
extension PipSession: AVPictureInPictureControllerDelegate {
  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    isActive = true
    stopRequested = false
    restoring = false
    frameQueue.async { [weak self] in
      self?.fqIsActive = true
      self?.danmakuRenderer.resetClock()
    }
    frameAvailable(force: true)
    sendEvent("onStateChanged", ["active": true])
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    if backgroundOnStart {
      backgroundOnStart = false
      Self.moveToBackground()
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    isActive = false
    backgroundOnStart = false
    frameQueue.async { [weak self] in
      self?.fqIsActive = false
      self?.danmakuRenderer.clear()
    }
    sendEvent("onStateChanged", ["active": false, "error": error.localizedDescription])
    DispatchQueue.main.async { [weak self] in self?.onStop?() }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    restoring = true
    completionHandler(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    isActive = false
    frameQueue.async { [weak self] in
      self?.fqIsActive = false
      self?.danmakuRenderer.clear()
    }
    // Neither restored nor stopped by the app: closed from the PiP window.
    let closed = !restoring && !stopRequested
    stopRequested = false
    restoring = false
    sendEvent("onStateChanged", ["active": false, "closed": closed])
    DispatchQueue.main.async { [weak self] in self?.onStop?() }
  }
}

@available(iOS 15.0, *)
extension PipSession: AVPictureInPictureSampleBufferPlaybackDelegate {
  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    setPlaying playing: Bool
  ) {
    isPlaying = playing
    let speedSnapshot = speed
    frameQueue.async { [weak self] in
      self?.fqIsPlaying = playing
      self?.fqSpeed = speedSnapshot
    }
    CMTimebaseSetRate(timebase, rate: playing ? speed : 0)
    pictureInPictureController.invalidatePlaybackState()
    sendEvent("setPlaying", playing)
  }

  func pictureInPictureControllerTimeRangeForPlayback(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> CMTimeRange {
    if isLive || !(duration.seconds > 0) {
      return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    return CMTimeRange(start: .zero, duration: duration)
  }

  func pictureInPictureControllerIsPlaybackPaused(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> Bool {
    !isPlaying
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    didTransitionToRenderSize newRenderSize: CMVideoDimensions
  ) {
    // Reported in points.
    let scale = max(sourceView.traitCollection.displayScale, 1)
    let size = CGSize(
      width: Double(newRenderSize.width) * scale,
      height: Double(newRenderSize.height) * scale
    )
    frameQueue.async { [weak self] in
      self?.renderSize = size
      DispatchQueue.main.async { self?.frameAvailable(force: true) }
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    skipByInterval skipInterval: CMTime,
    completion completionHandler: @escaping () -> Void
  ) {
    let target = CMTimeClampToRange(
      CMTimeAdd(CMTimebaseGetTime(timebase), skipInterval),
      range: CMTimeRange(start: .zero, duration: duration)
    )
    CMTimebaseSetTime(timebase, time: target)
    clearDanmaku()
    sendEvent("skip", Int((skipInterval.seconds * 1000).rounded()))
    completionHandler()
  }

  func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> Bool {
    false
  }
}

private final class SampleBufferView: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
}

// MARK: - Native PiP Danmaku Overlay

private struct PipPendingDanmaku {
  let text: String
  let colorARGB: UInt32
  /// 0 = scroll, 1 = top, 2 = bottom
  let mode: Int
  let selfSend: Bool
}

private final class PipActiveDanmaku {
  let sprite: CIImage
  let width: Double
  let height: Double
  let mode: Int
  let track: Int
  let startTime: Double
  let duration: Double

  init(
    sprite: CIImage,
    width: Double,
    height: Double,
    mode: Int,
    track: Int,
    startTime: Double,
    duration: Double
  ) {
    self.sprite = sprite
    self.width = width
    self.height = height
    self.mode = mode
    self.track = track
    self.startTime = startTime
    self.duration = duration
  }
}

/// Lightweight CoreImage-based danmaku compositor that runs exclusively on `frameQueue`.
private final class PipDanmakuRenderer {
  private static let maxPending = 40
  private static let maxActive = 28

  private var enabled = true
  private var opacity = 0.85
  private var area = 0.75
  private var fontScale = 1.0
  private var scrollDuration = 7.0
  private var staticDuration = 4.0
  private var strokeWidth = 1.5

  private var pending: [PipPendingDanmaku] = []
  private var active: [PipActiveDanmaku] = []
  private var clock: Double = 0
  private var lastWallTime: CFTimeInterval = 0

  func updateConfig(
    enabled: Bool?,
    opacity: Double?,
    area: Double?,
    fontScale: Double?,
    duration: Double?,
    staticDuration: Double?,
    strokeWidth: Double?
  ) {
    if let enabled {
      self.enabled = enabled
      if !enabled {
        pending.removeAll()
        active.removeAll()
      }
    }
    if let opacity { self.opacity = min(max(opacity, 0.15), 1.0) }
    if let area { self.area = min(max(area, 0.25), 1.0) }
    if let fontScale { self.fontScale = min(max(fontScale, 0.6), 1.8) }
    if let duration { self.scrollDuration = min(max(duration, 3.5), 16.0) }
    if let staticDuration { self.staticDuration = min(max(staticDuration, 2.0), 10.0) }
    if let strokeWidth { self.strokeWidth = min(max(strokeWidth, 0.0), 4.0) }
  }

  func enqueue(_ items: [PipPendingDanmaku]) {
    guard enabled else { return }
    pending.append(contentsOf: items)
    if pending.count > Self.maxPending {
      pending.removeFirst(pending.count - Self.maxPending)
    }
  }

  func clear() {
    pending.removeAll()
    active.removeAll()
    lastWallTime = 0
  }

  func resetClock() {
    lastWallTime = CACurrentMediaTime()
  }

  func composite(
    onto videoImage: CIImage,
    canvasSize: CGSize,
    isPlaying: Bool,
    speed: Double
  ) -> CIImage {
    guard enabled, canvasSize.width >= 60, canvasSize.height >= 40 else {
      return videoImage
    }

    let wallNow = CACurrentMediaTime()
    if lastWallTime > 0 && isPlaying {
      let dt = min(max(wallNow - lastWallTime, 0), 0.12)
      clock += dt * max(speed, 0.25)
    }
    lastWallTime = wallNow

    // Drop expired items
    active.removeAll { clock >= $0.startTime + $0.duration }

    let width = Double(canvasSize.width)
    let height = Double(canvasSize.height)
    let fontSize = max(14.0, min(height * 0.068 * fontScale, height * 0.14))
    let trackHeight = ceil(fontSize * 1.28)
    let topMargin = max(6.0, height * 0.035)
    let bottomMargin = max(8.0, height * 0.05)
    let usableHeight = max(trackHeight, height * area - topMargin)
    let maxScrollTracks = max(1, Int(floor(usableHeight / trackHeight)))
    let maxStaticTracks = max(1, Int(floor((height * 0.45) / trackHeight)))

    // Promote pending items into available tracks
    if !pending.isEmpty {
      let batch = pending
      pending.removeAll()
      for item in batch {
        if active.count >= Self.maxActive && !item.selfSend {
          continue
        }
        guard let rendered = renderSprite(item, fontSize: fontSize, maxWidth: width * 0.92) else {
          continue
        }
        let duration = item.mode == 0 ? scrollDuration : staticDuration
        if let track = findTrack(
          mode: item.mode,
          spriteWidth: rendered.width,
          canvasWidth: width,
          duration: duration,
          fontSize: fontSize,
          maxScrollTracks: maxScrollTracks,
          maxStaticTracks: maxStaticTracks,
          allowForce: item.selfSend
        ) {
          active.append(
            PipActiveDanmaku(
              sprite: rendered.image,
              width: rendered.width,
              height: rendered.height,
              mode: item.mode,
              track: track,
              startTime: clock,
              duration: duration
            )
          )
        }
      }
    }

    guard !active.isEmpty else { return videoImage }

    var result = videoImage
    for dm in active {
      let progress = (clock - dm.startTime) / dm.duration
      if progress < 0 || progress > 1 { continue }

      let x: Double
      let ciY: Double
      switch dm.mode {
      case 1: // top centered
        x = (width - dm.width) * 0.5
        let topY = topMargin + Double(dm.track) * trackHeight
        ciY = height - topY - dm.height
      case 2: // bottom centered
        x = (width - dm.width) * 0.5
        ciY = bottomMargin + Double(dm.track) * trackHeight
      default: // scroll right -> left
        x = width - progress * (width + dm.width)
        let topY = topMargin + Double(dm.track) * trackHeight
        ciY = height - topY - dm.height
      }

      // Skip if completely outside vertical bounds
      if ciY + dm.height < 0 || ciY > height { continue }
      let placed = dm.sprite.transformed(by: CGAffineTransform(translationX: x, y: ciY))
      result = placed.composited(over: result)
    }

    return result.cropped(to: CGRect(origin: .zero, size: canvasSize))
  }

  private func findTrack(
    mode: Int,
    spriteWidth: Double,
    canvasWidth: Double,
    duration: Double,
    fontSize: Double,
    maxScrollTracks: Int,
    maxStaticTracks: Int,
    allowForce: Bool
  ) -> Int? {
    if mode == 1 || mode == 2 {
      for t in 0..<maxStaticTracks {
        let occupied = active.contains {
          $0.mode == mode && $0.track == t && clock < $0.startTime + $0.duration
        }
        if !occupied { return t }
      }
      return allowForce ? 0 : nil
    }

    // Scroll track collision check
    let gap = max(18.0, fontSize * 0.9)
    let newSpeed = (canvasWidth + spriteWidth) / duration
    for t in 0..<maxScrollTracks {
      let trackItems = active.filter { $0.mode == 0 && $0.track == t }
      var canFit = true
      for prev in trackItems {
        let elapsed = clock - prev.startTime
        let prevProgress = elapsed / prev.duration
        if prevProgress >= 1.0 { continue }
        let prevLeft = canvasWidth - prevProgress * (canvasWidth + prev.width)
        let prevRight = prevLeft + prev.width
        // Must have completely entered right edge with breathing gap
        if prevRight + gap > canvasWidth {
          canFit = false
          break
        }
        // Must not catch up before previous danmaku exits left edge
        let prevRemain = prev.startTime + prev.duration - clock
        if prevRemain > 0 {
          let newLeftAtPrevExit = canvasWidth - newSpeed * prevRemain
          if newLeftAtPrevExit < gap {
            canFit = false
            break
          }
        }
      }
      if canFit { return t }
    }
    return allowForce ? 0 : nil
  }

  private func renderSprite(
    _ item: PipPendingDanmaku,
    fontSize: Double,
    maxWidth: Double
  ) -> (image: CIImage, width: Double, height: Double)? {
    let text = item.text
    let font = UIFont.systemFont(ofSize: CGFloat(fontSize), weight: .semibold)
    let r = CGFloat((item.colorARGB >> 16) & 0xFF) / 255.0
    let g = CGFloat((item.colorARGB >> 8) & 0xFF) / 255.0
    let b = CGFloat(item.colorARGB & 0xFF) / 255.0
    let alpha = CGFloat(opacity)
    let fillColor = UIColor(red: r, green: g, blue: b, alpha: alpha)
    let strokeColor = UIColor(white: 0, alpha: min(1.0, alpha * 0.9))

    let strokePts = CGFloat(max(1.2, strokeWidth * 2.2))
    let strokeAttrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .strokeColor: strokeColor,
      .strokeWidth: strokePts,
    ]
    let fillAttrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: fillColor,
    ]

    let nsText = text as NSString
    let measured = nsText.size(withAttributes: fillAttrs)
    let padX: CGFloat = item.selfSend ? 10 : 6
    let padY: CGFloat = item.selfSend ? 4 : 3
    let clampedTextW = item.mode == 0 ? measured.width : min(measured.width, CGFloat(maxWidth))
    let imgW = ceil(clampedTextW + padX * 2)
    let imgH = ceil(measured.height + padY * 2)
    guard imgW > 0, imgH > 0 else { return nil }

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: imgW, height: imgH), format: format)
    let uiImage = renderer.image { ctx in
      let drawRect = CGRect(x: padX, y: padY, width: clampedTextW, height: measured.height)
      if item.selfSend {
        let borderRect = CGRect(x: 1, y: 1, width: imgW - 2, height: imgH - 2)
        let path = UIBezierPath(roundedRect: borderRect, cornerRadius: 5)
        UIColor(white: 1.0, alpha: alpha * 0.85).setStroke()
        path.lineWidth = 1.5
        path.stroke()
      }
      if strokeWidth > 0 {
        nsText.draw(in: drawRect, withAttributes: strokeAttrs)
      }
      nsText.draw(in: drawRect, withAttributes: fillAttrs)
    }

    guard let cgImage = uiImage.cgImage else { return nil }
    let ciImage = CIImage(cgImage: cgImage, options: [.colorSpace: NSNull()])
    return (ciImage, Double(imgW), Double(imgH))
  }
}

// MARK: - Texture tracking

/// Hooks the engine's `FlutterTextureRegistry` to keep track of registered
/// textures and to observe their frame updates. Main thread only.
private enum TextureTracker {
  private final class WeakTexture {
    weak var value: FlutterTexture?
    init(_ value: FlutterTexture) { self.value = value }
  }

  private static var textures = [Int64: WeakTexture]()
  private static var installed = false

  static var onFrameAvailable: ((Int64) -> Void)?

  static func texture(for textureId: Int64) -> FlutterTexture? {
    textures[textureId]?.value
  }

  static func install(on registry: FlutterTextureRegistry) {
    guard !installed, let cls = object_getClass(registry) else { return }
    installed = true

    let registerSelector = NSSelectorFromString("registerTexture:")
    hook(cls, registerSelector) { original in
      typealias Function = @convention(c) (AnyObject, Selector, AnyObject) -> Int64
      let function = unsafeBitCast(original, to: Function.self)
      let block: @convention(block) (AnyObject, AnyObject) -> Int64 = { this, texture in
        let textureId = function(this, registerSelector, texture)
        if let texture = texture as? FlutterTexture {
          Self.textures = Self.textures.filter { $0.value.value != nil }
          Self.textures[textureId] = WeakTexture(texture)
        }
        return textureId
      }
      return unsafeBitCast(block, to: AnyObject.self)
    }

    let frameAvailableSelector = NSSelectorFromString("textureFrameAvailable:")
    hook(cls, frameAvailableSelector) { original in
      typealias Function = @convention(c) (AnyObject, Selector, Int64) -> Void
      let function = unsafeBitCast(original, to: Function.self)
      let block: @convention(block) (AnyObject, Int64) -> Void = { this, textureId in
        function(this, frameAvailableSelector, textureId)
        Self.onFrameAvailable?(textureId)
      }
      return unsafeBitCast(block, to: AnyObject.self)
    }
  }

  private static func hook(
    _ cls: AnyClass,
    _ selector: Selector,
    _ makeBlock: (IMP) -> AnyObject
  ) {
    guard let method = class_getInstanceMethod(cls, selector) else {
      NSLog("PipPlugin: \(cls) does not respond to \(selector)")
      return
    }
    let imp = imp_implementationWithBlock(makeBlock(method_getImplementation(method)))
    // Add an override if the method is inherited, so the superclass is untouched.
    if !class_addMethod(cls, selector, imp, method_getTypeEncoding(method)) {
      method_setImplementation(method, imp)
    }
  }
}
