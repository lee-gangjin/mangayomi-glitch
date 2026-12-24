import Flutter
import UIKit

final class DuoSystemBarChannelGlitch: NSObject {
  static let shared = DuoSystemBarChannelGlitch()
  private var channel: FlutterMethodChannel?
  private var revision = 0

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "glitch/duo_system_bar", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "supported":
        if #available(iOS 27.1, *) { result(DuoSystemBarChannelGlitch.windowEdge()) } else { result(0) }
      case "update":
        if #available(iOS 26.0, *) {
          let args = call.arguments as? [String: Any]
          self?.revision += 1
          let revision = self?.revision
          DispatchQueue.main.async {
            guard let self, self.revision == revision else { return }
            self.update(args)
          }
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  static var host: DuoSystemBarHostGlitch? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .compactMap { $0.rootViewController as? DuoSystemBarHostGlitch }
      .first
  }

  @available(iOS 27.1, *)
  static func windowEdge() -> Int {
    host?.traitCollection.verticalBarEdge.rawValue ?? 0
  }

  @available(iOS 26.0, *)
  private func update(_ args: [String: Any]?) {
    guard let host = DuoSystemBarChannelGlitch.host else { return }
    host.onTab = { [weak self] index in self?.channel?.invokeMethod("tab", arguments: index) }
    host.onBack = { [weak self] in self?.channel?.invokeMethod("back", arguments: nil) }
    host.onTurn = { [weak self] index in self?.channel?.invokeMethod("turn", arguments: index) }
    host.onEdge = { [weak self] edge in self?.channel?.invokeMethod("edge", arguments: edge) }
    host.apply(args.map(DuoSystemBarStateGlitch.init))
  }
}

struct DuoSystemBarStateGlitch {
  let items: [DuoGlassTabGlitch]
  let selected: Int
  let iconSize: CGFloat
  let restore: Bool
  let back: Bool
  let backCode: Int
  let turns: [String]
  let turnCodes: [Int]

  init(_ map: [String: Any]) {
    let raw = map["items"] as? [[String: Any]] ?? []
    items = raw.enumerated().map { entry in
      DuoGlassTabGlitch(
        id: entry.offset,
        code: (entry.element["code"] as? NSNumber)?.intValue ?? 0,
        label: entry.element["label"] as? String ?? "")
    }
    selected = (map["selected"] as? NSNumber)?.intValue ?? -1
    iconSize = CGFloat((map["iconSize"] as? NSNumber)?.doubleValue ?? 24)
    restore = map["restore"] as? Bool ?? false
    back = map["back"] as? Bool ?? false
    backCode = (map["backCode"] as? NSNumber)?.intValue ?? 0
    turns = map["turns"] as? [String] ?? []
    turnCodes = (map["turnCodes"] as? [NSNumber] ?? []).map(\.intValue)
  }
}

final class DuoSystemBarPaneGlitch: UIViewController {
  weak var host: DuoSystemBarHostGlitch?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if view.window != nil { host?.attachFlutter(to: self) }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    host?.attachFlutter(to: self)
  }
}

final class DuoSystemBarHostGlitch: UITabBarController, UITabBarControllerDelegate {
  private var flutter: FlutterViewController?
  var onTab: ((Int) -> Void)?
  var onBack: (() -> Void)?
  var onTurn: ((Int) -> Void)?
  var onEdge: ((Int) -> Void)?
  private var signature = ""
  private var backItem: UIBarButtonItem?
  private var turnItems: [UIBarButtonItem] = []

  private func pane() -> DuoSystemBarPaneGlitch {
    let pane = DuoSystemBarPaneGlitch()
    pane.host = self
    pane.navigationItem.leftItemsSupplementBackButton = false
    if #available(iOS 27.1, *) {
      pane.navigationItem.verticalBarCompressionBehavior = .prefersBarItems
    }
    return pane
  }

  private func navigation() -> UINavigationController {
    let navigation = UINavigationController(rootViewController: pane())
    navigation.navigationBar.standardAppearance.configureWithTransparentBackground()
    navigation.navigationBar.scrollEdgeAppearance = navigation.navigationBar.standardAppearance
    navigation.setNavigationBarHidden(navigationBarHidden, animated: false)
    return navigation
  }

  private var navigationBarHidden: Bool {
    if #available(iOS 27.1, *) {
      return traitCollection.verticalBarEdge == .unspecified || (backItem == nil && turnItems.isEmpty && isTabBarHidden)
    }
    return true
  }

  private var topPane: DuoSystemBarPaneGlitch? {
    (selectedViewController as? UINavigationController)?.topViewController as? DuoSystemBarPaneGlitch
  }

  func applyBack(to pane: DuoSystemBarPaneGlitch) {
    if #available(iOS 16.0, *) {
      pane.navigationItem.leadingItemGroups = backItem.map { [UIBarButtonItemGroup.fixedGroup(items: [$0])] } ?? []
      pane.navigationItem.trailingItemGroups = turnItems.count < 2 ? [] : [.fixedGroup(items: Array(turnItems[..<2]))]
    }
    pane.toolbarItems = Array(turnItems.dropFirst(2))
    pane.navigationController?.setToolbarHidden(turnItems.isEmpty || navigationBarHidden, animated: false)
    pane.navigationController?.setNavigationBarHidden(navigationBarHidden, animated: false)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    delegate = self
    let flutter = FlutterViewController(project: nil, nibName: nil, bundle: nil)
    self.flutter = flutter
    view.backgroundColor = flutter.view.backgroundColor
    if #available(iOS 18.0, *) {
      tabs = [UITab(title: "", image: nil, identifier: "glitch.tab.root") { [unowned self] _ in self.navigation() }]
      setTabBarHidden(true, animated: false)
    } else {
      viewControllers = [navigation()]
      tabBar.isHidden = true
    }
    if #available(iOS 27.1, *) {
      registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
        (host: DuoSystemBarHostGlitch, _: UITraitCollection) in
        host.onEdge?(host.traitCollection.verticalBarEdge.rawValue)
        if let pane = host.topPane { host.applyBack(to: pane) }
      }
    }
  }

  func attachFlutter(to pane: DuoSystemBarPaneGlitch) {
    guard let flutter, flutter.parent !== pane else { return }
    if flutter.parent != nil {
      flutter.willMove(toParent: nil)
      flutter.view.removeFromSuperview()
      flutter.removeFromParent()
    }
    pane.addChild(flutter)
    flutter.view.frame = pane.view.bounds
    flutter.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    pane.view.addSubview(flutter.view)
    flutter.didMove(toParent: pane)
    applyBack(to: pane)
  }

  @available(iOS 26.0, *)
  func apply(_ state: DuoSystemBarStateGlitch?) {
    guard let state else {
      backItem = nil
      turnItems = []
      setTabBarHidden(true, animated: true)
      if let pane = topPane { applyBack(to: pane) }
      return
    }
    let signature = state.items.map { "\($0.code)|\($0.label)" }.joined(separator: ",")
    if !state.items.isEmpty && signature != self.signature {
      self.signature = signature
      tabs = state.items.map { item in
        UITab(
          title: item.label,
          image: DuoSystemBarHostGlitch.glyph(item.code, size: state.iconSize),
          identifier: "glitch.tab.\(item.id)"
        ) { [unowned self] _ in self.navigation() }
      }
    }
    if state.back {
      if backItem == nil {
        let item = UIBarButtonItem(
          image: DuoSystemBarHostGlitch.glyph(state.backCode, size: state.iconSize),
          primaryAction: UIAction { [weak self] _ in self?.onBack?() })
        if #available(iOS 27.1, *) { item.axisBehavior = .verticalPreferred }
        backItem = item
      }
    } else {
      backItem = nil
    }
    if turnItems.count != state.turns.count {
      turnItems = zip(state.turns, state.turnCodes).enumerated().map { entry in
        let item = UIBarButtonItem(
          title: entry.element.0,
          image: DuoSystemBarHostGlitch.glyph(entry.element.1, size: state.iconSize),
          primaryAction: UIAction { [weak self] _ in self?.onTurn?(entry.offset) })
        if #available(iOS 27.1, *) { item.axisBehavior = .verticalPreferred }
        return item
      }
    }
    if state.selected >= 0 && state.selected < tabs.count && selectedTab !== tabs[state.selected] {
      selectedTab = tabs[state.selected]
    }
    if state.restore {
      UIView.performWithoutAnimation {
        setTabBarHidden(false, animated: false)
        view.layoutIfNeeded()
        if let pane = topPane { applyBack(to: pane) }
        view.layoutIfNeeded()
      }
    } else {
      setTabBarHidden(state.items.isEmpty, animated: true)
      if let pane = topPane { applyBack(to: pane) }
    }
  }

  @available(iOS 26.0, *)
  private static func glyph(_ code: Int, size: CGFloat) -> UIImage? {
    guard let font = DuoGlassFontGlitch.uiFont(size: size, filled: false) else {
      return UIImage(systemName: "circle")
    }
    let text = NSAttributedString(
      string: DuoGlassFontGlitch.glyph(code), attributes: [.font: font, .foregroundColor: UIColor.black])
    let side = ceil(size * 1.2)
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
    return renderer.image { _ in
      let bounds = text.boundingRect(with: CGSize(width: side, height: side), options: .usesLineFragmentOrigin, context: nil)
      text.draw(at: CGPoint(x: (side - bounds.width) / 2, y: (side - bounds.height) / 2))
    }.withRenderingMode(.alwaysTemplate)
  }

  @available(iOS 18.0, *)
  func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
    if let index = tabs.firstIndex(where: { $0 === selectedTab }) { onTab?(index) }
  }

  override var childForStatusBarStyle: UIViewController? { flutter }
  override var childForStatusBarHidden: UIViewController? { flutter }
  override var childForHomeIndicatorAutoHidden: UIViewController? { flutter }
  override var childForScreenEdgesDeferringSystemGestures: UIViewController? { flutter }
}
