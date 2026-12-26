import Foundation

/// What went wrong, in words for the user.
struct Trouble: LocalizedError, Equatable {
  let errorDescription: String?
  init(_ text: String.LocalizationValue) { errorDescription = String(localized: text) }
}

/// The NFC chip, through Apple's driver. nfcd has to be out of the way, which keeper.c sees to.
actor Radio {
  enum Event { case tags([NFTag]), near, reader, command(Data), left }

  /// There is one chip, and Apple's callbacks have to find it.
  static let shared = Radio()
  nonisolated let events: AsyncStream<Event>, report: AsyncStream<Event>.Continuation
  private var driver: NFDriverRef!, reader: NFRemoteRef?
  private static let isTaken = DispatchSemaphore(value: 0)

  private init() {
    var report: AsyncStream<Event>.Continuation!
    events = AsyncStream { report = $0 }
    self.report = report
  }

  private func open() throws {
    guard driver == nil else { return }
    var isSupported = true
    for _ in 0..<40 where driver == nil {  // nfcd may still hold it
      driver = NFDriverOpen(nil, &isSupported)
      if driver == nil { usleep(50_000) }
    }
    guard driver != nil else { throw Trouble("NFC 芯片正被占用，请稍后再试") }
    NFDriverPreventReset(driver, true)
    let onTags: @convention(c) (UnsafeRawPointer?, UnsafePointer<NFTag>?, UInt32, UInt32) -> Void = { _, list, count, _ in Radio.shared.report.yield(.tags(Array(UnsafeBufferPointer(start: list, count: Int(count))))) }
    let onReader: @convention(c) (UnsafeRawPointer?, NFRemoteRef?) -> Void = { _, reader in
      nonisolated(unsafe) let reader = reader
      Task { await Radio.shared.meet(reader) }
    }
    let onField: @convention(c) (UnsafeRawPointer?, Bool) -> Void = { _, isOn in if isOn { Radio.shared.report.yield(.near) } }
    NFDriverSetCallback(driver, 1, unsafeBitCast(onField, to: UnsafeRawPointer.self), nil)
    NFDriverSetCallback(driver, 11, unsafeBitCast(onTags, to: UnsafeRawPointer.self), nil)
    NFDriverSetCallback(driver, 6, unsafeBitCast(onReader, to: UnsafeRawPointer.self), nil)
    guard NFDriverLoadStack(driver, 0) == 0 else { throw Trouble("NFC 芯片没有响应") }
    NFDriverSetExpressConfig(driver, 0)
    NFDriverConfigureReaderModeRFForTransitPartner(driver, 0, 3)
    try configure()
    _ = NFDriverConfigureVASPolling(driver, nil, 0)
  }

  private func configure(_ mode: NFMode = NFMode(), _ routing: NFRouting = NFRouting()) throws {
    guard withUnsafePointer(to: mode, { mode in withUnsafePointer(to: routing) { NFDriverSetConfiguration(driver, mode, $0) } }) else { throw Trouble("NFC 芯片没有响应") }
  }

  /// Looks for tags of type A, B, FeliCa and ISO 15693.
  func search() throws {
    try open()
    try configure()
    var every: Int32 = -1, routing = NFRouting()
    _ = NFDriverChangeReaderModeDynamicRFSetting(driver, &every, 1)
    NFDriverSetPollingConfig(driver, 0xF, 0x6FF)
    routing.host = 3
    try configure(NFMode(detectsField: true, polling: 1, express: false, emulation: 0, secureElementReads: false), routing)
  }

  /// Looks for the next one, once this one is gone.
  func searchOn(after tag: NFTag?) async {
    for _ in 0..<300 {
      guard let tag, NFDriverRemoteDevCheckPresence(driver, tag.handle) == 0 else { break }
      try? await Task.sleep(nanoseconds: 200_000_000)
    }
    if let tag { NFDriverRemoteDevDisconnect(driver, tag.handle, 0) }
    _ = NFDriverRestartDiscovery(driver, true)
  }

  // MARK: Being a card

  func pretend(_ chip: Chip) throws {
    try open()
    try configure()
    reader = nil
    let uid = chip.shownUID, bit = (chip.atqa?.first ?? 0) & 0x1F
    var look = NFListenConfig(), routing = NFRouting(), status: UInt64 = 49
    withUnsafeMutableBytes(of: &look.uid) { $0.copyBytes(from: uid) }
    // Speaks ISO 14443-4, and answers within 39 ms. Exactly one of the lower five bits of the ATQA is allowed here.
    (look.technology, look.enabled, look.uidLength, look.sak, look.atqa.0, look.frameWaiting) = (1, true, UInt8(uid.count), 0x20, bit.nonzeroBitCount == 1 ? bit : 2, 7)
    for hardware: UInt64 in 1...3 where status == 49 { status = phLibNfc_Mgt_SetCE_ConfigParams(hardware, &look, { _, _, _ in Radio.isTaken.signal() }, nil) }
    guard status == 13, Self.isTaken.wait(timeout: .now() + 1) == .success else { throw Trouble("NFC 芯片没有响应") }
    (routing.host, routing.everythingToHost) = (2, true)
    // The driver only reports the field of a reader meanwhile when it is set up for express cards. There are none: open() has seen to that.
    try configure(NFMode(detectsField: true, polling: 0, express: true, emulation: 1, secureElementReads: false), routing)
  }

  private func meet(_ reader: NFRemoteRef?) {
    self.reader = reader
    report.yield(.reader)
    listen()
  }

  private func listen() {
    guard let reader else { return }
    NFDriverRemoteDevReceiveAsync(driver, reader) { status, data in
      Radio.shared.report.yield(status == 0 && data != nil ? .command(Data(data!.pointee)) : .left)
      if let data { NFDataRelease(data) }
    }
  }

  func answer(_ data: Data) {
    guard let reader, data.withUnsafeBytes({ NFDriverRemoteDevSend(driver, reader, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }) else {
      report.yield(.left)
      return
    }
    listen()
  }

  // MARK: Reading and writing

  /// Everything a tag tells without a key.
  func read(_ tag: NFTag) throws -> Tag {
    try check(NFDriverRemoteDevConnect(driver, tag.handle))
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
    if card.chip.version == nil {  // a chip that does not know the command falls asleep
      NFDriverRemoteDevDisconnect(driver, tag.handle, 0)
      guard NFDriverRemoteDevConnect(driver, tag.handle) == 0 else { return card }
    }
    // Reads four pages at a time and starts over behind the last one, so the size has to be known.
    guard var memory = send([0x30, 0], to: tag), memory.count == 16 else { return card }
    let pages = card.chip.pages ?? max(16, memory[12] == 0xE1 ? 4 + Int(memory[14]) * 2 : 0)
    while memory.count < pages * 4, let part = send([0x30, UInt8(min(memory.count / 4, pages - 4))], to: tag), part.count == 16 { memory += part.dropFirst(max(0, memory.count + 16 - pages * 4)) }
    card.memory = memory
    return card
  }

  /// Puts records on a tag, formats it before if it has to, and makes sure that they are there.
  func write(_ records: [Record], to tag: NFTag, isFinal: Bool = false) throws {
    try check(NFDriverRemoteDevConnect(driver, tag.handle))
    let message = Record.encode(records)
    var info = try look(tag)
    if info == nil {
      with(Data([0x00, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5])) { _ = NFDriverRemoteDevFormatNdef(driver, tag.handle, $0) }
      info = try? look(tag)
      if info == nil {  // some chips have to be woken up again after it
        NFDriverRemoteDevDisconnect(driver, tag.handle, 0)
        try check(NFDriverRemoteDevConnect(driver, tag.handle))
        info = try look(tag)
      }
    }
    guard let info else { throw Trouble("这张标签无法格式化，可能不支持 NDEF") }
    guard info.writable else { throw Trouble("这张标签是只读的") }
    guard message.count <= info.capacity else { throw Trouble("内容有 \(message.count) 字节，标签只能放 \(Int(info.capacity)) 字节") }
    try check(with(message) { NFDriverRemoteDevWriteNdef(driver, tag.handle, $0) })
    guard let now = try look(tag), try self.message(on: tag, now) == message else { throw Trouble("写入后读回的内容不一致，请重试") }
    guard isFinal else { return }
    try check(NFDriverRemoteDevWriteLockNdef(driver, tag.handle))
    guard try look(tag)?.writable == false else { throw Trouble("标签没有变成只读") }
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
