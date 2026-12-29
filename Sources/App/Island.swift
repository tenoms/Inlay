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
    let worker = Worker { exit(0) }, view = UIHostingController(rootView: IslandView(store: worker.store))
    view.view.backgroundColor = .clear
    let window = Pane(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 200)), level = 11_000_003.0  // the system has its own island at 10,000,002, and black over the whole cutout at 11,000,002
    (window.rootViewController, window.windowLevel, window.isHidden) = (view, .init(level), false)
    let host = System.type("SBSAccessibilityWindowHostingController", in: "SpringBoardServices", as: WindowHost.Type.self)?.init()
    host?.registerWindow(withContextID: window.value(forKey: "_contextId") as? UInt32 ?? 0, atLevel: level)
    shown = [window, host as Any, worker, Shelf.follow(worker.store)]
    Gap.light()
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
  @objc class func _isSystemWindow() -> Bool { true }
  @objc func _isWindowServerHostingManaged() -> Bool { false }
  @objc func _ignoresHitTest() -> Bool { true }
  @objc func _isSecure() -> Bool { true }
  @objc func _shouldCreateContextAsSecure() -> Bool { true }
}

/// The time runs around the camera. Below the island are the seconds that are left, or how it went, and which card it is, all in the color of the card. It never gets wide enough to cover the clock.
struct IslandView: View {
  @ObservedObject var store: Store
  @State private var isOpen = false
  @State private var last: Job?  // which is still seen while the island closes
  private let cutout = Gap.cutout

  var body: some View {
    let job = isOpen ? store.job : nil, seen = job ?? last, card = store[seen?.card], phase = job?.phase, light = seen?.phase.verdict ?? card?.cover.glow ?? .gold
    let shown = job == nil ? 0.0 : 1, isCut = cutout.height > 0, rim = shown * (isCut ? 8.5 : 2.5)
    let shape = RoundedRectangle(cornerRadius: isCut ? cutout.height / 2 + rim : 22)  // around the same middle as the camera
    VStack(spacing: 0) {
      Color.clear.frame(width: cutout.width + 2 * rim, height: cutout.height + rim).overlay(alignment: .bottom) {
        // The camera is the round hole at the right end. The one for the sensors is 9 points away from it, enough for the ring to be seen all the way around.
        if let seen, isCut { Ring(job: seen, light: light, radius: cutout.height / 2 + 2.8, reach: 116).frame(height: cutout.height).offset(x: (cutout.width - cutout.height) / 2).opacity(shown) }
      }
      if let job {
        let words = job.kind == .use && phase != .failed ? card?.title ?? "" : job.note
        HStack(spacing: 8) {
          Sign(job: job, light: light, isRinged: !isCut)
          Text(words).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true).id(words).transition(.drop)
        }
        .padding(.leading, 16).padding(.trailing, 18).padding(.top, isCut ? 5 : 8).padding(.bottom, 8).transition(.drop)
      }
    }
    .clipShape(shape)
    .overlay { Current(phase: seen?.phase ?? .asked, light: light).mask { shape.strokeBorder(lineWidth: 1.5) }.opacity(shown) }
    .background(shape.fill(.black).shadow(color: light.opacity(0.7 * shown), radius: 6))
    .scaleEffect(phase == .done ? 1.04 : 1, anchor: .top).modifier(Shake(way: seen?.phase == .failed ? 1 : 0)).frame(width: 230)
    .padding(.top, cutout.minY - rim).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).ignoresSafeArea().environment(\.colorScheme, .dark)
    .animation(.spring(response: 0.42, dampingFraction: 0.72), value: job)
    .onAppear { isOpen = true }
    .onChange(of: job) { job in if let job { last = job } }
    .onChange(of: phase) { phase in
      // 1407 is what Apple Pay plays. A silent phone keeps it quiet and still, so there is a tap with it that always comes. iOS drops one that begins while the last still goes on, for 0.1 s.
      if let sounds: [SystemSoundID] = phase.flatMap({ [.done: [1407, 1520], .failed: [1521]][$0] }) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { sounds.forEach(AudioServicesPlaySystemSound) }
      } else if phase != nil { AudioServicesPlaySystemSound(1519) }
    }
  }
}

private extension AnyTransition {
  /// Out of the island, and back into it.
  static let drop = modifier(active: Drop(depth: 1), identity: Drop(depth: 0))
}

private struct Drop: ViewModifier {
  let depth: CGFloat
  func body(content: _ViewModifier_Content<Self>) -> some View {
    content.blur(radius: 6 * depth).scaleEffect(1 - 0.3 * depth, anchor: .top).offset(y: -14 * depth).opacity(1 - depth)
  }
}

private struct Shake: GeometryEffect {
  var way: CGFloat
  var animatableData: CGFloat { get { way } set { way = newValue } }
  func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: 7 * sin(way * .pi * 5) * (1 - way), y: 0)) }
}

/// The seconds that are left, waves while the antenna talks, and then how it went, drawn by hand.
private struct Sign: View {
  let job: Job, light: Color, isRinged: Bool
  @State private var isDrawn = false

  var body: some View {
    ZStack {
      switch job.phase {
      case .asked, .busy:
        TimelineView(.animation(minimumInterval: 0.1)) { now in Image(systemName: "wave.3.right", variableValue: (now.date.timeIntervalSince1970 * 1.6).truncatingRemainder(dividingBy: 1) * 1.3).font(.system(size: 15, weight: .bold)) }.transition(.drop)
      case .ready:
        TimelineView(.animation(minimumInterval: 0.1)) { now in
          let left = Int(max(0, job.end.timeIntervalSince(now.date)).rounded(.up))
          Text(isRinged || left > 9 ? "\(left)" : "\u{2007}\(left)").font(.system(size: isRinged ? 13 : 18, weight: .bold, design: .rounded).monospacedDigit()).fixedSize().contentTransition(.numericText()).animation(.easeOut(duration: 0.3), value: left)
        }
        .transition(.drop)
      case .done, .failed:
        Verdict(isGood: job.phase == .done).trim(from: 0, to: isDrawn ? 1 : 0).stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).frame(width: 15, height: 14)
          .onAppear { withAnimation(.easeOut(duration: 0.35).delay(0.12)) { isDrawn = true } }.onDisappear { isDrawn = false }
      }
      if isRinged { Ring(job: job, light: light, radius: 13.5, reach: 25) }
    }
    .foregroundStyle(light).frame(width: isRinged ? 30 : 24, height: isRinged ? 30 : 21, alignment: isRinged ? .center : .trailing)
  }
}

private struct Verdict: Shape {
  let isGood: Bool
  func path(in space: CGRect) -> Path {
    let lines: [[(CGFloat, CGFloat)]] = isGood ? [[(0, 0.55), (0.36, 0.95), (1, 0.05)]] : [[(0.5, 0), (0.5, 0.6)], [(0.5, 0.98), (0.5, 1)]]
    return Path { path in for line in lines { path.addLines(line.map { CGPoint(x: $0 * space.width, y: $1 * space.height) }) } }
  }
}

/// The time around the camera: light goes around once when it starts, then burns down like a fuse. While the antenna talks it circles, and when all is done it closes. Waves go out from it through the island, one with every second.
/// It reads the clock for every picture. An animation would not end in time where iOS is set to run them faster or slower.
private struct Ring: View {
  let job: Job, light: Color, radius: CGFloat, reach: CGFloat  // how far the waves go
  @State private var born = Date()
  @State private var turn = Date()

  var body: some View {
    TimelineView(.animation) { now in
      Canvas { canvas, _ in
        let middle = CGPoint(x: reach, y: reach), seconds = now.date.timeIntervalSince(turn)
        func arc(_ from: Double, _ to: Double, _ radius: CGFloat) -> Path { Path { $0.addArc(center: middle, radius: radius, startAngle: .degrees(from * 360 - 90), endAngle: .degrees(max(from, to) * 360 - 90), clockwise: false) } }
        func draw(_ from: Double, _ to: Double, _ shading: GraphicsContext.Shading, width: CGFloat = 2.6, blur: CGFloat = 0, cap: CGLineCap = .round) {
          var canvas = canvas
          if blur > 0 { canvas.addFilter(.blur(radius: blur)); canvas.blendMode = .plusLighter }
          canvas.stroke(arc(from, to, radius), with: shading, style: StrokeStyle(lineWidth: width, lineCap: cap))
        }
        /// Light that fades in along the way.
        func tail(_ from: Double, _ to: Double, _ color: Color) {
          let stops = [Gradient.Stop(color: color.opacity(0), location: 0), .init(color: color, location: max(0.001, to - from))]
          draw(from, to, .conicGradient(Gradient(stops: stops), center: middle, angle: .degrees(from * 360 - 90)), cap: .butt)
        }
        func spark(_ place: Double, _ heat: Double = 1) {
          draw(place - 0.02, place + 0.02, .color(light.opacity(heat)), width: 8, blur: 4)
          draw(place - 0.002, place + 0.002, .color(.white.opacity(heat)), width: 3.2)
        }
        func wave(_ way: Double, _ strength: Double) {
          guard way > 0, way < 1, reach > 2 * radius else { return }
          var canvas = canvas
          canvas.addFilter(.blur(radius: 1 + 5 * way))
          canvas.stroke(arc(0, 1, radius + (reach - radius) * Self.ease(way)), with: .color(light.opacity(strength * (1 - way))), lineWidth: 3 + 9 * way)
        }
        draw(0, 1, .color(light.opacity(0.22)), cap: .butt)
        switch job.phase {
        case .asked, .ready:
          let left = max(0, job.end.timeIntervalSince(now.date)), burnt = job.phase == .asked ? 0 : 1 - left / job.end.timeIntervalSince(turn), age = min(1, now.date.timeIntervalSince(born) / 0.9), lit = age * age * (3 - 2 * age)
          if job.phase == .ready, left > 0 { wave(1 - left + left.rounded(.down), left < 3 ? 0.75 : 0.45) }
          let beat = pow(left - left.rounded(.down), 3) * (left < 3 ? 1 : 0.45)  // with every second, and stronger with the last three
          draw(burnt, lit, .color(light.opacity(0.5 + 0.5 * beat)), width: 4, blur: 4)
          draw(burnt, lit, .color(light))
          if lit < 1 { tail(lit - 0.3, lit, .white); spark(lit) } else if left > 0 { spark(burnt, min(1, burnt * 30) * (0.7 + 0.3 * beat)) }
        case .busy:
          let head = seconds / 0.8
          for start in [0, 0.5] { wave((seconds / 0.9 + start).truncatingRemainder(dividingBy: 1), 0.5) }
          tail(head - 0.75, head, light)
          tail(head - 0.25, head, .white)
          spark(head)
        case .done, .failed:
          if job.phase == .done { wave(seconds / 0.7, 1.2); wave((seconds - 0.18) / 0.8, 0.6) }
          let closed = Self.ease(seconds / 0.4), flash = max(0, 1 - max(0, seconds - 0.25) / 0.8)
          draw(0, closed, .color(light.opacity(0.4 + 0.6 * flash)), width: 3 + 4 * flash, blur: 5)
          draw(0, closed, .color(light))
          if closed < 1 { tail(closed - 0.4, closed, .white); spark(closed) }
        }
      }
    }
    .frame(width: 2 * reach, height: 2 * reach).onChange(of: job) { _ in turn = Date() }
    .accessibilityHidden(true)
  }

  private static func ease(_ time: Double) -> Double { 1 - pow(1 - min(1, max(0, time)), 3) }
}
