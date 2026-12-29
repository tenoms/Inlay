import Foundation

/// What went wrong, in words for the user.
struct Trouble: LocalizedError, Equatable {
  let errorDescription: String?
  init(_ text: String.LocalizationValue) { errorDescription = String(localized: text) }
}

/// The NFC chip, through Apple's driver. nfcd has to be out of the way, which keeper.c sees to.
actor Radio {
  enum Event { case tags([NFTag]), near, passed, reader, answered(Type4Tag), left }

  /// There is one chip, and Apple's callbacks have to find it.
  static let shared = Radio()
  /// Each with the job it belongs to: that can be over when the news arrives.
  nonisolated let events: AsyncStream<(Job, Event)>
  private let report: AsyncStream<(Job, Event)>.Continuation
  private var driver: NFDriverRef!, reader: NFRemoteRef?, job = Job(), card = Type4Tag([], isWritable: false)
  private static let isTaken = DispatchSemaphore(value: 0)

  private init() {
    var report: AsyncStream<(Job, Event)>.Continuation!
    events = AsyncStream { report = $0 }
    self.report = report
  }

  private func open() throws {
    guard driver == nil else { return }
    var isSupported = true, options = NFOptions()
    for _ in 0..<40 where driver == nil {  // nfcd may still hold it
      driver = NFDriverOpen(&options, &isSupported)
      if driver == nil { usleep(50_000) }
    }
    guard driver != nil else { throw Trouble("NFC 芯片正被占用，请稍后再试") }
    NFDriverPreventReset(driver, true)
    let onTags: @convention(c) (UnsafeRawPointer?, UnsafePointer<NFTag>?, UInt32, UInt32) -> Void = { _, list, count, _ in
      nonisolated(unsafe) let tags = Array(UnsafeBufferPointer(start: list, count: Int(count)))
      Task { await Radio.shared.tell(.tags(tags)) }
    }
    let onReader: @convention(c) (UnsafeRawPointer?, NFRemoteRef?) -> Void = { _, reader in
      nonisolated(unsafe) let reader = reader
      Task { await Radio.shared.meet(reader) }
    }
    let onField: @convention(c) (UnsafeRawPointer?, Bool) -> Void = { _, isOn in if isOn { Task { await Radio.shared.tell(.near) } } }
    NFDriverSetCallback(driver, 1, unsafeBitCast(onField, to: UnsafeRawPointer.self), nil)
    NFDriverSetCallback(driver, 11, unsafeBitCast(onTags, to: UnsafeRawPointer.self), nil)
    NFDriverSetCallback(driver, 6, unsafeBitCast(onReader, to: UnsafeRawPointer.self), nil)
    // A reader that only wants the UID picks the card and goes away again. The driver has no callback for that, but it says so in its log.
    let onLog: @convention(c) (Int32, UnsafePointer<CChar>?) -> Void = { _, text in if let text, strstr(text, "target lost") != nil { Task { await Radio.shared.tell(.passed) } } }
    NFLogSetLogger(0, unsafeBitCast(onLog, to: UnsafeRawPointer.self))
    guard NFDriverLoadStack(driver, 0) == 0 else { throw Trouble("NFC 芯片没有响应") }
    NFDriverSetExpressConfig(driver, 0)
    NFDriverConfigureReaderModeRFForTransitPartner(driver, 0, 3)
    try configure()
    _ = NFDriverConfigureVASPolling(driver, nil, 0)
  }

  private func tell(_ event: Event) { report.yield((job, event)) }

  private func configure(_ mode: NFMode = NFMode(), _ routing: NFRouting = NFRouting()) throws {
    guard withUnsafePointer(to: mode, { mode in withUnsafePointer(to: routing) { NFDriverSetConfiguration(driver, mode, $0) } }) else { throw Trouble("NFC 芯片没有响应") }
  }

  /// Looks for tags of type A, B, FeliCa and ISO 15693.
  func search(for job: Job) throws {
    (self.job, reader) = (job, nil)
    try open()
    try configure()
    var every: Int32 = -1, routing = NFRouting()
    _ = NFDriverChangeReaderModeDynamicRFSetting(driver, &every, 1)
    NFDriverSetPollingConfig(driver, 0xF, 0x6FF)
    routing.host = 3
    try configure(NFMode(detectsField: true, polling: 1, express: false, emulation: 0, secureElementReads: false), routing)
  }

  /// Looks for the next one, once this one is gone. Not when the chip has something else to do by then.
  func searchOn(after tag: NFTag?) async {
    let now = job.id
    for _ in 0..<300 {
      guard let tag, NFDriverRemoteDevCheckPresence(driver, tag.handle) == 0 else { break }
      try? await Task.sleep(nanoseconds: 200_000_000)
      guard now == job.id else { return }
    }
    if let tag { NFDriverRemoteDevDisconnect(driver, tag.handle, 0) }
    _ = NFDriverRestartDiscovery(driver, true)
  }

  // MARK: Being a card

  func pretend(for job: Job, _ chip: Chip, _ card: Type4Tag) throws {
    (self.job, reader, self.card) = (job, nil, card)
    try open()
    try configure()
    let uid = chip.shownUID
    var look = NFListenConfig(), routing = NFRouting(), status: UInt64 = 49
    withUnsafeMutableBytes(of: &look.uid) { $0.copyBytes(from: uid) }
    // Speaks ISO 14443-4, and answers within 39 ms.
    (look.technology, look.enabled, look.uidLength, look.sak, look.atqa.0, look.timing) = (1, true, UInt8(uid.count), 0x20, 2, 0x70)
    for hardware: UInt64 in 1...3 where status == 49 { status = phLibNfc_Mgt_SetCE_ConfigParams(hardware, &look, { _, _, _ in Radio.isTaken.signal() }, nil) }
    guard status == 13, Self.isTaken.wait(timeout: .now() + 1) == .success else { throw Trouble("NFC 芯片没有响应") }
    (routing.host, routing.everythingToHost) = (2, true)
    // Never with express: the chip then only looks for a field, and a reader finds no card. The field is reported anyway.
    try configure(NFMode(detectsField: true, polling: 0, express: false, emulation: 3, secureElementReads: false), routing)
  }

  private func meet(_ reader: NFRemoteRef?) {
    self.reader = reader
    tell(.reader)
    listen()
  }

  private func listen() {
    guard let reader else { return }
    nonisolated(unsafe) let asking = reader
    NFDriverRemoteDevReceiveAsync(driver, reader) { status, data in
      let command = status == 0 ? data.map { Data($0.pointee) } : nil
      if let data { NFDataRelease(data) }
      Task { await Radio.shared.answer(command, to: asking) }
    }
  }

  /// Answers right here: a reader does not wait until the island is drawn. The one that the last card was held to is not told anything any more.
  private func answer(_ command: Data?, to asking: NFRemoteRef) {
    guard let reader, reader == asking else { return }
    guard let command, card.answer(command).withUnsafeBytes({ NFDriverRemoteDevSend(driver, reader, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }) else {
      tell(.left)
      return
    }
    listen()
    tell(.answered(card))
  }

  // MARK: Reading and writing

  /// Takes hold of a card, by the protocol that has its NDEF side if it speaks several.
  func hold(_ tags: [NFTag]) throws -> NFTag {
    for tag in tags.dropLast() {
      if NFDriverRemoteDevConnect(driver, tag.handle) == 0, (try? look(tag)) != nil { return tag }
      NFDriverRemoteDevDisconnect(driver, tag.handle, 0)
    }
    try check(NFDriverRemoteDevConnect(driver, tags.last!.handle))
    return tags.last!
  }

  /// Some chips have to be woken up again after a format, or after a command they do not know.
  private func wake(_ tag: NFTag) throws {
    NFDriverRemoteDevDisconnect(driver, tag.handle, 0)
    try check(NFDriverRemoteDevConnect(driver, tag.handle))
  }

  private func twice<T>(_ tag: NFTag, _ work: () throws -> T) throws -> T {
    if let result = try? work() { return result }
    try wake(tag)
    return try work()
  }

  /// Everything a tag tells without a key.
  func read(_ tag: NFTag) throws -> Tag {
    var card = Tag(chip: Chip(tag))
    if let info = try look(tag) {
      card.room = .init(writable: info.writable, capacity: Int(info.capacity))
      guard let records = Record.decode(info.used == 0 ? Record.encode([]) : try message(on: tag, info)) else { throw Trouble("标签上的数据不是有效的 NDEF") }
      card.records = records
    }
    // The rest is a bonus: a tag that is taken away now has been read all the same.
    if card.chip.sak == 0x20, let version = send([0x90, 0x60, 0, 0, 0], to: tag), version.suffix(2) == Data([0x91, 0xAF]) { card.chip.version = version.prefix(7) }
    guard card.chip.technology == .typeA, card.chip.sak == 0 else { return card }
    card.chip.version = send([0x60], to: tag).flatMap { $0.count == 8 ? $0 : nil }
    if card.chip.version == nil, (try? wake(tag)) == nil { return card }
    // Reads four pages at a time and starts over behind the last one, so the size has to be known.
    guard var memory = send([0x30, 0], to: tag), memory.count == 16 else { return card }
    let pages = card.chip.pages ?? max(16, memory[12] == 0xE1 ? 4 + Int(memory[14]) * 2 : 0)
    while memory.count < pages * 4, let part = send([0x30, UInt8(min(memory.count / 4, pages - 4))], to: tag), part.count == 16 { memory += part.dropFirst(max(0, memory.count + 16 - pages * 4)) }
    card.memory = memory
    return card
  }

  /// The keys that MIFARE Classic cards are formatted with. Other tags need none.
  private static let keys = ["00A1B2C3D4E5", "A0A1A2A3A4A5", "D3F7D3F7D3F7", "B0B1B2B3B4B5", "000000000000"]

  /// Puts records on a tag, formats it before if it has to, and makes sure that they are there.
  func write(_ records: [Record], to tag: NFTag, isFinal: Bool = false) throws {
    let message = Record.encode(records)
    // Tags that were never formatted fail in many ways, not only with "no NDEF".
    for key in Self.keys where (try? look(tag)) == nil {
      try wake(tag)
      if (try? look(tag)) == nil { with(Data(hex: key)!) { _ = NFDriverRemoteDevFormatNdef(driver, tag.handle, $0) } }
    }
    try twice(tag) {
      let info = try room(on: tag)
      guard info.writable else { throw Trouble("这张标签是只读的") }
      guard message.count <= info.capacity else { throw Trouble("内容有 \(message.count) 字节，标签只能放 \(Int(info.capacity)) 字节") }
      try check(with(message) { NFDriverRemoteDevWriteNdef(driver, tag.handle, $0) })
    }
    guard try twice(tag, { try self.message(on: tag, room(on: tag)) }) == message else { throw Trouble("写入后读回的内容不一致，请重试") }
    guard isFinal else { return }
    try check(NFDriverRemoteDevWriteLockNdef(driver, tag.handle))
    guard try twice(tag, { try room(on: tag) }).writable == false else { throw Trouble("标签没有变成只读") }
  }

  private func room(on tag: NFTag) throws -> NFNdefInfo {
    guard let info = try look(tag) else { throw Trouble("这张标签无法格式化，可能不支持 NDEF") }
    return info
  }

  /// Nil when it is not formatted.
  private func look(_ tag: NFTag) throws -> NFNdefInfo? {
    var info = NFNdefInfo()
    let status = NFDriverRemoteDevCheckNdef(driver, tag.handle, &info)
    if status != 12 { try check(status) }
    return status == 0 && info.readable ? info : nil
  }

  private func message(on tag: NFTag, _ info: NFNdefInfo) throws -> Data {
    guard let buffer = NFDataCreateWithLength(min(Int(info.used), 0x8000)) else { return Data() }  // the most it reads at once
    defer { NFDataRelease(buffer) }
    var length: UInt32 = 0
    try check(NFDriverRemoteDevReadNdef(driver, tag.handle, buffer, &length))
    return Data(buffer.pointee).prefix(Int(length))
  }

  private func send(_ command: [UInt8], to tag: NFTag) -> Data? {
    var answer: UnsafeMutablePointer<NFData>?
    guard with(Data(command), { NFDriverRemoteDeviceIso14443Transceive(driver, tag.handle, $0, &answer, 1) }) == 0, let answer else { return nil }
    defer { NFDataRelease(answer) }
    return Data(answer.pointee)
  }

  @discardableResult private func with<T>(_ data: Data, _ work: (UnsafeMutablePointer<NFData>?) -> T) -> T {
    let box = data.withUnsafeBytes { NFDataCreateWithBytes($0.baseAddress, $0.count) }
    defer { if let box { NFDataRelease(box) } }
    return work(box)
  }

  private func check(_ status: NFStatus) throws { if status != 0 { throw [6, 7, 18, 20, 21].contains(status) ? Trouble("标签移开了，请保持不动") : Trouble("标签没有响应（\(Int(status))）") } }
}

extension Chip {
  init(_ tag: NFTag) {
    func bytes(_ value: some Any, _ count: UInt8) -> Data { withUnsafeBytes(of: value) { Data($0.prefix(Int(count))) } }
    let uid = bytes(tag.uid, tag.uidLength)
    self.init(technology: .unknown, uid: uid)
    switch tag.kind {
    case 1, 4: (technology, atqa, sak, history) = (.typeA, bytes(tag.a.atqa, 2), tag.a.sak, tag.a.historyLength == 0 ? nil : bytes(tag.a.history, tag.a.historyLength))
    case 2: (technology, self.uid, extra) = (.typeB, uid.prefix(4), Data(uid.dropFirst(4)))  // the identifier is the first four of the twelve bytes it sends
    case 3: (technology, self.uid, extra) = (.felica, uid.prefix(8), bytes(tag.felica.pmm, 8) + bytes(tag.felica.system, 2))
    case 5: (technology, self.uid, extra) = (.iso15693, uid.last == 0xE0 ? Data(uid.reversed()) : uid, Data([tag.iso15693.dsfid, tag.iso15693.afi]))
    default: technology = [6: .topaz, 7: .barcode][tag.kind] ?? .unknown
    }
  }
}

extension Data { fileprivate init(_ data: NFData) { self = data.bytes.map { Data(bytes: $0, count: data.length) } ?? Data() } }
