// Draws the app icon with the chip of the cards. Runs on the Mac:
// sdk=$(xcrun --show-sdk-path) && swiftc -parse-as-library -target $(uname -m)-apple-ios16.0-macabi -Fsystem $sdk/System/iOSSupport/System/Library/Frameworks Tools/icon.swift Sources/App/Card.swift Sources/Core/*.swift -o /tmp/icon && /tmp/icon Resources
import SwiftUI

private struct Icon: View {
  private let edge: CGFloat = 140, gap: CGFloat = 84, unit: CGFloat = 27, rim: CGFloat = 28

  var body: some View {
    let place = 512 - edge - gap  // on the middle one of the three turns
    ZStack {
      LinearGradient(colors: [Color(0x12905F), Color(0x054029)], startPoint: .topLeading, endPoint: .bottomTrailing)
      ZStack {
        ForEach(0..<3) { turn in
          RoundedRectangle(cornerRadius: edge + 215).inset(by: edge + CGFloat(turn) * gap).stroke(LinearGradient(colors: [Color(0xF7D88F), Color(0xD39A3C)], startPoint: .top, endPoint: .bottom), lineWidth: 38)
        }
        RoundedRectangle(cornerRadius: 1.9 * unit + rim, style: .continuous).frame(width: 12 * unit + 2 * rim, height: 9 * unit + 2 * rim).offset(y: place).blendMode(.destinationOut)
      }
      .compositingGroup()
      Contacts(metal: .gold, unit: unit).shadow(color: .black.opacity(0.35), radius: 14, y: 10).offset(y: place)
    }
    .frame(width: 1024, height: 1024)
  }
}

@main struct Draw {
  @MainActor static func main() throws {
    let renderer = ImageRenderer(content: Icon()), format = UIGraphicsImageRendererFormat()
    (format.scale, format.opaque, format.preferredRange) = (1, true, .standard)
    for (points, scale) in [(29, 2), (29, 3), (40, 2), (40, 3), (60, 2), (60, 3)] {
      let box = CGRect(x: 0, y: 0, width: points * scale, height: points * scale)
      try UIGraphicsImageRenderer(bounds: box, format: format).pngData { context in
        context.cgContext.interpolationQuality = .high
        renderer.uiImage?.draw(in: box)
      }
      .write(to: URL(fileURLWithPath: "\(CommandLine.arguments[1])/AppIcon\(points)x\(points)@\(scale)x.png"))
    }
  }
}
