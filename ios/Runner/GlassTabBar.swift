import Flutter
import UIKit

/// The system's own tab bar, drawn over the Flutter page.
///
/// On iOS 26 and later a `UITabBar` is Liquid Glass: the sliding highlight,
/// dragging across tabs, the large-text preview and the answers to Reduce
/// Transparency and Reduce Motion are all the system's. Before iOS 26 it is
/// the old opaque bar, so [isAvailable] is false and Flutter draws its own.
enum GlassTabBar {
  static let viewType = "edge/tab_bar"

  static var isAvailable: Bool {
    guard #available(iOS 26.0, *) else { return false }
    // Apps can ask the system for the old design; it draws no glass then.
    return Bundle.main.object(forInfoDictionaryKey: "UIDesignRequiresCompatibility") as? Bool != true
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(
      GlassTabBarFactory(messenger: registrar.messenger()), withId: viewType)
    FlutterMethodChannel(name: viewType, binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        call.method == "isAvailable" ? result(isAvailable) : result(FlutterMethodNotImplemented)
      }
  }
}

private final class GlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView
  {
    GlassTabBarView(frame: frame, viewId: viewId, messenger: messenger, args: args)
  }
}

private final class GlassTabBarView: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let bar: UITabBar
  private let container: GlassTabBarContainer
  private let channel: FlutterMethodChannel
  private var symbols: [String] = []

  init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger, args: Any?) {
    bar = UITabBar(frame: frame)
    container = GlassTabBarContainer(bar: bar, frame: frame)
    channel = FlutterMethodChannel(
      name: "\(GlassTabBar.viewType)/\(viewId)", binaryMessenger: messenger)
    super.init()
    bar.delegate = self
    container.onAsk = { [weak self] in self?.channel.invokeMethod("ask", arguments: nil) }
    update(args)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else { return result(FlutterMethodNotImplemented) }
      self?.update(call.arguments)
      result(nil)
    }
  }

  func view() -> UIView { container }

  /// Everything the bar shows, in one map. Items are rebuilt only when their
  /// symbols change: replacing them mid-slide would cut the highlight short.
  private func update(_ args: Any?) {
    guard let map = args as? [String: Any],
      let items = map["items"] as? [[String: Any]],
      let selected = map["selected"] as? Int, items.indices.contains(selected)
    else { return }
    container.overrideUserInterfaceStyle = map["dark"] as? Bool == true ? .dark : .light
    container.setAsk(label: map["ask"] as? String)
    if let tint = map["tint"] as? Int { bar.tintColor = UIColor(argb: tint) }
    let names = items.map { $0["symbol"] as? String ?? "" }
    if names != symbols {
      symbols = names
      bar.items = names.enumerated().map { index, name in
        UITabBarItem(
          title: nil, image: UIImage(systemName: name),
          selectedImage: UIImage(systemName: "\(name).fill")
        ).tagged(index)
      }
    }
    for (item, entry) in zip(bar.items ?? [], items) {
      item.title = entry["label"] as? String
      // A bare dot: the badge's own pill is clear and the mark is its text.
      let waiting = entry["waiting"] as? String
      item.badgeColor = .clear
      if let dot = map["dot"] as? Int {
        item.setBadgeTextAttributes([.foregroundColor: UIColor(argb: dot)], for: .normal)
      }
      item.badgeValue = waiting == nil ? nil : "●"
      item.accessibilityLabel = [item.title, waiting].compactMap { $0 }.joined(separator: ", ")
    }
    if let item = bar.items?[selected], bar.selectedItem !== item { bar.selectedItem = item }
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("select", arguments: item.tag)
  }
}

/// The bar with the coach's round glass button beside it, where the system
/// puts a separate search button.
private final class GlassTabBarContainer: UIView {
  private let bar: UITabBar
  private let button = UIButton(type: .system)
  var onAsk: (() -> Void)?

  /// The system bar's own capsule: its height, its width with three tabs when
  /// there is room, and its distance from the sides.
  private static let capsule: CGFloat = 62
  private static let threeTabs: CGFloat = 275
  private static let side: CGFloat = 21
  private static let gap: CGFloat = 8

  /// Glass paints its edge just outside its frame, and Flutter only covers a
  /// platform view inside its bounds: without room above, that edge showed as
  /// a thin line on top of every sheet. `GlassTabBar.rim` in Dart.
  private static let rim: CGFloat = 2

  init(bar: UITabBar, frame: CGRect) {
    self.bar = bar
    super.init(frame: frame)
    addSubview(bar)
    if #available(iOS 26.0, *) {
      var look = UIButton.Configuration.glass()
      look.image = UIImage(
        systemName: "sparkle",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .medium))
      look.cornerStyle = .capsule
      button.configuration = look
    }
    button.isHidden = true
    button.addAction(UIAction { [weak self] _ in self?.onAsk?() }, for: .touchUpInside)
    addSubview(button)
  }

  required init?(coder: NSCoder) { fatalError("not made from a nib") }

  func setAsk(label: String?) {
    button.accessibilityLabel = label
    if button.isHidden != (label == nil) {
      button.isHidden = label == nil
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !button.isHidden else {
      bar.frame = bounds.inset(by: UIEdgeInsets(top: Self.rim, left: 0, bottom: 0, right: 0))
      return
    }
    // The bar centres its capsule and keeps a margin on both sides, so its
    // frame ends one margin past the capsule. No wider than the capsule needs,
    // or the tabs would sit further from the edge than the button does.
    let size = Self.capsule
    let left = bounds.width - Self.side - size
    let width = min(left - Self.gap + Self.side, Self.threeTabs + 2 * Self.side)
    bar.frame = CGRect(x: 0, y: Self.rim, width: width, height: bounds.height - Self.rim)
    button.frame = CGRect(x: left, y: Self.rim, width: size, height: size)
    bringSubviewToFront(button)
  }
}

private extension UITabBarItem {
  func tagged(_ index: Int) -> UITabBarItem {
    tag = index
    return self
  }
}

private extension UIColor {
  convenience init(argb: Int) {
    self.init(
      red: CGFloat((argb >> 16) & 0xFF) / 255, green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255, alpha: CGFloat((argb >> 24) & 0xFF) / 255)
  }
}
