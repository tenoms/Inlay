import AppIntents

/// None of it opens the app.
struct UseCard: AppIntent {
  static let title: LocalizedStringResource = "使用卡片"
  static let description = IntentDescription("卡片在灵动岛上亮起，贴近读卡器即可。不选卡片，就用这个时间常用的那张。再运行一次就结束。")
  @Parameter(title: "卡片") var card: CardEntity?

  @MainActor func perform() async throws -> some IntentResult {
    if let id = card?.id ?? Store.saved?.likely().first?.id { Job(card: id).toggle() }
    return .result()
  }
}

struct ScanTag: AppIntent {
  static let title: LocalizedStringResource = "扫描标签"

  @MainActor func perform() async throws -> some IntentResult {
    Job(kind: .scan).ask()
    return .result()
  }
}

struct CardEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "卡片"
  static let defaultQuery = CardQuery()
  let id: UUID
  let title: String
  var displayRepresentation: DisplayRepresentation { .init(title: "\(title)") }
}

struct CardQuery: EntityQuery {
  func entities(for ids: [UUID]) async throws -> [CardEntity] { try await suggestedEntities().filter { ids.contains($0.id) } }
  func suggestedEntities() async throws -> [CardEntity] { (Store.saved ?? []).map { CardEntity(id: $0.id, title: $0.title) } }
}

struct CardShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: UseCard(), phrases: ["用\(.applicationName)刷卡"], shortTitle: "使用卡片", systemImageName: "wave.3.right")
    AppShortcut(intent: ScanTag(), phrases: ["用\(.applicationName)扫描标签"], shortTitle: "扫描标签", systemImageName: "viewfinder")
  }
}
