import Foundation

public enum Hexdump {
    private static let bytesPerLine = 16
    // "xx " × 16 から末尾の空白を除いた幅。短い行もここまで埋めて本文の列を揃える
    private static let hexColumnWidth = bytesPerLine * 3 - 1

    public static func format(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var out = ""
        var offset = 0
        while offset < bytes.count {
            let chunk = bytes[offset..<min(offset + bytesPerLine, bytes.count)]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let printable = chunk.map { 0x20...0x7e ~= $0 ? String(UnicodeScalar($0)) : "." }.joined()
            out += String(format: "%08x: ", offset)
            out += hex.padding(toLength: hexColumnWidth, withPad: " ", startingAt: 0)
            out += "  " + printable + "\n"
            offset += bytesPerLine
        }
        return out
    }

    public static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    public static func report(_ data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self)
        let words = text.split(whereSeparator: \.isWhitespace).count
        let lines = text.components(separatedBy: "\n").count
        return """
            Words: \(words)  Lines: \(lines)  Characters: \(text.count)  Bytes: \(data.count)

            \(format(data))
            \(text)
            """
    }
}
