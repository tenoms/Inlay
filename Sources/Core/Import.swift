import Foundation

/// Files with cards: our own, those of the original TrollNFC and of Flipper Zero, and bare NDEF messages.
extension Tag {
  static func read(_ data: Data) -> [Tag] {
    if let own = try? JSONDecoder().decode(Tag.self, from: data) { return [own] }
    if let json = try? JSONSerialization.jsonObject(with: data) { return (json as? [[String: Any]] ?? [json as? [String: Any] ?? [:]]).compactMap(Tag.init(original:)) }
    if let flipper = String(data: data, encoding: .utf8).flatMap(Tag.init(flipper:)) { return [flipper] }
    guard let records = Record.decode(data), !records.isEmpty else { return [] }
    var tag = Tag()
    tag.records = records
    return [tag]
  }

  private init?(original json: [String: Any]) {
    guard let uid = Data(hex: json["uid"] as? String ?? ""), !uid.isEmpty, let entries = json["records"] as? [[String: Any]] else { return nil }
    func data(_ value: Any?) -> Data { Data(base64Encoded: value as? String ?? "") ?? Data() }
    let meta = json["rawMetadata"] as? [String: Any] ?? [:], technology: Chip.Technology = [1: .typeA, 2: .typeB, 4: .felica, 16: .iso15693][json["technology"] as? Int ?? 0] ?? .unknown
    func bytes(_ key: String) -> Data? { meta[key].map(data).flatMap { $0.isEmpty ? nil : $0 } }
    self.init(chip: Chip(technology: technology, uid: uid, atqa: bytes("atqa"), sak: bytes("sak")?.first, history: bytes("historicalBytes")))
    name = json["name"] as? String ?? ""
    records = entries.map { Record(format: UInt8($0["typeNameFormat"] as? Int ?? 5), type: data($0["type"]), identifier: data($0["identifier"]), payload: data($0["payload"])) }
    if let date = json["created"] as? Double { created = Date(timeIntervalSinceReferenceDate: date) }
    if json["isNdefCompatible"] as? Bool == true { room = Room(writable: json["isNdefWritable"] as? Bool ?? false, capacity: json["totalBytes"] as? Int ?? 0) }
    if !data(json["image"]).isEmpty { cover = .photo(data(json["image"])) }
  }

  /// Lines of "Key: value".
  private init?(flipper text: String) {
    let pairs = text.split(whereSeparator: \.isNewline).compactMap { line in line.firstIndex(of: ":").map { (String(line[..<$0]), line[line.index(after: $0)...].trimmingCharacters(in: .whitespaces)) } }
    let fields = Dictionary(pairs) { $1 }, kind = fields["Device type"] ?? ""
    func bytes(_ key: String) -> Data? { fields[key].flatMap { Data(hex: $0) } }
    guard fields["Filetype"] == "Flipper NFC device", let uid = bytes("UID"), !uid.isEmpty else { return nil }
    let technology: Chip.Technology = kind.contains("15693") || kind.contains("SLIX") ? .iso15693 : kind.contains("3B") ? .typeB : kind.contains("FeliCa") ? .felica : .typeA
    // The file has ATQA as a number, the air has its low byte first.
    self.init(chip: Chip(technology: technology, uid: uid, atqa: bytes("ATQA").map { Data($0.reversed()) }, sak: bytes("SAK")?.first, version: bytes("Mifare version")))
    let pages = (0..<256).prefix { bytes("Page \($0)")?.count == 4 }.reduce(Data()) { $0 + bytes("Page \($1)")! }
    if !pages.isEmpty { (memory, records, room) = (pages, Self.message(in: pages) ?? [], pages.count > 15 && pages[12] == 0xE1 ? Room(writable: pages[15] & 15 == 0, capacity: Int(pages[14]) * 8) : nil) }
  }

  /// The message in the memory of a Type 2 tag, where every block has a type, a length and a value.
  private static func message(in memory: Data) -> [Record]? {
    var rest = memory.dropFirst(16)
    while let type = rest.number(1), type != 0xFE {
      guard type != 0, let short = rest.number(1), let length = short == 0xFF ? rest.number(2) : short, let value = rest.take(length) else { continue }
      if type == 3 { return Record.decode(value) }
    }
    return nil
  }
}
