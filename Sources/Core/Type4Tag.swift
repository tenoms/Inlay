import Foundation

/// An NFC Forum Type 4 Tag in software (mapping version 2.0): what the phone answers while it is a card.
struct Type4Tag {
  /// The reader has written this message.
  private(set) var written: [Record]?
  /// The message has been read to its end.
  private(set) var wasRead = false
  private let isWritable: Bool, room: Int
  private var file: Data, isSelected = false, open = 0
  private static let capabilities = 0xE103, message = 0xE104
  /// The longest message.
  static let limit = 0x7FFD

  init(_ records: [Record], isWritable: Bool) {
    let message = Record.encode(records)
    self.isWritable = isWritable
    file = message.count.bytes(2) + message
    room = min(isWritable ? max(file.count, 8192) : file.count, Self.limit + 2)
  }

  private var length: Int { Int(file[0]) << 8 | Int(file[1]) }

  mutating func answer(_ command: Data) -> Data {
    var rest = command
    guard let head = rest.take(4), let (body, expected) = Self.split(rest) else { return 0x6700.bytes(2) }
    let place = Int(head[2]) << 8 | Int(head[3]), ok = 0x9000.bytes(2)
    switch (head[0], head[1]) {
    case (0, 0xA4) where place >> 8 == 4:
      // The last byte is the mapping version. Old readers ask for 00.
      (isSelected, open) = (body.count == 7 && body.dropLast().hex() == "D27600008501", 0)
      return isSelected ? ok : 0x6A82.bytes(2)
    case (0, 0xA4) where isSelected:
      let file = body.reduce(0) { $0 << 8 | Int($1) }
      guard file == Self.capabilities || file == Self.message else { return 0x6A82.bytes(2) }
      open = file
      return ok
    case (0, 0xB0) where open != 0:
      let writing: UInt8 = isWritable ? 0 : 0xFF
      let content = open == Self.message ? file : Data([0, 15, 0x20, 0, 0xFF, 0, 0xFF, 4, 6, 0xE1, 4]) + room.bytes(2) + [0, writing]
      guard place < content.count else { return 0x6B00.bytes(2) }
      let part = content.dropFirst(place).prefix(expected)
      if open == Self.message, place + part.count >= 2 + length { wasRead = true }
      return part + ok
    case (0, 0xD6) where open == Self.message && isWritable:
      guard !body.isEmpty, place + body.count <= room else { return 0x6B00.bytes(2) }
      file += Data(count: max(0, place + body.count - file.count))
      file.replaceSubrange(place..<place + body.count, with: body)
      // A writer sets the length to zero, writes the message, and then the length: the last step makes it valid.
      if place < 2, length > 0, length + 2 <= file.count { written = Record.decode(file.dropFirst(2).prefix(length)) }
      return ok
    case (0, 0xB0), (0, 0xD6), (0, 0xA4): return 0x6986.bytes(2)
    default: return 0x6D00.bytes(2)
    }
  }

  /// The data of a command and how much it asks for, short or extended (ISO 7816-4 §5.1).
  private static func split(_ rest: Data) -> (body: Data, expected: Int)? {
    var rest = rest
    let size = rest.count > 2 && rest.first == 0 ? 2 : 1, all = 1 << (8 * size)
    if size == 2 { rest.removeFirst() }
    guard let first = rest.number(size) else { return (Data(), 0) }
    guard !rest.isEmpty else { return (Data(), first == 0 ? all : first) }
    guard let body = rest.take(first), rest.isEmpty || rest.count == size else { return nil }
    let expected = rest.number(size)
    return (body, expected == 0 ? all : expected ?? 0)
  }
}
