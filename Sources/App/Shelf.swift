import Combine
import Foundation

/// The widgets, which belong to Runner.app inside this app (Widgets/Runner.swift).
enum Shelf {
  private static let id = Store.id + ".runner"
  private static let tools = System.type("CHSToolSupportService", in: "ChronoServices", as: Tools.Type.self)?.init()

  /// Draws the widgets anew whenever the collection changes, now and not when the system finds the time.
  @MainActor static func follow(_ store: Store) -> AnyCancellable {
    store.$tags.dropFirst().removeDuplicates().sink { _ in tools?.reloadTimelinesOfKind("card", containedIn: id, reason: "Inlay") { _ in } }
  }

  /// TrollStore only tells the system of the app it installs. This does the same for the one inside, after an update or when the system has forgotten it.
  static func setUp() {
    register()
    stay()
  }

  private static func register() {
    let app = Bundle.main.bundleURL.appendingPathComponent("Runner.app").resolvingSymlinksInPath()
    let known = System.type("LSApplicationProxy", in: "CoreServices", as: Proxy.Type.self)?.applicationProxyForIdentifier(id), made = try? app.appendingPathComponent("Runner").resourceValues(forKeys: [.creationDateKey]).creationDate
    guard let made, known?.bundleURL?.resolvingSymlinksInPath() != app || known?.registeredDate ?? .distantPast < made else { return }
    // What runs of the last version would go on for days.
    var ids = [pid_t](repeating: 0, count: 4096), path = [CChar](repeating: 0, count: 4096)
    let count = Int(proc_listallpids(&ids, 16384))
    for id in ids.prefix(count) where proc_pidpath(id, &path, 4096) > 0 && String(cString: path).contains("/Inlay.app/Runner.app/") { kill(id, SIGKILL) }
    let plugins = ["Cards", "Picker"].map { name in
      let id = "\(id).\(name.lowercased())", home = System.type("MCMPluginKitPluginDataContainer", in: "MobileContainerManager", as: Container.Type.self)?.containerWithIdentifier(id, createIfNecessary: true, existed: nil, error: nil)?.url.path ?? ""
      return (id, [
        "ApplicationType": "PluginKitPlugin", "CFBundleIdentifier": id, "Path": "\(app.path)/PlugIns/\(name).appex", "PluginOwnerBundleID": Self.id, "Entitlements": ["com.apple.chrono.open-urls-direct": true],
        "IsContainerized": true, "Container": home, "EnvironmentVariables": ["HOME": home, "CFFIXED_USER_HOME": home, "TMPDIR": home + "/tmp"],
      ] as [String: Any])
    }
    _ = System.type("LSApplicationWorkspace", in: "CoreServices", as: Workspace.Type.self)?.defaultWorkspace()
      .registerApplicationDictionary(["ApplicationType": "System", "CFBundleIdentifier": id, "Path": app.path, "Entitlements": ["com.apple.developer.legacyvoip": true], "_LSBundlePlugins": Dictionary(uniqueKeysWithValues: plugins)])
  }

  /// Keeps the Lock Screen where it is when a widget on it is tapped. SpringBoard leaves it before it hands over the tap, unless the app of the widget is among the icons it knows,
  /// and those go by a name that the layout of the Home Screen gives them. So there is one more in it that goes by the runner's, in a list that the iPhone keeps but does not show. The runner itself still has no icon.
  private static func stay() {
    let file = URL(fileURLWithPath: "/var/mobile/Library/SpringBoard/IconState.plist"), list = "favoriteToday"
    guard let data = try? Data(contentsOf: file), var layout = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return }
    let icons = layout[list] as? [Any] ?? []
    guard !icons.contains(where: { ($0 as? [String: Any])?["displayIdentifier"] as? String == id }) else { return }
    layout[list] = icons + [["iconType": "custom", "elementType": "widget", "gridSize": "small", "displayIdentifier": id, "uniqueIdentifier": id, "containerBundleIdentifier": id, "bundleIdentifier": id + ".cards", "widgetIdentifier": "card"]]
    guard let new = try? PropertyListSerialization.data(fromPropertyList: layout, format: .binary, options: 0), (try? new.write(to: file, options: .atomic)) != nil else { return }
    System.type("SBSHomeScreenService", in: "SpringBoardServices", as: HomeScreen.Type.self)?.init().reloadHomeScreenLayout()
  }
}

@_silgen_name("proc_listallpids") private func proc_listallpids(_ ids: UnsafeMutablePointer<pid_t>, _ size: Int32) -> Int32
@_silgen_name("proc_pidpath") private func proc_pidpath(_ id: pid_t, _ path: UnsafeMutablePointer<CChar>, _ size: UInt32) -> Int32
@objc private protocol Tools {
  init()
  func reloadTimelinesOfKind(_ kind: String, containedIn id: String, reason: String, completion: @escaping (Error?) -> Void)
}
@objc private protocol HomeScreen {
  init()
  func reloadHomeScreenLayout()
}
@objc private protocol Proxy {
  static func applicationProxyForIdentifier(_ id: String) -> Self?
  var bundleURL: URL? { get }
  var registeredDate: Date? { get }
}
@objc private protocol Container {
  static func containerWithIdentifier(_ id: String, createIfNecessary: Bool, existed: UnsafeMutablePointer<ObjCBool>?, error: NSErrorPointer) -> Self?
  var url: URL { get }
}
@objc private protocol Workspace {
  static func defaultWorkspace() -> Self
  func registerApplicationDictionary(_ app: [String: Any]) -> Bool
}
