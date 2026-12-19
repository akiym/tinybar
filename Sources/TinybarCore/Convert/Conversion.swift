import Foundation

public struct Conversion: Hashable, Sendable {
    public enum Direction: Hashable, Sendable {
        case input, decode, encode
    }

    public var direction: Direction
    public var name: String?
    public var data: Data
    /// data を UTF-8 として復号した表示用文字列。不正なバイトは U+FFFD になる
    public var text: String

    public init(direction: Direction, name: String?, data: Data) {
        self.direction = direction
        self.name = name
        self.data = data
        self.text = String(decoding: data, as: UTF8.self)
    }
}

enum ConversionError: Error {
    case invalid
}

struct ConversionFunction: Sendable {
    var name: String
    var encode: @Sendable (Data) throws -> String
    var decode: @Sendable (Data) throws -> Data
}

public struct Converter: Sendable {
    public var timeZone: TimeZone
    public var locale: Locale

    public init(timeZone: TimeZone = .current, locale: Locale = .current) {
        self.timeZone = timeZone
        self.locale = locale
    }

    var functions: [ConversionFunction] { textFunctions + dateFunctions }

    /// 入力そのもの → decode 群 → encode 群。失敗・空・入力と同一のものは落とす
    public func convert(_ input: Data) -> [Conversion] {
        // 空入力は入力行も出さない(ランチャーでは「入力なし」として扱う)
        guard !input.isEmpty else { return [] }
        // functions は計算プロパティなので、ループの前に一度だけ組み立てる
        let functions = functions
        var results = [Conversion(direction: .input, name: nil, data: input)]
        for function in functions {
            guard let output = try? function.decode(input), !output.isEmpty, output != input else { continue }
            results.append(Conversion(direction: .decode, name: function.name, data: output))
        }
        let inputText = String(data: input, encoding: .utf8)
        for function in functions {
            guard let output = try? function.encode(input), !output.isEmpty, output != inputText else { continue }
            results.append(Conversion(direction: .encode, name: function.name, data: Data(output.utf8)))
        }
        return results
    }

    static func utf8(_ data: Data) throws -> String {
        guard let text = String(data: data, encoding: .utf8) else { throw ConversionError.invalid }
        return text
    }
}
