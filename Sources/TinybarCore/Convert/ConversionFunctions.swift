import Foundation

extension Converter {
    var textFunctions: [ConversionFunction] {
        [
            ConversionFunction(
                name: "base64",
                encode: { $0.base64EncodedString() },
                decode: { data in
                    let text = try Converter.utf8(data).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard text.range(of: "^[A-Za-z0-9+/]+=*$", options: .regularExpression) != nil else {
                        throw ConversionError.invalid
                    }
                    let padded = text + String(repeating: "=", count: (4 - text.count % 4) % 4)
                    guard let output = Data(base64Encoded: padded) else { throw ConversionError.invalid }
                    return output
                }
            ),
            ConversionFunction(
                name: "hex",
                encode: { Hexdump.hexString($0) },
                decode: { data in
                    let text = try Converter.utf8(data).filter { !$0.isWhitespace }
                    guard !text.isEmpty, text.count % 2 == 0 else { throw ConversionError.invalid }
                    var output = Data(capacity: text.count / 2)
                    var index = text.startIndex
                    while index < text.endIndex {
                        let next = text.index(index, offsetBy: 2)
                        guard let byte = UInt8(text[index..<next], radix: 16) else { throw ConversionError.invalid }
                        output.append(byte)
                        index = next
                    }
                    return output
                }
            ),
            ConversionFunction(
                name: "uri",
                encode: { data in
                    guard
                        let output = try Converter.utf8(data).addingPercentEncoding(
                            withAllowedCharacters: Self.uriUnreserved)
                    else {
                        throw ConversionError.invalid
                    }
                    return output
                },
                decode: { data in
                    guard let output = try Converter.utf8(data).removingPercentEncoding else {
                        throw ConversionError.invalid
                    }
                    return Data(output.utf8)
                }
            ),
            ConversionFunction(
                name: "html",
                encode: { try Self.encodeHTML(Converter.utf8($0)) },
                decode: { try Data(Self.decodeHTML(Converter.utf8($0)).utf8) }
            ),
            ConversionFunction(
                name: "json",
                encode: { try Self.encodeJSONString(Converter.utf8($0)) },
                decode: { data in
                    guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                    else {
                        throw ConversionError.invalid
                    }
                    if let text = object as? String { return Data(text.utf8) }
                    return try JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed])
                }
            ),
            ConversionFunction(
                name: "char code",
                encode: { data in
                    let scalars = try Converter.utf8(data).unicodeScalars
                    guard scalars.count == 1, let scalar = scalars.first else { throw ConversionError.invalid }
                    return String(scalar.value)
                },
                decode: { data in
                    let text = try Converter.utf8(data).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let value = UInt32(text), let scalar = Unicode.Scalar(value) else {
                        throw ConversionError.invalid
                    }
                    return Data(String(scalar).utf8)
                }
            ),
            ConversionFunction(
                name: "unicode",
                encode: { data in
                    try Converter.utf8(data).unicodeScalars.map { scalar in
                        scalar.value > 0xFFFF
                            ? "\\u{\(String(scalar.value, radix: 16))}"
                            : String(format: "\\u%04x", scalar.value)
                    }.joined()
                },
                decode: { try Data(Self.decodeUnicodeEscapes(Converter.utf8($0)).utf8) }
            ),
        ]
    }

    // JS の encodeURIComponent がエスケープしない文字
    private static let uriUnreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    private static func encodeHTML(_ text: String) -> String {
        var out = ""
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(character)
            }
        }
        return out
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
    ]

    // 名前付きも数値参照もこれより短い。`;` を末尾まで探すと、`;` の無い `&` が並んだ入力で入力長の 2 乗かかる
    private static let maxEntityLength = 32

    /// 解釈できない参照は壊さずそのまま残す
    private static func decodeHTML(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            rest = rest[amp...]
            let afterAmp = rest.index(after: rest.startIndex)
            guard let semicolon = rest[afterAmp...].prefix(maxEntityLength).firstIndex(of: ";"),
                let decoded = entity(rest[afterAmp..<semicolon])
            else {
                out.append("&")
                rest = rest[afterAmp...]
                continue
            }
            out += decoded
            rest = rest[rest.index(after: semicolon)...]
        }
        return out + rest
    }

    private static func entity(_ body: Substring) -> String? {
        if body.hasPrefix("#x") || body.hasPrefix("#X") {
            return UInt32(body.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map(String.init)
        }
        if body.hasPrefix("#") {
            return UInt32(body.dropFirst(), radix: 10).flatMap(Unicode.Scalar.init).map(String.init)
        }
        return namedEntities[String(body)]
    }

    /// JSON.stringify と同じ。非 ASCII はそのまま、制御文字だけ \uXXXX にする
    private static func encodeJSONString(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    // swiftlint:disable:next force_try
    private static let unicodeEscape = try! NSRegularExpression(pattern: #"\\u(?:([0-9a-fA-F]{4})|\{([0-9a-fA-F]+)\})"#)

    private static func decodeUnicodeEscapes(_ text: String) -> String {
        let source = NSString(string: text)
        let values: [UInt32] = unicodeEscape.matches(in: text, range: NSRange(location: 0, length: source.length))
            .compactMap { match in
                let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
                return UInt32(source.substring(with: range), radix: 16)
            }
        var out = ""
        var index = 0
        while index < values.count {
            var value = values[index]
            index += 1
            // JSON.stringify などはサロゲートペアで出力するので結合する
            if (0xD800...0xDBFF).contains(value), index < values.count, (0xDC00...0xDFFF).contains(values[index]) {
                value = 0x10000 + ((value - 0xD800) << 10) + (values[index] - 0xDC00)
                index += 1
            }
            if let scalar = Unicode.Scalar(value) { out.unicodeScalars.append(scalar) }
        }
        return out
    }
}
