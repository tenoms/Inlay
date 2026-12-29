import Foundation

var failures = 0, checks = 0
func check(_ isRight: Bool, _ what: String, line: Int = #line) {
  checks += 1
  if !isRight { failures += 1; print("✗ \(what) (line \(line))") }
}
func bytes(_ hex: String) -> Data { Data(hex: hex)! }
func plain(_ records: [Record]?) -> [[Data]]? { records?.map { [Data([$0.format]), $0.type, $0.identifier, $0.payload] } }

// NDEF
let link = Record(.link("https://www.example.com")), text = Record(.text(String(repeating: "长", count: 300)))
check(Record.encode([link]) == bytes("D1 01 0C 55 02 6578616D706C652E636F6D"), "a link as in the standard")
check(Record.decode(bytes("D1 01 0C 55 02 6578616D706C652E636F6D 00 00 FE"))?.first?.content == link.content, "padding is ignored")
check(Record.encode([]) == bytes("D00000") && Record.decode(bytes("D00000")) == [], "an empty message")
let many = [link, text, Record(format: 4, type: Data("a.com:pkg".utf8), identifier: Data("id".utf8), payload: Data(count: 70000))]
check(plain(Record.decode(Record.encode(many))) == plain(many), "a round trip")
check(Record.decode(bytes("B1 01 02 54 02 65  36 00 01 6E  56 00 02 48 69"))?.first?.content == .text("Hi"), "a message in chunks")
for broken in ["", "D1", "D1 01", "D1 01 05 55 00", "D7 00 00", "91 01 01 55 00", "56 00 01 00", "C1 01 FF FF FF FF 55"] { check(Record.decode(bytes(broken)) == nil, "refuses \(broken)") }
for content: Content in [.link("tel:+86138"), .link(""), .text("多行\n文本"), .wifi(name: "家 Wi-Fi", password: "p@ss;word"), .wifi(name: "咖啡馆", password: "")] { check(Record(content).content == content, "\(content)") }
for _ in 0..<20000 {  // whatever comes from the air must never crash
  let noise = Data((0..<Int.random(in: 0...64)).map { _ in .random(in: 0...255) })
  _ = Record.decode(noise)?.map(\.content)
  _ = Tag.read(noise)
}

// Being a tag
let message = Record.encode([link, text]), ok = bytes("9000")
var card = Type4Tag([link, text], isWritable: false), pad = Type4Tag([], isWritable: true)
check(card.answer(bytes("00A4000C02E103")) == bytes("6986"), "nothing before the application is selected")
check(card.answer(bytes("00A4040007D276000085010100")) == ok && card.answer(bytes("00A4000C02E103")) == ok && card.answer(bytes("00B000000F")).hex().hasPrefix("000F20005400FF0406E104"), "says what it can do")
check(card.answer(bytes("00A4000C02E104")) == ok && card.answer(bytes("00B0000002")) == message.count.bytes(2) + ok && !card.wasRead, "how long it is")
var got = Data()
while got.count < message.count { got += card.answer([0, 0xB0] + (got.count + 2).bytes(2) + [59]).dropLast(2) }
check(got == message && card.wasRead, "all of it in parts")
check(card.answer(bytes("00D60000020000")) == bytes("6986") && card.answer(bytes("00B07FFF01")) == bytes("6B00") && card.answer(bytes("00")) == bytes("6700") && card.answer(bytes("00CA0000")) == bytes("6D00"), "what it refuses")
_ = [bytes("00A4040007D276000085010100"), bytes("00A4000C02E104"), bytes("00D60000020000")].map { pad.answer($0) }
for start in stride(from: 0, to: message.count, by: 200) { let part = message.dropFirst(start).prefix(200); check(pad.answer([0, 0xD6] + (start + 2).bytes(2) + part.count.bytes(1) + part) == ok, "takes a part") }
check(pad.written == nil && pad.answer(bytes("00D6000002") + message.count.bytes(2)) == ok && plain(pad.written) == plain([link, text]), "valid once it has its length")
for _ in 0..<20000 { _ = pad.answer([0, [0xA4, 0xB0, 0xD6].randomElement()!] + Data((0..<Int.random(in: 0...12)).map { _ in [0, 1, 2, 0x7F, 0xE1, 4, 3, 0xFF].randomElement()! })) }

// Files and chips
var own = Tag(chip: Chip(uid: bytes("04A1B2C3D4E5F6"), atqa: bytes("4400"), sak: 0, version: bytes("0004040201001103")))
(own.name, own.records) = ("门口", many)
check(Tag.read(try! JSONEncoder().encode(own)) == [own] && own.chip.model == "NTAG215" && own.chip.maker == "NXP", "a file of our own")
let theirs = Tag.read(Data(#"[{"uid":"08112233","name":"原版","technology":1,"rawMetadata":{"atqa":"BAA=","sak":"CA==","historicalBytes":"","type":9},"isNdefCompatible":true,"records":[{"typeNameFormat":1,"type":"VQ==","identifier":"","payload":"BGEuY24="}]}]"#.utf8))
check(theirs.first?.name == "原版" && theirs.first?.records.first?.content == .link("https://a.cn") && theirs.first?.chip.model == "MIFARE Classic 1K" && theirs.first?.chip.atqa == bytes("0400"), "a file of the original app")
let pages = ["04A1B28F", "C3D4E5F6", "00480000", "E1101200", "0308D101", "04550461", "2E63FE00"].enumerated().map { "Page \($0.offset): \($0.element)" }.joined(separator: "\n")
let zero = Tag.read(Data("Filetype: Flipper NFC device\nDevice type: NTAG/Ultralight\nUID: 04 A1 B2 C3 D4 E5 F6\nATQA: 00 44\nSAK: 00\n\(pages)".utf8)).first
check(zero?.chip.atqa == bytes("4400"), "a file of Flipper Zero")
check(Tag.read(Data("hello".utf8)).isEmpty, "something else")
let now = Date(), habit = (1...3).map { Tag.Use(date: now - Double($0) * 86400) }
check([Tag](arrayLiteral: own, { var tag = Tag(); tag.uses = [Tag.Use(date: now - 40000)]; return tag }(), { var tag = Tag(); (tag.name, tag.uses) = ("习惯", habit); return tag }()).likely(at: now).first?.name == "习惯", "the card of this time of day")

// The jobs, with a made-up chip
@MainActor func jobs() async {
  let store = Store(), driver = Rehearsal.shared
  var isOver = false
  store.change { $0 = [own] }
  Store.settings = Settings(uses: 2)
  let worker = Worker { isOver = true }
  func reach(_ phase: Job.Phase?, _ what: String, within seconds: Double = 3) async {
    let end = Date() + seconds
    while store.job?.phase != phase, Date() < end { try? await Task.sleep(nanoseconds: 20_000_000) }
    check(store.job?.phase == phase, "\(what): \(store.job.map { "\($0.phase) \($0.note)" } ?? "over")")
  }
  func ask(_ job: Job) async { Store.put(job); await reach(.ready, "\(job.kind) begins") }

  Store.put(Job(card: own.id))
  await reach(.failed, "too much to be a tag")
  store.update(own.id) { $0.records = [link] }
  await ask(Job(card: own.id))
  check(driver.shownUID == own.chip.uid && driver.mode.emulation == 3, "shows the UID")
  driver.readAll()
  await reach(.done, "a reader has read it")
  await reach(nil, "puts itself away")
  check(store[own.id]?.uses.map(\.reach) == [.read], "the use is written down")
  await ask(Job(card: own.id))
  Job(card: own.id).toggle()
  await reach(nil, "the same tap once more ends it")
  try? await Task.sleep(nanoseconds: 900_000_000)
  check(isOver && store[own.id]?.uses.count == 1, "stopping at once is no use")
  for kind in [Job.Kind.write, .lock, .format] {
    await ask(Job(kind: kind, card: own.id))
    Job(card: own.id).toggle()
    await reach(nil, "a tap on the card ends \(kind)")
  }

  for reach: Tag.Use.Reach in [.near, .known] {
    await ask(Job(card: own.id))
    if reach == .near { driver.come() } else { driver.talk([]) { _ in } }
    try? await Task.sleep(nanoseconds: 200_000_000)
    check(Store.saved?.first?.uses.last?.reach == reach, "a reader came \(reach), and that is kept before the job is over")
    store.job = nil
    try? await Task.sleep(nanoseconds: 100_000_000)
  }
  check(store[own.id]?.uses.map(\.reach) == [.near, .known], "the oldest use makes way")
  await ask(Job(card: own.id))
  driver.pass()
  await reach(.done, "a reader that only wants the UID has it", within: 0.5)
  driver.pass()
  check(Store.saved?.first?.uses.map(\.reach) == [.known, .known], "which is kept at once, as one use")
  await reach(nil, "and puts the card away, however often it looks")
  Store.settings = Settings()

  isOver = false
  await ask(Job(card: own.id))
  store.job = nil
  try? await Task.sleep(nanoseconds: 200_000_000)
  await ask(Job(card: own.id))
  try? await Task.sleep(nanoseconds: 600_000_000)
  check(!isOver && store.job?.phase == .ready, "a job that comes while the last one is ending is done")
  store.job = nil

  driver.message = Record.encode([link])
  await ask(Job(kind: .scan))
  driver.findTag()
  await reach(.done, "scans")
  check(store.tags.count == 2 && store.job?.card == store.tags[0].id && store.tags[0].records.first?.content == link.content && store.tags[0].chip.model == "NTAG213", "a new card is there")
  store.update(own.id) { $0.records = [text] }
  await ask(Job(kind: .write, card: own.id))
  driver.findTag()
  await reach(.failed, "too much for the tag")
  store.update(own.id) { $0.records = [link] }
  for (status, key, protocols) in [(12, "00A1B2C3D4E5", 1), (1, "D3F7D3F7D3F7", 1), (6, "000000000000", 2)] as [(NFStatus, String, UInt)] {
    (driver.message, driver.isFormatted, driver.blankStatus, driver.key, driver.protocols) = (Data(), false, status, bytes(key), protocols)
    await ask(Job(kind: .write, card: own.id))
    driver.findTag()
    await reach(.done, "formats a tag that says \(status) and speaks \(protocols) protocols")
    check(driver.message == Record.encode([link]), "it is on the tag")
  }
  driver.message = Data()
  await ask(Job(kind: .lock, card: own.id))
  driver.findTag()
  await reach(.done, "writes and locks")
  check(driver.message == Record.encode([link]) && driver.isLocked, "it is on the tag for good")
  await ask(Job(kind: .format))
  driver.findTag()
  await reach(.failed, "a locked tag stays as it is")
  Store.put(Job(card: UUID()))
  await reach(.failed, "a card that is gone")

  // Something else is wanted before the last job has come to its end.
  var other = Tag()
  (other.records, other.room) = ([text], .init(writable: true, capacity: 8000))
  store.change { $0 = [own, other] }
  store.update(own.id) { ($0.records, $0.room) = ([link], .init(writable: true, capacity: 8000)) }
  driver.stays = true
  func isOut(_ card: Tag, _ what: String) async {
    await reach(.ready, what)
    try? await Task.sleep(nanoseconds: 500_000_000)
    let left = store.job?.end.timeIntervalSinceNow ?? 0
    check(store.job?.phase == .ready && store.job?.card == card.id && driver.mode.emulation == 3 && (8...10).contains(left), "\(what), with all its time: \(left) \(store.job?.note ?? "")")
    store.job = nil
  }
  await ask(Job(card: own.id))
  driver.talk([bytes("00A4040007D276000085010100")]) { _ in }
  await reach(.busy, "a reader is there")
  Store.put(Job(card: other.id))
  await isOut(other, "another card while a reader is there")

  await ask(Job(card: own.id))
  driver.talk(["00A4040007D276000085010100", "00A4000C02E104", "00D6000005" + "0003D00000"].map(bytes)) { _ in }
  usleep(600_000)  // the island is being drawn, and nothing else gets its turn
  Store.put(Job(card: other.id))
  await isOut(other, "another card right after a reader has written")
  check(plain(store[other.id]?.records) == plain([text]) && store[own.id]?.records.isEmpty == true, "what was written is on the card it was written to")

  (driver.message, driver.isFormatted, driver.isLocked, driver.isSlow) = (Record.encode([text]), true, false, true)
  await ask(Job(kind: .scan))
  driver.findTag()
  await reach(.busy, "reads a slow tag")
  Store.put(Job(card: own.id))
  await isOut(own, "a card while a tag is read")

  driver.isSlow = false
  await ask(Job(kind: .scan, isRepeated: true))
  driver.findTag()
  await reach(.done, "scans one of many")
  Store.put(Job(card: own.id))
  await isOut(own, "a card while a tag still lies there")
  driver.stays = false
  store.job = nil
  _ = worker
}
await jobs()

print(failures == 0 ? "✓ \(checks) checks" : "✗ \(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
