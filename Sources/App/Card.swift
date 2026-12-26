import SwiftUI

extension Color {
  init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
  static let gold = Color(0xF2C35B)
}

extension Tag.Mask {
  var colors: (base: Color, deep: Color) {
    let (base, deep): (UInt32, UInt32) = switch self {
    case .green: (0x0B6E4A, 0x04402B); case .blue: (0x1550A6, 0x0A2C66); case .black: (0x272A30, 0x101114); case .red: (0xB3261E, 0x6B110C)
    case .purple: (0x5B2A9C, 0x32135C); case .white: (0xF1EFEA, 0xCFCCC4); case .yellow: (0xD9A21B, 0xA87707)
    }
    return (Color(base), Color(deep))
  }
  var ink: Color { self == .white || self == .yellow ? Color(0x1D1B16) : .white }
}

extension Tag.Cover {
  /// The color of the card, bright enough to glow in the dark. Of a photo it is the average.
  var glow: Color {
    var color = UIColor.gray, (hue, saturation, brightness) = (CGFloat(0), CGFloat(0), CGFloat(0))
    switch self {
    case .mask(let mask): color = UIColor(mask.colors.base)
    case .photo(let data):
      var pixel = [UInt8](repeating: 0, count: 4)
      if let image = UIImage(data: data)?.cgImage { CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
      color = UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
    color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
    return Color(hue: hue, saturation: min(saturation, 0.78), brightness: max(brightness, 0.93))
  }
}

extension Job.Phase {
  /// How it went, once it is over.
  var verdict: Color? { [.done: Color(0x4BE08A), .failed: Color(0xFF6259)][self] }
  var symbol: String { [.done: "checkmark.circle.fill", .failed: "exclamationmark.circle.fill"][self] ?? "wave.3.right" }
}

/// Light that runs along the lines it is masked with. When all is done, it stands still.
struct Current: View {
  let phase: Job.Phase
  var light = Color.gold
  @State private var isRunning = false

  var body: some View {
    let color = phase.verdict ?? light
    Color.clear.overlay {
      AngularGradient(colors: phase.verdict != nil ? [color] : [color.opacity(0.12), color.opacity(0.12), color, color.opacity(0.12)], center: .center)
        .aspectRatio(1, contentMode: .fill).scaleEffect(1.5).rotationEffect(.degrees(isRunning ? 360 : 0))
        .animation(.linear(duration: 1.5).repeatForever(autoreverses: false), value: isRunning).onAppear { isRunning = true }
    }
  }
}

/// A circuit board with the antenna of a tag, or a photo. A current runs along the antenna while the card is out.
struct Board: View {
  let cover: Tag.Cover
  var phase: Job.Phase?
  var isPlain = false

  var body: some View {
    GeometryReader { space in
      let unit = isPlain ? 1.6 : space.size.width / 100, light = cover == .mask(.yellow) ? Color(0xF4F1EA) : .gold
      let antenna = ZStack {
        ForEach(0..<(isPlain ? 3 : 4), id: \.self) { turn in
          RoundedRectangle(cornerRadius: (7 - CGFloat(turn) * 1.4) * unit, style: .continuous).inset(by: (4 + CGFloat(turn) * 2) * unit).stroke(lineWidth: 0.8 * unit)
        }
      }
      ZStack {
        switch cover {
        case .mask(let mask): LinearGradient(colors: [mask.colors.base, mask.colors.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .photo(let data):
          Image(uiImage: UIImage(data: data) ?? UIImage()).resizable().scaledToFill().frame(width: space.size.width, height: space.size.height).clipped()
          LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
        }
        antenna.foregroundStyle(ink.opacity(0.13))
        if let phase { Current(phase: phase, light: light).mask { antenna }.shadow(color: phase.verdict ?? .gold, radius: 4).transition(.opacity) }
        if !isPlain {
          Contacts(metal: light, unit: unit).shadow(color: phase == nil ? .black.opacity(0.3) : phase?.verdict ?? light, radius: phase == nil ? unit : 6).position(x: space.size.width / 2, y: space.size.height - 7 * unit)
        }
      }
    }
    .accessibilityHidden(true)
  }

  var ink: Color { if case .mask(let mask) = cover { mask.ink } else { .white } }
}

/// The chip where the antenna ends: a plate of metal with its contacts etched into it.
struct Contacts: View {
  let metal: Color, unit: CGFloat

  var body: some View {
    let plate = RoundedRectangle(cornerRadius: 1.9 * unit, style: .continuous)
    plate.fill(metal)
      .overlay { LinearGradient(colors: [.white.opacity(0.5), .clear, .black.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing).clipShape(plate) }
      .overlay {
        GeometryReader { space in
          let (width, height) = (space.size.width, space.size.height), core = CGRect(x: width * 0.33, y: height * 0.24, width: width * 0.34, height: height * 0.52)
          Path { path in
            path.addRoundedRect(in: core, cornerSize: CGSize(width: unit, height: unit), style: .continuous)
            for y in [height * 0.36, height * 0.64] { path.addLines([CGPoint(x: 0, y: y), CGPoint(x: core.minX, y: y)]); path.addLines([CGPoint(x: core.maxX, y: y), CGPoint(x: width, y: y)]) }
            for (top, bottom) in [(0, core.minY), (core.maxY, height)] { path.addLines([CGPoint(x: width / 2, y: top), CGPoint(x: width / 2, y: bottom)]) }
          }
          .stroke(.black.opacity(0.42), lineWidth: 0.32 * unit)
        }
      }
      .overlay { plate.strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .black.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 0.25 * unit) }
      .frame(width: 12 * unit, height: 9 * unit)
  }
}

/// The card itself. Its name is at the top, so that it can be seen in a stack. While it is out, it says how things are.
struct CardFace: View {
  static let ratio: CGFloat = 1.586, shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
  let tag: Tag
  var job: Job?

  var body: some View {
    let board = Board(cover: tag.cover, phase: job?.phase)
    board.aspectRatio(Self.ratio, contentMode: .fit)
      .overlay {
        VStack(alignment: .leading, spacing: 3) {
          Text(tag.title).font(.title3.weight(.semibold)).padding(.trailing, 36)
          if !tag.name.isEmpty { Text(tag.chip.uid.hex(":")).font(.footnote.monospaced()).opacity(0.75) }
          Spacer()
          if let job, !job.note.isEmpty {
            Label(job.note, systemImage: job.phase.symbol).font(.headline).lineLimit(2).id(job.note).transition(.opacity.combined(with: .move(edge: .bottom)))
          } else {
            HStack(alignment: .lastTextBaseline) {
              Text(tag.chip.model)
              Spacer()
              if let last = tag.uses?.last?.date { Text(last, format: .relative(presentation: .named)) }
            }
            .font(.caption.weight(.medium)).opacity(0.8)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(board.ink).padding(.horizontal, 50).padding(.vertical, 46)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)  // a card does not grow
      }
      .overlay { Sheen() }
      .clipShape(Self.shape).overlay(Self.shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.75)).contentShape(Self.shape)
      .shadow(color: job.map { $0.phase.verdict ?? tag.cover.glow }?.opacity(0.5) ?? .clear, radius: 12)
      .accessibilityElement(children: .combine)
  }
}

/// Light that glides over the card when the phone is tilted. The system moves it, so it costs nothing.
private struct Sheen: UIViewRepresentable {
  func makeUIView(context: Context) -> UIView {
    let view = UIView(), light = UIImageView(image: UIGraphicsImageRenderer(size: CGSize(width: 900, height: 500)).image { context in
      let colors = [UIColor.clear, .white.withAlphaComponent(0.17), .clear, .white.withAlphaComponent(0.07), .clear].map(\.cgColor)
      context.cgContext.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0.36, 0.46, 0.53, 0.58, 0.66])!, start: .zero, end: CGPoint(x: 900, y: 320), options: [])
    })
    let glide = UIInterpolatingMotionEffect(keyPath: "center.x", type: .tiltAlongHorizontalAxis)
    (glide.minimumRelativeValue, glide.maximumRelativeValue, light.center) = (-420, 420, CGPoint(x: 180, y: 110))
    light.addMotionEffect(glide)
    view.addSubview(light)
    view.isUserInteractionEnabled = false
    return view
  }
  func updateUIView(_ view: UIView, context: Context) {}
}
