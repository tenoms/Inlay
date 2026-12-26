import notify
import UIKit

/// The strip of screen between the sensors and the camera, which iOS keeps dark. gap.m lights it.
enum Gap {
  static let cutout: CGRect = {
    let area = UIScreen.main.value(forKey: "_exclusionArea") as? NSObject, cutout = area?.value(forKey: "rect") as? CGRect ?? .zero
    return cutout.minY > 0 ? cutout : CGRect(x: 0, y: cutout.maxY + 8, width: 0, height: 0)  // below a notch, there is nothing to open, and the time runs around the seconds
  }()

  /// As long as this process lives, or from now on.
  static func light(forGood: Bool = false) {
    if cutout.height > 0 { System.start("gap", [cutout.minX, cutout.minY, cutout.width, cutout.height].map { "\($0)" } + (forGood ? [] : ["\(getpid())"])) }
  }

  /// Does what the settings say. After the phone was switched off, SpringBoard starts the runner, as it does with apps for calls that want to be there at once, and that comes here again.
  static func update() {
    let isOn = Store.settings.showsGap
    System.type("FBSApplicationDataStore", in: "FrontBoardServices", as: Memory.Type.self)?.storeForApplication(Store.id + ".runner")?.setObject(isOn, forKey: "SBApplicationAutoLaunchForVoIP")
    if isOn { light(forGood: true) } else { notify_post(Store.id + ".gap") }
  }
}

@objc private protocol Memory {
  static func storeForApplication(_ id: String) -> Self?
  func setObject(_ object: Any, forKey key: String)
}
