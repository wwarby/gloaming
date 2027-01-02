import Foundation

/// DDC/CI messages (VESA DDC/CI 1.1), the standard way to talk to a monitor
/// over its video cable. Pure encoding and decoding; the I2C transport is
/// `DDCBus` in DimSystem.
public enum DDCPacket {
    public static let powerModeCode: UInt8 = 0xD6
    /// Bytes to read for a "get value" reply.
    public static let valueReplyLength = 11
    /// Bytes to read for one fragment of the capabilities string.
    public static let capabilitiesReplyLength = 38

    private static let hostSeed: UInt8 = 0x6E ^ 0x51
    private static let replySeed: UInt8 = 0x50

    public static func setValue(_ value: UInt16, code: UInt8) -> [UInt8] {
        framed([0x03, code, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    public static func getValue(code: UInt8) -> [UInt8] {
        framed([0x01, code])
    }

    public static func getCapabilities(offset: UInt16) -> [UInt8] {
        framed([0xF3, UInt8(offset >> 8), UInt8(offset & 0xFF)])
    }

    /// The current value in a "get value" reply, or nil if it isn't a valid
    /// answer for `code`. Monitors in standby often answer with zeros first.
    public static func value(fromReply reply: [UInt8], code: UInt8) -> UInt16? {
        guard let body = body(of: reply), body.count == 8,
              body[0] == 0x02, body[1] == 0, body[2] == code else { return nil }
        return UInt16(body[6]) << 8 | UInt16(body[7])
    }

    /// The text in one capabilities fragment (empty at the end of the
    /// string), or nil if the reply is damaged or for another offset.
    public static func capabilities(fromReply reply: [UInt8], offset: UInt16) -> [UInt8]? {
        guard let body = body(of: reply), body.count >= 3, body[0] == 0xE3,
              UInt16(body[1]) << 8 | UInt16(body[2]) == offset else { return nil }
        return Array(body.dropFirst(3))
    }

    /// Whether a capabilities string lists `value` for `code`, as in
    /// `vcp(10 D6(01 04 05))`.
    public static func capabilities(_ text: String, list value: UInt8, for code: UInt8) -> Bool {
        let pattern = "(?<![0-9A-Fa-f])" + hex(code) + "\\s*\\(([^()]*)\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return false }
        return text[range].split(whereSeparator: \.isWhitespace).contains { UInt8($0, radix: 16) == value }
    }

    private static func hex(_ byte: UInt8) -> String { String(format: "%02X", byte) }

    private static func framed(_ body: [UInt8]) -> [UInt8] {
        let packet = [0x80 | UInt8(body.count)] + body
        return packet + [packet.reduce(hostSeed, ^)]
    }

    private static func body(of reply: [UInt8]) -> [UInt8]? {
        guard reply.count >= 3, reply[0] == 0x6E, reply[1] & 0x80 != 0 else { return nil }
        let end = 2 + Int(reply[1] & 0x7F)
        guard end < reply.count, reply[..<end].reduce(replySeed, ^) == reply[end] else { return nil }
        return Array(reply[2..<end])
    }
}
