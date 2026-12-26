import AudioToolbox
import SwiftUI

/// Shows the job at the Dynamic Island, above every app. It lives in a process of its own, so that nothing has to be opened for it.
@MainActor enum Island {
  private static var shown: [Any] = []

  static func run() -> Never {
    // There is no app for UIKit to be opened with, so it is set up by hand, as in Lessica's TrollSpeed.
    for (framework, function) in [("GraphicsServices", "GSInitialize"), ("BackBoardServices", "BKSDisplayServicesStart"), ("UIKitCore", "UIApplicationInitialize"), ("UIKitCore", "UIApplicationInstantiateSingleton")] {
      System.function(function, in: framework, as: (@convention(c) (AnyClass) -> Void).self)?(UIApplication.self)  // only the last one looks at the class
    }
    let worker = Worker { exit(0) }, window = Pane(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 200)), view = UIHostingController(rootView: IslandView(store: worker.store))
    view.view.backgroundColor = .clear
    (window.rootViewController, window.windowLevel, window.isHidden) = (view, .init(Pane.level), false)
    let host = System.type("SBSAccessibilityWindowHostingController", in: "SpringBoardServices", as: WindowHost.Type.self)?.init()
    host?.registerWindow(withContextID: window.value(forKey: "_contextId") as? UInt32 ?? 0, atLevel: Pane.level)
    shown = [window, host as Any, worker, Shelf.follow(worker.store)]
    RunLoop.main.run()
    exit(0)
  }
}

/// SpringBoard keeps windows registered here above every app.
@objc private protocol WindowHost {
  init()
  func registerWindow(withContextID context: UInt32, atLevel level: Double)
}

/// UIKit asks a window these questions when it decides how to host it. Touches go to what lies below.
private final class Pane: UIWindow {
  static let level = 10_000_003.0  // the system has its own island at 10,000,002
  @objc class func _isSystemWindow() -> Bool { true }
  @objc func _isWindowServerHostingManaged() -> Bool { false }
  @objc func _ignoresHitTest() -> Bool { true }
  @objc func _isSecure() -> Bool { true }
  @objc func _shouldCreateContextAsSecure() -> Bool { true }
}

/// The island opens downward and says which card it is and how long it stays, in the color of the card. It never gets wide enough to cover the clock.
struct IslandView: View {
  @ObservedObject var store: Store
  @State private var isOpen = false
  private let cutout: CGRect = {
    let area = UIScreen.main.value(forKey: "_exclusionArea") as? NSObject, cutout = area?.value(forKey: "rect") as? CGRect ?? .zero
    return cutout.minY > 0 ? cutout : CGRect(x: 0, y: cutout.maxY + 8, width: 0, height: 0)  // below a notch, there is nothing to open
  }()

  var body: some View {
    let job = isOpen ? store.job : nil, card = store[job?.card], phase = job?.phase
    let light = phase?.verdict ?? card?.cover.glow ?? .gold, rim: CGFloat = job == nil ? 0 : 2.5
    let shape = RoundedRectangle(cornerRadius: job == nil ? cutout.height / 2 : 25, style: .continuous)
    VStack(spacing: 0) {
      Color.clear.frame(width: cutout.width + 2 * rim, height: cutout.height + rim)
      if let job {
        HStack(spacing: 9) {
          Sign(job: job, light: light)
          Text(job.kind == .use && phase != .failed ? card?.title ?? "" : job.note).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 11).padding(.trailing, 15).padding(.top, 5).padding(.bottom, 10)
        .transition(.asymmetric(insertion: .scale(scale: 0.6, anchor: .top).combined(with: .opacity), removal: .opacity))
      }
    }
    .clipShape(shape)
    .overlay { Current(phase: phase ?? .asked, light: light).mask { shape.strokeBorder(lineWidth: 1.5) }.opacity(job == nil ? 0 : 1) }
    .background(shape.fill(.black).shadow(color: job == nil ? .clear : light.opacity(0.7), radius: 6))
    .scaleEffect(phase == .done ? 1.04 : 1, anchor: .top).frame(width: 230)
    .padding(.top, cutout.minY - rim).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).ignoresSafeArea().environment(\.colorScheme, .dark)
    .animation(.spring(response: 0.42, dampingFraction: 0.72), value: job)
    .onAppear { isOpen = true }
    .onChange(of: phase) { phase in if let phase { AudioServicesPlaySystemSound([.done: 1407, .failed: 1521][phase] ?? 1519) } }
  }
}

/// The seconds that are left, and then how it went.
private struct Sign: View {
  let job: Job, light: Color

  var body: some View {
    ZStack {
      switch job.phase {
      case .asked, .busy: Current(phase: job.phase, light: light).mask { Circle().strokeBorder(lineWidth: 2.5) }
      case .ready: Countdown(end: job.end).id(job.end)
      case .done, .failed: Image(systemName: job.phase.symbol).font(.system(size: 24, weight: .semibold)).transition(.scale(scale: 0.3).combined(with: .opacity))
      }
    }
    .foregroundStyle(light).frame(width: 27, height: 27)
  }
}

/// Reads the clock for every picture. An animation would not end in time where iOS is set to run them faster or slower.
private struct Countdown: View {
  let end: Date
  @State private var start = Date()

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30)) { now in
      let ring = Circle().inset(by: 1.25), left = max(0, end.timeIntervalSince(now.date))
      ZStack {
        ring.stroke(.white.opacity(0.18), lineWidth: 2.5)
        ring.trim(from: 0, to: left / end.timeIntervalSince(start)).stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        Text("\(Int(left.rounded(.up)))").font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
      }
    }
  }
}
