import Foundation

public enum Calculator {
    private static let expressionCharacters: Set<Character> = ["+", "-", "−", "*", "×", "/", "÷", "^", "%", "(", ")"]

    public static func evaluate(_ text: String) throws -> Double {
        let value = try Parser.parse(try Tokenizer.tokenize(text))
        guard value.isFinite else { throw CalculatorError.notFinite }
        return value
    }

    /// 演算子・括弧・進数接頭辞を含むか、整数単体のときに数式候補とみなす。
    /// 整数単体は進数変換のために通す。"3.14" のような小数単体は同じ値を返すだけなので対象外
    public static func looksLikeExpression(_ text: String) -> Bool {
        text.contains { expressionCharacters.contains($0) } || hasRadixLiteral(text) || isDecimalInteger(text)
    }

    private static func isDecimalInteger(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func hasRadixLiteral(_ text: String) -> Bool {
        let chars = Array(text.lowercased())
        return chars.indices.dropLast(2).contains { i in
            chars[i] == "0" && ["x", "o", "b"].contains(chars[i + 1]) && chars[i + 2].isHexDigit
        }
    }

    /// 整数は Python モードと同じ dec/hex/oct/bin の 4 行、それ以外は 1 行
    public static func results(for value: Double) -> [EvaluationResult] {
        guard value == value.rounded(), let integer = Int64(exactly: value) else {
            return [EvaluationResult(value: format(value))]
        }
        let sign = integer < 0 ? "-" : ""
        let magnitude = integer.magnitude
        return [
            EvaluationResult(name: "dec", value: "\(integer)"),
            EvaluationResult(name: "hex", value: sign + "0x" + String(magnitude, radix: 16)),
            EvaluationResult(name: "oct", value: sign + "0o" + String(magnitude, radix: 8)),
            EvaluationResult(name: "bin", value: sign + "0b" + String(magnitude, radix: 2)),
        ]
    }

    public static func format(_ value: Double) -> String {
        if value == value.rounded() {
            // 整数は桁をそのまま並べる。%g だと 1e+20 のような指数表記になる
            // -0.0 をそのまま出すと "-0" になるため符号を落とす
            return String(format: "%.0f", value == 0 ? 0 : value)
        }
        return String(format: "%.12g", value)
    }
}
