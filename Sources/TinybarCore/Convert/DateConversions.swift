import Foundation

extension Converter {
    var dateFunctions: [ConversionFunction] {
        let timeZone = timeZone
        let locale = locale
        return [
            ConversionFunction(
                name: "unixtime",
                encode: { data in
                    let text = try Converter.utf8(data).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let seconds = Double(text), seconds.isFinite else { throw ConversionError.invalid }
                    let formatter = DateFormatter()
                    formatter.locale = locale
                    formatter.timeZone = timeZone
                    formatter.dateStyle = .medium
                    formatter.timeStyle = .medium
                    return formatter.string(from: Date(timeIntervalSince1970: seconds))
                },
                decode: { data in
                    let date = try Converter.date(from: data, timeZone: timeZone)
                    return Data(String(Int(date.timeIntervalSince1970.rounded(.down))).utf8)
                }
            ),
            ConversionFunction(
                name: "ISO 8601 (UTC)",
                encode: { _ in throw ConversionError.invalid },
                decode: { data in
                    let date = try Converter.date(from: data, timeZone: timeZone)
                    return Data(Converter.iso8601(date, timeZone: TimeZone(identifier: "UTC")!, utcSuffix: true).utf8)
                }
            ),
            ConversionFunction(
                name: "ISO 8601 (local)",
                encode: { _ in throw ConversionError.invalid },
                decode: { data in
                    let date = try Converter.date(from: data, timeZone: timeZone)
                    return Data(Converter.iso8601(date, timeZone: timeZone, utcSuffix: false).utf8)
                }
            ),
        ]
    }

    /// ISO 8601 と `yyyy-MM-dd[ HH:mm:ss]` だけを受け付ける。数字のみは unixtime として別に扱うので日付にしない
    static func parseDate(_ text: String, timeZone: TimeZone) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.rangeOfCharacter(from: CharacterSet.decimalDigits.inverted) != nil else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }

        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static func date(from data: Data, timeZone: TimeZone) throws -> Date {
        guard let date = parseDate(try utf8(data), timeZone: timeZone) else { throw ConversionError.invalid }
        return date
    }

    /// `yyyy-MM-ddTHH:mm:ss[.SSS]` に `Z` か `±HH:MM` を付ける。ミリ秒は 0 のとき省く
    private static func iso8601(_ date: Date, timeZone: TimeZone, utcSuffix: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        var out = formatter.string(from: date)
        // DateFormatter の SSS は浮動小数の誤差で 1ms ずれることがあるので自前で丸める
        let totalMilliseconds = Int((date.timeIntervalSince1970 * 1000).rounded())
        let milliseconds = ((totalMilliseconds % 1000) + 1000) % 1000
        if milliseconds != 0 {
            out += String(format: ".%03d", milliseconds)
        }
        if utcSuffix {
            out += "Z"
        } else {
            formatter.dateFormat = "xxx"
            out += formatter.string(from: date)
        }
        return out
    }
}
