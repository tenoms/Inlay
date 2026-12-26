import SwiftUI

@main enum Main {
  @MainActor static func main() { if CommandLine.arguments.last == "job" { Island.run() } else { CardsApp.main() } }
}

struct CardsApp: App {
  @StateObject private var store = Store()
  @State private var updates: Any?

  var body: some Scene {
    WindowGroup {
      HomeView().environmentObject(store).tint(.brand)
        .onAppear {
          updates = Shelf.follow(store)
          Gap.update()
          DispatchQueue.global().async(execute: Shelf.setUp)
        }
        .onOpenURL { store.load([$0]) }
    }
  }
}

extension Color { static let brand = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(0x35C98C)) : UIColor(Color(0x0A7A50)) }) }

extension Store {
  func load(_ files: [URL]) {
    for file in files {
      let isScoped = file.startAccessingSecurityScopedResource()
      defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
      var found = (try? Data(contentsOf: file)).map(Tag.read) ?? []
      for place in found.indices { found[place].trim() }
      change { tags in tags.insert(contentsOf: found.map { card in tags.contains { $0.id == card.id } ? card.copy : card }, at: 0) }
    }
  }
}

extension Tag {
  /// The same card once more, without its past.
  var copy: Tag {
    var copy = self
    (copy.id, copy.created, copy.uses) = (UUID(), Date(), [])
    return copy
  }
}

extension View {
  func pill(_ color: Color = Color(uiColor: .secondarySystemGroupedBackground), ink: Color = .primary) -> some View {
    font(.headline).frame(maxWidth: .infinity, minHeight: 54).foregroundStyle(ink).background(color, in: Capsule()).contentShape(Capsule())
  }
}

/// A button that can be pressed wherever it can be seen, not only on its words.
struct Pill: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.pill(Color(0x0A7A50), ink: .white)
      .scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
  }
}
