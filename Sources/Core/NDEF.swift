import Foundation

/// One NDEF record, as it is on the tag. `format` is the type name format: 1 well known, 2 MIME type, 3 link, 4 external type.
struct Record: Codable, Hashable, Identifiable {
  var id = UUID(), format: UInt8 = 1, type = Data(), identifier = Data(), payload = Data()

  static func encode(_ records: [Record]) -> Data {
    guard !records.isEmpty else { return Data([0xD0, 0, 0]) }
    return records.enumerated().reduce(into: Data()) { out, item in
      let (index, record) = item, isShort = record.payload.count < 256, hasID = !record.identifier.isEmpty
      out.append(record.format | (index == 0 ? 0x80 : 0) | (index == records.count - 1 ? 0x40 : 0) | (isShort ? 0x10 : 0) | (hasID ? 8 : 0))
      out += record.type.count.bytes(1) + record.payload.count.bytes(isShort ? 1 : 4) + (hasID ? record.identifier.count.bytes(1) : Data())
      out += record.type + record.identifier + record.payload
    }
  }

  /// Nil when it is no message. What follows the last record is ignored, because tags are often padded.
  static func decode(_ data: Data) -> [Record]? {
    var data = data, records: [Record] = [], isOpen = false
    while let head = data.number(1) {
      guard let typeLength = data.number(1), let length = data.number(head & 0x10 != 0 ? 1 : 4), let idLength = data.number(head & 8 != 0 ? 1 : 0),
        let type = data.take(typeLength), let id = data.take(idLength), let payload = data.take(length), head & 7 != 7, (head & 7 == 6) == isOpen else { return nil }
      if isOpen { records[records.count - 1].payload += payload } else { records.append(Record(format: UInt8(head & 7), type: type, identifier: id, payload: payload)) }
      isOpen = head & 0x20 != 0
      if head & 0x40 != 0 { return isOpen ? nil : records.filter { $0.format != 0 } }
    }
    return nil
  }
}

/// What a record says. Setting it back changes nothing, and what has no words here stays `other`.
enum Content: Hashable { case link(String), text(String), wifi(name: String, password: String), contact(String), other(String) }

extension Record {
  /// The abbreviations a link can start with (URI RTD §3.2.2). The place in the list is the code.
  private static let prefixes = [""] + """
    http://www. https://www. http:// https:// tel: mailto: ftp://anonymous:anonymous@ ftp://ftp. ftps:// sftp:// smb:// nfs:// ftp:// dav:// news: telnet:// imap: rtsp:// urn: \
    pop: sip: sips: tftp: btspp:// btl2cap:// btgoep:// tcpobex:// irdaobex:// file:// urn:epc:id: urn:epc:tag: urn:epc:pat: urn:epc:raw: urn:epc: urn:nfc:
    """.split(separator: " ").map(String.init)
  private static let wifi = "application/vnd.wfa.wsc"

  init(_ content: Content) {
    self.init()
    self.content = content
  }

  /// A record of a MIME type, such as a contact.
  init(_ type: String, _ payload: Data) { self.init(format: 2, type: Data(type.utf8), payload: payload) }

  var content: Content {
    get {
      let name = String(decoding: type, as: UTF8.self)
      switch (format, name) {
      case (1, "U"): if let code = payload.first, code < Self.prefixes.count { return .link(Self.prefixes[Int(code)] + String(decoding: payload.dropFirst(), as: UTF8.self)) }
      case (1, "T"): if let head = payload.first { return .text(String(data: payload.dropFirst(1 + Int(head & 0x3F)), encoding: head & 0x80 == 0 ? .utf8 : .utf16) ?? "") }
      case (3, _) where payload.isEmpty: return .link(name)
      case (2, Self.wifi):
        if let all = Self.fields(payload)[0x100E].map(Self.fields), let ssid = all[0x1045] {
          return .wifi(name: String(decoding: ssid, as: UTF8.self), password: String(decoding: all[0x1027] ?? Data(), as: UTF8.self))
        }
      case (2, "text/vcard"), (2, "text/x-vcard"):
        let lines = String(decoding: payload, as: UTF8.self).split(whereSeparator: \.isNewline)
        return .contact(lines.first { $0.hasPrefix("FN") }.map { $0.drop { $0 != ":" }.dropFirst().replacingOccurrences(of: "\\", with: "") } ?? "")
      default: break
      }
      return .other(name)
    }
    set {
      switch newValue {
      case .link(let link):
        let code = Self.prefixes.indices.filter { link.hasPrefix(Self.prefixes[$0]) }.max { Self.prefixes[$0].count < Self.prefixes[$1].count }!
        (format, type, payload) = (1, Data("U".utf8), code.bytes(1) + Data(link.dropFirst(Self.prefixes[code].count).utf8))
      case .text(let text):
        let old = content, language = if case .text = old { payload.dropFirst().prefix(Int(payload[0] & 0x3F)) } else { Data((Locale.current.language.languageCode?.identifier ?? "en").utf8) }
        (format, type, payload) = (1, Data("T".utf8), language.count.bytes(1) + language + Data(text.utf8))
      case .wifi(let name, let password):
        let isOpen = password.isEmpty, credential: [(Int, Data)] = [
          (0x1026, Data([1])), (0x1045, Data(name.utf8)), (0x1003, Data([0, isOpen ? 1 : 0x20])), (0x100F, Data([0, isOpen ? 1 : 8])), (0x1027, Data(password.utf8)), (0x1020, Data(repeating: 0xFF, count: 6))]
        let body = credential.reduce(Data()) { $0 + $1.0.bytes(2) + $1.1.count.bytes(2) + $1.1 }
        (format, type, payload) = (2, Data(Self.wifi.utf8), 0x100E.bytes(2) + body.count.bytes(2) + body)
      case .contact, .other: break
      }
    }
  }

  /// Wi-Fi Simple Configuration: a number, a length and a value, one after the other.
  private static func fields(_ data: Data) -> [Int: Data] {
    var data = data, found: [Int: Data] = [:]
    while let id = data.number(2), let length = data.number(2), let value = data.take(length) { found[id] = value }
    return found
  }
}

extension Data {
  /// "04A1B2", with any separators people paste along with it. Nil when these are not whole bytes.
  init?(hex text: String) {
    let digits = text.filter { !$0.isWhitespace && !":-,".contains($0) }.map(\.hexDigitValue)
    guard digits.count % 2 == 0, !digits.contains(nil) else { return nil }
    self.init(stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0]! << 4 | digits[$0 + 1]!) })
  }
  func hex(_ separator: String = "") -> String { map { String(format: "%02X", $0) }.joined(separator: separator) }

  /// Takes bytes off the front. Nil when there are not as many.
  mutating func take(_ count: Int) -> Data? {
    guard count <= self.count else { return nil }
    defer { removeFirst(count) }
    return Data(prefix(count))
  }
  mutating func number(_ size: Int) -> Int? { take(size)?.reduce(0) { $0 << 8 | Int($1) } }
}

extension Int { func bytes(_ count: Int) -> Data { Data((0..<count).reversed().map { UInt8(truncatingIfNeeded: self >> ($0 * 8)) }) } }
