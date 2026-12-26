import Foundation

/// A card in the collection: what was read from a real tag, or made up here.
struct Tag: Codable, Hashable, Identifiable {
  enum Cover: Codable, Hashable { case mask(Mask), photo(Data) }
  /// Colors a circuit board comes in.
  enum Mask: String, Codable, CaseIterable { case green, blue, black, red, purple, white, yellow }
  /// The NDEF side of the chip when it was last seen.
  struct Room: Codable, Hashable { var writable: Bool, capacity: Int }
  /// A time it was held out, and how far a reader got: into its field, to the UID, or to the content.
  struct Use: Codable, Hashable {
    enum Reach: Int, Codable { case away, near, known, read }
    var date = Date(), reach = Reach.away
  }

  var id = UUID()
  /// Empty shows the UID instead.
  var name = ""
  var chip: Chip
  var room: Room?
  var records: [Record] = []
  /// All that could be read of the chip without a key.
  var memory: Data?
  var cover: Cover
  var created = Date()
  /// When it was used, the last one at the end.
  var uses: [Use]?

  init(chip: Chip) { (self.chip, cover) = (chip, .mask(Mask.allCases[Int(chip.uid.last ?? 0) % Mask.allCases.count])) }

  /// A made-up card. A UID that starts with 08 counts as random, so it never pretends to be a real one.
  init() { self.init(chip: Chip(uid: [0x08] + Data((0..<3).map { _ in .random(in: 0...255) }), atqa: Data([4, 0]), sak: 0x20)) }

  var title: String { name.isEmpty ? chip.uid.hex(":") : name }
  /// A card has room for a name of ten characters.
  mutating func trim() { name = String(name.prefix(10)) }
  var used: Int { Record.encode(records).count }
  func matches(_ query: String) -> Bool { query.isEmpty || "\(title) \(chip.uid.hex(":")) \(chip.uid.hex()) \(chip.model)".localizedCaseInsensitiveContains(query) }
}

extension [Tag] {
  /// The cards for this moment first: those used most around this time of day, then the ones used last.
  func likely(at time: Date = Date()) -> [Tag] {
    func rank(_ tag: Tag) -> (Int, Date) {
      let times = (tag.uses ?? []).map { time.timeIntervalSince($0.date) }.filter { $0 < 30 * 86400 && abs($0.remainder(dividingBy: 86400)) < 5400 }.count
      return (times < 3 ? 0 : times, tag.uses?.last?.date ?? .distantPast)
    }
    return sorted { rank($0) > rank($1) }
  }
}

/// What is known about the chip in a tag.
struct Chip: Codable, Hashable {
  enum Technology: String, Codable { case typeA, typeB, felica, iso15693, topaz, barcode, unknown }

  var technology = Technology.typeA
  var uid: Data
  var atqa: Data?
  var sak: UInt8?
  /// Historical bytes of the answer to select.
  var history: Data?
  /// What the chip says about itself: GET_VERSION of NTAG, Ultralight and DESFire.
  var version: Data?
  /// FeliCa's PMm and system code, or DSFID and AFI of ISO 15693.
  var extra: Data?

  var standard: String {
    [.typeA: "ISO 14443-A", .typeB: "ISO 14443-B", .felica: "FeliCa", .iso15693: "ISO 15693", .topaz: "Topaz", .barcode: "NFC Barcode"][technology] ?? "NFC"
  }
  /// What GET_VERSION answers after its first two bytes, and how many pages the chip has.
  private var type2: (name: String, pages: Int)? {
    [
      "040101000B": ("NTAG210", 20), "040101000E": ("NTAG212", 41), "040201000F": ("NTAG213", 45), "0402010011": ("NTAG215", 135), "0402010013": ("NTAG216", 231),
      "040401000F": ("NTAG213F", 45), "0404010013": ("NTAG216F", 231), "0405020113": ("NTAG I2C 1K", 226), "0405020115": ("NTAG I2C 2K", 256),
      "0405020213": ("NTAG I2C plus 1K", 226), "0405020215": ("NTAG I2C plus 2K", 226), "030101000B": ("MIFARE Ultralight EV1", 20), "030201000B": ("MIFARE Ultralight EV1", 20),
      "030101000E": ("MIFARE Ultralight EV1", 41), "030201000E": ("MIFARE Ultralight EV1", 41),
    ][version?.prefix(7).suffix(5).hex() ?? ""]
  }
  var pages: Int? { type2?.pages }

  var model: String {
    if let type2 { return type2.name }
    if technology == .iso15693, uid.prefix(3).hex() == "E00401" { return "ICODE SLIX" }
    guard technology == .typeA, let sak else { return standard }
    if sak == 0x20, let version, version.count >= 4, version.first == 4 {
      if version[1] & 15 == 1 { return "MIFARE DESFire " + ([1: "EV1", 0x12: "EV2", 0x33: "EV3"][version[3]] ?? "") }
      if version[1] & 15 == 4 { return "NTAG 4xx DNA" }
    }
    return [0: "MIFARE Ultralight / NTAG", 8: "MIFARE Classic 1K", 0x88: "MIFARE Classic 1K", 9: "MIFARE Mini", 0x18: "MIFARE Classic 4K", 0x10: "MIFARE Plus", 0x11: "MIFARE Plus",
            0x28: "JCOP + MIFARE Classic", 0x38: "JCOP + MIFARE Classic"][sak] ?? standard
  }

  /// Only the longer identifiers carry the maker (ISO 14443-3 §6.5.4). The register is that of ISO 7816-6, from 1 on.
  var maker: String? {
    let register = "Motorola,STMicroelectronics,Hitachi,NXP,Infineon,Cylink,Texas Instruments,Fujitsu,Matsushita,NEC,Oki,Toshiba,Mitsubishi,Samsung,Hynix,LG,Emosyn-EM,INSIDE,ORGA,Sharp,Atmel,"
      + "EM Microelectronic,KSW Microtec,ZMD,Xicor,Sony,Malaysia Microelectronic,Emosyn,Shanghai Fudan,Magellan,Melexis,Renesas,TAGSYS,Transcore,Shanghai Belling,Masktech,Innovision"
    let code: UInt8? = technology == .typeA && uid.count >= 7 ? uid.first : technology == .iso15693 && uid.count == 8 ? uid[1] : technology == .felica ? 26 : nil
    return code.flatMap { code in register.split(separator: ",").enumerated().first { $0.offset + 1 == code }.map { String($0.element) } }
  }

  /// A reader sees this UID. The phone can only answer with 4, 7 or 10 bytes, so others get one derived from theirs, always the same.
  var shownUID: Data { [4, 7, 10].contains(uid.count) ? uid : [0x08] + uid.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1) }.bytes(3) }
}
