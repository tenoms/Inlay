import UIKit

/// Does what a widget asks for, as BackgroundShortcutRunner does for Shortcuts: a program without an interface, which iOS only ever runs in the background.
/// iOS hands it the tap because the widgets belong to it: on the Home Screen as long as it has no icon, or iOS would open the app, and on the Lock Screen by way of Shelf.stay.
@main final class Runner: UIResponder, UIApplicationDelegate {
  func applicationDidFinishLaunching(_ application: UIApplication) { Gap.update() }

  func application(_ application: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
    guard let card = url.host.flatMap(UUID.init) else { return true }
    // On the Lock Screen it comes without having been unlocked. This asks for the face or the passcode if it has to, and does not leave the Lock Screen either.
    let time = application.beginBackgroundTask()
    System.function("SBSRequestPasscodeUnlockUI", in: "SpringBoardServices", as: (@convention(c) (@escaping @convention(block) (Bool) -> Void) -> Void).self)? { isUnlocked in
      if isUnlocked { Job(card: card).toggle() }
      application.endBackgroundTask(time)
    }
    return true
  }

  /// It never stays in front, whatever brought it there.
  func applicationDidBecomeActive(_ application: UIApplication) { exit(0) }
}
