import Combine
import Foundation
import notify

/// What the antenna is asked to do, and how far it is. It lies in a file: putting one there starts it, taking it away ends it.
struct Job: Codable, Equatable {
  enum Kind: String, Codable { case use, scan, write, lock, format }
  enum Phase: String, Codable { case asked, ready, busy, done, failed }
  var id = UUID(), kind = Kind.use, card: Tag.ID?, isRepeated = false, phase = Phase.asked, note = "", end = Date() + 10
}

/// What the user has chosen: how many seconds a card waits for a reader, how many uses of each card are kept, and whether the middle of the Dynamic Island is lit.
struct Settings: Codable, Equatable { var seconds = 10, uses = 100, showsGap = false }

/// The cards and the job, each in a file. The app, the island and the widgets are processes of their own and tell each other when something changes.
@MainActor final class Store: ObservableObject {
  nonisolated static let id = "io.github.tenoms.inlay", news = id + ".cards"
  #if targetEnvironment(simulator) || os(macOS)
  nonisolated static let folder = URL(fileURLWithPath: "/tmp/Inlay")
  #else
  nonisolated static let folder = URL(fileURLWithPath: "/var/mobile/Library/" + id)
  #endif
  nonisolated static let desk = folder.appendingPathComponent("job.json")
  nonisolated private static let file = folder.appendingPathComponent("tags.json")

  @Published private(set) var tags: [Tag] = []
  @Published var job: Job? { didSet { if job != Self.now { Self.put(job) } } }
  private var token: Int32 = 0

  init() {
    try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    if (try? Data(contentsOf: Self.file)) != nil, Self.saved == nil {  // never write over what this version cannot read
      try? FileManager.default.moveItem(at: Self.file, to: Self.folder.appendingPathComponent("unreadable-\(Int(Date().timeIntervalSince1970)).json"))
    }
    if let old = Self.now, old.end < Date() { Self.put(nil) }  // the phone was switched off in the middle of it
    (tags, job) = (Self.saved ?? [], Self.now)
    notify_register_dispatch(Self.news, &token, .main) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if let tags = Self.saved, tags != self.tags { self.tags = tags }
        if self.job != Self.now { self.job = Self.now }
      }
    }
  }

  nonisolated static var settings: Settings {
    get { read(folder.appendingPathComponent("settings.json")) ?? Settings() }
    set { try? JSONEncoder().encode(newValue).write(to: folder.appendingPathComponent("settings.json"), options: .atomic) }
  }
  nonisolated static var saved: [Tag]? { read(file) }
  nonisolated static var now: Job? { read(desk) }
  nonisolated private static func read<T: Decodable>(_ file: URL) -> T? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

  nonisolated static func put(_ job: Job?) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if let job { try? JSONEncoder().encode(job).write(to: desk, options: .atomic) } else { try? FileManager.default.removeItem(at: desk) }
    notify_post(news)
  }

  subscript(id: Tag.ID?) -> Tag? { tags.first { $0.id == id } }

  func change(_ work: (inout [Tag]) -> Void) {
    var new = Self.saved ?? tags
    work(&new)
    guard new != tags else { return }
    tags = new
    try? JSONEncoder().encode(new).write(to: Self.file, options: .atomic)
    notify_post(Self.news)
  }

  func update(_ id: Tag.ID?, _ work: (inout Tag) -> Void) { change { tags in if let place = tags.firstIndex(where: { $0.id == id }) { work(&tags[place]) } } }
}
