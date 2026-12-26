import UIKit

/// Does what a widget asks for, as BackgroundShortcutRunner does for Shortcuts: a program without an interface, which iOS only ever runs in the background.
/// iOS hands it the tap itself, on the Home Screen and the Lock Screen, because the widgets belong to it and it has no icon. With an icon, iOS would open the app.
@main final class Runner: UIResponder, UIApplicationDelegate {
  func application(_ application: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
    if let card = url.host.flatMap(UUID.init) { Job(card: card).toggle() }
    return true
  }

  /// It never stays in front, whatever brought it there.
  func applicationDidBecomeActive(_ application: UIApplication) { exit(0) }
}
