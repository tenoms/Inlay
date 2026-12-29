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
    Task { for await (job, event) in radio.events { await handle(event, of: job) } }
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
        try await radio.pretend(for: job, card.chip, tag4)
      } else {
        try await radio.search(for: job)
      }
      if store.job == job { invite(job, for: job.kind == .use ? Double(Store.settings.seconds) : 30) }  // and nothing has happened yet
    } catch {
      guard store.job?.id == job.id else { return }
      used = nil
      fail(job, error)
    }
  }

  private func handle(_ event: Radio.Event, of job: Job) async {
    // What a reader has written is kept, even if the card has just been put away.
    if case .answered(let card) = event, let written = card.written, written.map(\.payload) != store[job.card]?.records.map(\.payload) { store.update(job.card) { $0.records = written } }
    guard store.job?.id == job.id else { return }
    switch event {
    case .tags(let tags):
      // One card can be there several times, but only a scan may choose between different ones.
      guard job.kind != .use, var tag = tags.last, job.kind == .scan || Set(tags.map { Chip($0).uid }).count == 1 else { return await radio.searchOn(after: nil) }
      show(job, .busy, String(localized: "请保持不动"), for: 30)
      do {
        tag = try await radio.hold(tags)
        guard store.job?.id == job.id else { return }
        show(job, .done, try await work(job, on: tag), for: job.isRepeated ? 30 : 1.6)
      } catch { fail(job, error) }
      guard let now = store.job, now.id == job.id, job.isRepeated || now.phase == .failed else { return }
      await radio.searchOn(after: tag)
      if job.isRepeated { invite(job, for: 30) }
    case .near: reach(.near)
    case .passed: if reach(.known) { show(job, .done, String(localized: "已刷卡"), for: 1.6) }  // unless it has talked, then this is only its end
    case .reader:
      reach(.known)
      if !tag4.wasRead { show(job, .busy, String(localized: "请保持不动"), for: 30) }
    case .answered(let card):
      tag4 = card
      if tag4.wasRead {
        reach(.read)
        show(job, .done, String(localized: "已刷卡"), for: 1.6)
      }
    case .left: if !tag4.wasRead { invite(job, for: 4) }  // it may come back, but not for long
    }
  }

  /// Gives the words for what was done.
  private func work(_ job: Job, on tag: NFTag) async throws -> String {
    switch job.kind {
    case .use, .scan:
      let found = try await radio.read(tag)
      var card = found.id
      store.change { tags in
        // A card that is here already is brought up to date, unless that would lose what was saved.
        if let place = tags.firstIndex(where: { $0.chip.uid == found.chip.uid && ($0.records.isEmpty || Record.encode($0.records) == Record.encode(found.records)) }) {
          (tags[place].chip, tags[place].room, tags[place].memory) = (found.chip, found.room, found.memory)
          if tags[place].records.isEmpty { tags[place].records = found.records }
          card = tags[place].id
        } else { tags.insert(found, at: 0) }
      }
      if store.job?.id == job.id { store.job?.card = card }
      return String(localized: "已读取")
    case .format:
      try await radio.write([], to: tag)
      return String(localized: "已清空")
    case .write, .lock:
      try await radio.write(store[job.card]?.records ?? [], to: tag, isFinal: job.kind == .lock)
      return job.kind == .lock ? String(localized: "已写入并锁定") : String(localized: "已写入")
    }
  }

  private func invite(_ job: Job, for seconds: Double) {
    let words: [Job.Kind: String.LocalizationValue] = [.use: "贴近读卡器", .scan: "贴近标签", .write: "贴近要写入的标签", .lock: "贴近标签，写入后永久锁定", .format: "贴近要清空的标签"]
    show(job, .ready, String(localized: words[job.kind]!), for: seconds)
  }
  private func fail(_ job: Job, _ error: Error) { show(job, .failed, error.localizedDescription, for: 5) }

  /// When the time is up, the job is over. Nobody has to put a card away. Nothing is shown of a job that made way for another.
  private func show(_ last: Job, _ phase: Job.Phase, _ note: String, for seconds: Double) {
    guard var job = store.job, job.id == last.id else { return }
    (job.phase, job.note, job.end) = (phase, note, Date() + seconds)
    log.notice("\(job.kind.rawValue, privacy: .public) \(phase.rawValue, privacy: .public) \(note, privacy: .public)")
    store.job = job
    after(seconds) { [self] in store.job = nil }
  }

  private func leave() {
    settle()
    after(0.5, quit)  // when the island has closed
  }

  /// Says whether a reader got further than before. That is written down at once: when the phone is locked, iOS ends this process without a word.
  @discardableResult private func reach(_ reach: Tag.Use.Reach) -> Bool {
    guard let last = used?.use.reach.rawValue, last < reach.rawValue else { return false }
    used?.use.reach = reach
    keep()
    return true
  }

  /// Writes down when a card was used, over the oldest ones when there are enough.
  private func keep() {
    guard let used else { return }
    store.update(used.card) { card in card.uses = (card.uses.filter { $0.date != used.use.date } + [used.use]).suffix(Store.settings.uses) }
  }

  /// One that was put away at once was no use.
  private func settle() {
    if let used, used.use.reach == .away, Date().timeIntervalSince(used.use.date) > 3 { keep() }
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
