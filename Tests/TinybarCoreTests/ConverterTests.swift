import Foundation
import Testing

@testable import TinybarCore

@Suite struct ConverterTests {
    let converter = Converter(timeZone: TimeZone(identifier: "Asia/Tokyo")!, locale: Locale(identifier: "en_US_POSIX"))

    func rows(_ text: String) -> [Conversion] { converter.convert(Data(text.utf8)) }
    func decoded(_ text: String, _ name: String) -> String? {
        rows(text).first { $0.direction == .decode && $0.name == name }?.text
    }
    func encoded(_ text: String, _ name: String) -> String? {
        rows(text).first { $0.direction == .encode && $0.name == name }?.text
    }

    @Test func inputComesFirstThenDecodesThenEncodes() {
        let results = rows("aGVsbG8=")
        #expect(results.first == Conversion(direction: .input, name: nil, data: Data("aGVsbG8=".utf8)))
        let directions = results.map(\.direction)
        let firstEncode = directions.firstIndex(of: .encode) ?? directions.count
        #expect(!directions[..<firstEncode].contains(.encode))
        #expect(!directions[firstEncode...].contains(.decode))
        #expect(directions[1..<firstEncode].allSatisfy { $0 == .decode })
    }

    @Test func emptyInputYieldsNothing() {
        #expect(converter.convert(Data()).isEmpty)
    }

    @Test func invalidUTF8OnlyEncodesAsBase64AndHex() {
        let results = converter.convert(Data([0xff, 0xfe]))
        #expect(results[0].text == "\u{FFFD}\u{FFFD}")
        #expect(results.filter { $0.direction == .encode }.map(\.name) == ["base64", "hex"])
    }

    @Test func trailingNewlineIsIgnored() {
        #expect(decoded("aGVsbG8=\n", "base64") == "hello")
        #expect(encoded("1704164645\n", "unixtime")?.hasPrefix("Jan 2, 2024") == true)
        #expect(decoded("2024-01-02T03:04:05Z\n", "unixtime") == "1704164645")
        #expect(decoded("65\n", "char code") == "A")
    }

    @Test func base64() {
        #expect(encoded("hello", "base64") == "aGVsbG8=")
        #expect(decoded("aGVsbG8=", "base64") == "hello")
        #expect(decoded("aGVsbG8", "base64") == "hello")
        #expect(decoded("hello!", "base64") == nil)
    }

    @Test func hex() {
        #expect(encoded("hi", "hex") == "6869")
        #expect(decoded("68 69", "hex") == "hi")
        #expect(decoded("686", "hex") == nil)
        #expect(decoded("zz", "hex") == nil)
    }

    @Test func uri() {
        #expect(encoded("a b/c!*'()", "uri") == "a%20b%2Fc!*'()")
        #expect(encoded("あ", "uri") == "%E3%81%82")
        #expect(decoded("a%20b", "uri") == "a b")
        #expect(decoded("abc", "uri") == nil)
        #expect(decoded("100%", "uri") == nil)
    }

    @Test func html() {
        #expect(encoded("<a href=\"x\">&'</a>", "html") == "&lt;a href=&quot;x&quot;&gt;&amp;&#39;&lt;/a&gt;")
        #expect(decoded("&lt;b&gt; &amp; &#65;&#x42;&nbsp;&apos;", "html") == "<b> & AB\u{00A0}'")
        #expect(decoded("a & b; &unknown; &#xZZ;", "html") == nil)
        #expect(decoded("&amp; a & b", "html") == "& a & b")
    }

    // convert はクリップボードを既定の入力にしてメインスレッドで走るので、入力長に対して線形で終わること
    @Test func htmlDecodeOfManyBareAmpersandsIsLinear() {
        let started = Date()
        #expect(
            decoded(String(repeating: "&", count: 30_000) + "&lt;", "html") == String(repeating: "&", count: 30_000)
                + "<")
        #expect(Date().timeIntervalSince(started) < 2)
    }

    @Test func htmlDecodeIgnoresSemicolonFarFromAmpersand() {
        #expect(
            decoded("&lt;&" + String(repeating: "a", count: 100) + ";", "html") == "<&"
                + String(repeating: "a", count: 100) + ";")
    }

    @Test func json() {
        #expect(encoded("a\"b\\\n\t\u{01}", "json") == "\"a\\\"b\\\\\\n\\t\\u0001\"")
        #expect(encoded("あ", "json") == "\"あ\"")
        #expect(decoded("\"hi\"", "json") == "hi")
        #expect(decoded("[1, 2]", "json") == "[1,2]")
        #expect(decoded("hello", "json") == nil)
        #expect(decoded("true", "json") == nil)
    }

    @Test func charCode() {
        #expect(encoded("A", "char code") == "65")
        #expect(encoded("😀", "char code") == "128512")
        #expect(encoded("AB", "char code") == nil)
        #expect(decoded("65", "char code") == "A")
        #expect(decoded("x", "char code") == nil)
        #expect(decoded("1114112", "char code") == nil)
    }

    @Test func unicode() {
        #expect(encoded("aあ😀", "unicode") == "\\u0061\\u3042\\u{1f600}")
        #expect(decoded("\\u0061\\u{1f600}x", "unicode") == "a😀")
        #expect(decoded("abc", "unicode") == nil)
        #expect(decoded("\\ud83d\\ude00", "unicode") == "😀")
        #expect(decoded("\\ud83d\\u0041", "unicode") == "A")
    }

    @Test func unixtime() {
        let formatted = encoded("1704164645", "unixtime")
        #expect(formatted?.hasPrefix("Jan 2, 2024") == true)
        #expect(formatted?.contains("12:04:05") == true)
        #expect(encoded("hello", "unixtime") == nil)
        #expect(encoded("inf", "unixtime") == nil)
        #expect(encoded("nan", "unixtime") == nil)
        #expect(decoded("2024-01-02T03:04:05Z", "unixtime") == "1704164645")
        #expect(decoded("2024-01-02T03:04:05.900Z", "unixtime") == "1704164645")
        #expect(decoded("2024-01-02 12:04:05", "unixtime") == "1704164645")
        #expect(decoded("2024-01-02", "unixtime") == "1704121200")
        #expect(decoded("1704164645", "unixtime") == nil)
    }

    @Test func iso8601() {
        #expect(decoded("2024-01-02 12:04:05", "ISO 8601 (UTC)") == "2024-01-02T03:04:05Z")
        #expect(decoded("2024-01-02T03:04:05.123+00:00", "ISO 8601 (UTC)") == "2024-01-02T03:04:05.123Z")
        #expect(decoded("2024-01-02T03:04:05Z", "ISO 8601 (local)") == "2024-01-02T12:04:05+09:00")
        #expect(decoded("not a date", "ISO 8601 (UTC)") == nil)
        let encodes = rows("2024-01-02").filter { $0.direction == .encode }.map(\.name)
        #expect(!encodes.contains("ISO 8601 (UTC)"))
        #expect(!encodes.contains("ISO 8601 (local)"))
    }

    @Test func parseDateAcceptsLimitedFormats() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(Converter.parseDate("2024-01-02T03:04:05Z", timeZone: tokyo)?.timeIntervalSince1970 == 1_704_164_645)
        #expect(
            Converter.parseDate("2024-01-02T03:04:05.500Z", timeZone: tokyo)?.timeIntervalSince1970 == 1_704_164_645.5)
        #expect(Converter.parseDate("2024-01-02 12:04:05", timeZone: tokyo)?.timeIntervalSince1970 == 1_704_164_645)
        #expect(Converter.parseDate("2024-01-02", timeZone: tokyo)?.timeIntervalSince1970 == 1_704_121_200)
        #expect(Converter.parseDate("1704164645", timeZone: tokyo) == nil)
        #expect(Converter.parseDate("", timeZone: tokyo) == nil)
    }
}
