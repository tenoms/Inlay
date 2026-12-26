import Combine
import Foundation
import os

private let log = Logger(subsystem: Store.id, category: "job")

/// Does the job that lies on the desk, and writes there how far it is. The island and the app show it.
@MainActor final class Worker {
  let store = Store()
  private let radio = Radio.shared, quit: () -> Void
  private var tag4 = Type4Tag([], isWritable: false), used: (card: Tag.ID, use: Tag.Use)?, clock: Task<Void, Never>?, watch: AnyCancellable?

  init(quit: @escaping () -> Void) {
    self.quit = quit
    watch = store.$job.receive(on: DispatchQueue.main).sink { [unowned self] _ in
      switch store.job?.phase {
      case .asked: Task { await begin() }
      case nil: leave()
      default: break
      }
    }
    Task { for await event in radio.events { await handle(event) } }
  }

  private func begin() async {
    guard let job = store.job else { return }
    clock?.cancel()
    if used?.card != job.card { settle() }
    do {
      if job.kind == .use {
        guard let card = store[job.card] else { throw Trouble("这张卡已经不在了") }
        guard card.used <= Type4Tag.limit else { throw Trouble("内容有 \(card.used) 字节，标签只能放 \(Type4Tag.limit) 字节") }
        tag4 = Type4Tag(card.records, isWritable: card.room?.writable == true)
        used = used ?? (card.id, Tag.Use())
        try await radio.pretend(card.chip)
      } else {
        try await radio.search()
      }
      if store.job == job { invite(for: job.kind == .use ? Double(Store.settings.seconds) : 30) }  // and not something else by now
    } catch {
      used = nil
      fail(error)
    }
  }

  private func handle(_ event: Radio.Event) async {
    guard let job = store.job else { return }
    switch event {
    case .tags(let tags):
      guard job.kind != .use, tags.count == 1 else { return await radio.searchOn(after: nil) }
      show(.busy, String(localized: "请保持不动"), for: 30)
      do { show(.done, try await work(job, on: tags[0]), for: job.isRepeated ? 30 : 1.6) } catch { fail(error) }
      guard job.isRepeated || store.job?.phase == .failed else { return }
      await radio.searchOn(after: tags[0])
      if job.isRepeated { invite(for: 30) }
    case .near: if used?.use.reach == .away { used?.use.reach = .near }
    case .reader:
      used?.use.reach = .known
      if !tag4.wasRead { show(.busy, String(localized: "请保持不动"), for: 30) }
    case .command(let command):
      await radio.answer(tag4.answer(command))
      if tag4.wasRead { show(.done, String(localized: "已刷卡"), for: 1.6) }
      if let written = tag4.written, written.map(\.payload) != store[job.card]?.records.map(\.payload) { store.update(job.card) { $0.records = written } }
    case .left: if job.kind == .use, !tag4.wasRead { invite(for: 4) }  // it may come back, but not for long
    }
  }

  /// Gives the words for what was done.
  private func work(_ job: Job, on tag: NFTag) async throws -> String {
    switch job.kind {
    case .use, .scan:
      let found = try await radio.read(tag)
      store.change { tags in
        // A card that is here already is brought up to date, unless that would lose what was saved.
        if let place = tags.firstIndex(where: { $0.chip.uid == found.chip.uid && ($0.records.isEmpty || Record.encode($0.records) == Record.encode(found.records)) }) {
          (tags[place].chip, tags[place].room, tags[place].memory) = (found.chip, found.room, found.memory)
          if tags[place].records.isEmpty { tags[place].records = found.records }
          store.job?.card = tags[place].id
        } else {
          tags.insert(found, at: 0)
          store.job?.card = found.id
        }
      }
      return String(localized: "已读取")
    case .format:
      try await radio.write([], to: tag)
      return String(localized: "已清空")
    case .write, .lock:
      try await radio.write(store[job.card]?.records ?? [], to: tag, isFinal: job.kind == .lock)
      return job.kind == .lock ? String(localized: "已写入并锁定") : String(localized: "已写入")
    }
  }

  private func invite(for seconds: Double) {
    let words: [Job.Kind: String.LocalizationValue] = [.use: "贴近读卡器", .scan: "贴近标签", .write: "贴近要写入的标签", .lock: "贴近标签，写入后永久锁定", .format: "贴近要清空的标签"]
    if let kind = store.job?.kind { show(.ready, String(localized: words[kind]!), for: seconds) }
  }
  private func fail(_ error: Error) { show(.failed, error.localizedDescription, for: 5) }

  /// When the time is up, the job is over. Nobody has to put a card away.
  private func show(_ phase: Job.Phase, _ note: String, for seconds: Double) {
    guard var job = store.job else { return }
    (job.phase, job.note, job.end) = (phase, note, Date() + seconds)
    log.notice("\(job.kind.rawValue, privacy: .public) \(phase.rawValue, privacy: .public) \(note, privacy: .public)")
    store.job = job
    after(seconds) { [self] in store.job = nil }
  }

  private func leave() {
    settle()
    after(0.5, quit)  // when the island has closed
  }

  /// Writes down when a card was used, over the oldest ones when there are enough. One that was put away at once was none.
  private func settle() {
    if tag4.wasRead { used?.use.reach = .read }
    if let used, used.use.reach != .away || Date().timeIntervalSince(used.use.date) > 3 { store.update(used.card) { $0.uses = ($0.uses + [used.use]).suffix(Store.settings.uses) } }
    used = nil
  }

  private func after(_ seconds: Double, _ work: @escaping () -> Void) {
    clock?.cancel()
    clock = Task {
      try? await Task.sleep(for: .seconds(seconds), tolerance: .zero)  // or the 0 would stay for a while
      if !Task.isCancelled { work() }
    }
  }
}
