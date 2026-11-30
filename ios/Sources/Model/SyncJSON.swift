import Foundation

/// A save as plain JSON, the shape sync works in: changes are found and applied field by field.
public indirect enum SyncValue: Hashable, Sendable, Codable {
  case null
  case bool(Bool)
  case int(Int64)
  case double(Double)
  case string(String)
  case array([SyncValue])
  case object([String: SyncValue])

  public init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .null
    } else if let b = try? c.decode(Bool.self) {
      self = .bool(b)
    } else if let i = try? c.decode(Int64.self) {
      self = .int(i)
    } else if let d = try? c.decode(Double.self) {
      self = .double(d)
    } else if let s = try? c.decode(String.self) {
      self = .string(s)
    } else if let a = try? c.decode([SyncValue].self) {
      self = .array(a)
    } else {
      self = .object(try c.decode([String: SyncValue].self))
    }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .null: try c.encodeNil()
    case .bool(let b): try c.encode(b)
    case .int(let i): try c.encode(i)
    case .double(let d): try c.encode(d)
    case .string(let s): try c.encode(s)
    case .array(let a): try c.encode(a)
    case .object(let o): try c.encode(o)
    }
  }

  public var object: [String: SyncValue]? { if case .object(let o) = self { o } else { nil } }
  public var array: [SyncValue]? { if case .array(let a) = self { a } else { nil } }
  public var int: Int64? {
    switch self {
    case .int(let i): i
    case .double(let d) where d == d.rounded(): Int64(d)
    default: nil
    }
  }
  public var number: Double? {
    switch self {
    case .int(let i): Double(i)
    case .double(let d): d
    default: nil
    }
  }

  public subscript(key: String) -> SyncValue? { object?[key] }

  /// Any Codable value as JSON.
  public static func of<T: Encodable>(_ value: T) throws -> SyncValue {
    try SyncValue(json: JSONEncoder().encode(value))
  }

  /// The JSON read back as a Codable value.
  public func decoded<T: Decodable>(_ type: T.Type) throws -> T {
    try JSONDecoder().decode(type, from: JSONEncoder().encode(self))
  }
}

extension SyncValue {
  /// JSON bytes read as a value. Faster than `JSONDecoder` for a whole save, which matters
  /// since every save is read this way.
  public init(json data: Data) throws {
    var parser = JSONParser(bytes: [UInt8](data))
    self = try parser.value()
    parser.skipSpace()
    guard parser.at == parser.bytes.count else { throw JSONParser.Failure.trailing }
  }
}

private struct JSONParser {
  enum Failure: Error { case unexpected(Int), trailing }

  let bytes: [UInt8]
  var at = 0

  mutating func skipSpace() {
    while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
  }

  mutating func value() throws -> SyncValue {
    skipSpace()
    guard at < bytes.count else { throw Failure.unexpected(at) }
    switch bytes[at] {
    case UInt8(ascii: "{"):
      at += 1
      var out: [String: SyncValue] = [:]
      skipSpace()
      if bytes[at] == UInt8(ascii: "}") { at += 1; return .object(out) }
      while true {
        skipSpace()
        let key = try string()
        skipSpace()
        try expect(":")
        out[key] = try value()
        skipSpace()
        if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
        try expect("}")
        return .object(out)
      }
    case UInt8(ascii: "["):
      at += 1
      var out: [SyncValue] = []
      skipSpace()
      if bytes[at] == UInt8(ascii: "]") { at += 1; return .array(out) }
      while true {
        out.append(try value())
        skipSpace()
        if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
        try expect("]")
        return .array(out)
      }
    case UInt8(ascii: "\""):
      return .string(try string())
    case UInt8(ascii: "t"):
      try word("true")
      return .bool(true)
    case UInt8(ascii: "f"):
      try word("false")
      return .bool(false)
    case UInt8(ascii: "n"):
      try word("null")
      return .null
    default:
      return try number()
    }
  }

  mutating func expect(_ c: Character) throws {
    guard at < bytes.count, bytes[at] == c.asciiValue else { throw Failure.unexpected(at) }
    at += 1
  }

  mutating func word(_ w: String) throws {
    for c in w.utf8 {
      guard at < bytes.count, bytes[at] == c else { throw Failure.unexpected(at) }
      at += 1
    }
  }

  mutating func number() throws -> SyncValue {
    let begin = at
    var whole = true
    while at < bytes.count {
      let c = bytes[at]
      if c == UInt8(ascii: ".") || c == UInt8(ascii: "e") || c == UInt8(ascii: "E") { whole = false }
      guard (c >= 0x30 && c <= 0x39) || [UInt8(ascii: "-"), UInt8(ascii: "+"), UInt8(ascii: "."), UInt8(ascii: "e"), UInt8(ascii: "E")].contains(c) else { break }
      at += 1
    }
    let text = String(decoding: bytes[begin..<at], as: UTF8.self)
    if whole, let i = Int64(text) { return .int(i) }
    guard let d = Double(text) else { throw Failure.unexpected(begin) }
    return .double(d)
  }

  mutating func string() throws -> String {
    try expect("\"")
    var out: [UInt8] = []
    while at < bytes.count {
      let c = bytes[at]
      at += 1
      if c == UInt8(ascii: "\"") { return String(decoding: out, as: UTF8.self) }
      guard c == UInt8(ascii: "\\") else { out.append(c); continue }
      guard at < bytes.count else { break }
      let e = bytes[at]
      at += 1
      switch e {
      case UInt8(ascii: "n"): out.append(0x0A)
      case UInt8(ascii: "t"): out.append(0x09)
      case UInt8(ascii: "r"): out.append(0x0D)
      case UInt8(ascii: "b"): out.append(0x08)
      case UInt8(ascii: "f"): out.append(0x0C)
      case UInt8(ascii: "u"):
        var code = try hex4()
        if (0xD800..<0xDC00).contains(code), at + 1 < bytes.count, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u") {
          at += 2
          let low = try hex4()
          code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
        }
        out.append(contentsOf: Array(String(Character(Unicode.Scalar(code) ?? "\u{FFFD}")).utf8))
      default: out.append(e)
      }
    }
    throw Failure.unexpected(at)
  }

  mutating func hex4() throws -> UInt32 {
    guard at + 4 <= bytes.count, let v = UInt32(String(decoding: bytes[at..<at + 4], as: UTF8.self), radix: 16) else {
      throw Failure.unexpected(at)
    }
    at += 4
    return v
  }
}
