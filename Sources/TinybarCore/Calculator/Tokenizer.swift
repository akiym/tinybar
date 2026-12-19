enum Token: Equatable {
    case number(Double)
    case plus, minus, star, slash, caret, percent, leftParen, rightParen

    var text: String {
        switch self {
        case .number(let value): String(value)
        case .plus: "+"
        case .minus: "-"
        case .star: "*"
        case .slash: "/"
        case .caret: "^"
        case .percent: "%"
        case .leftParen: "("
        case .rightParen: ")"
        }
    }
}

enum Tokenizer {
    private static let operators: [Character: Token] = [
        "+": .plus, "-": .minus, "−": .minus, "*": .star, "×": .star, "/": .slash, "÷": .slash,
        "^": .caret, "%": .percent, "(": .leftParen, ")": .rightParen,
    ]

    static func tokenize(_ text: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " || c == "\t" {
                i += 1
            } else if let token = operators[c] {
                tokens.append(token)
                i += 1
            } else {
                guard isDigit(c) || c == "." else { throw CalculatorError.unexpectedCharacter(c) }
                let (value, end) = try scanNumber(chars, from: i)
                tokens.append(.number(value))
                i = end
            }
        }
        return tokens
    }

    /// start から数値リテラルを読み、値と読み終えた位置を返す
    private static func scanNumber(_ chars: [Character], from start: Int) throws -> (Double, Int) {
        var i = start
        if chars[i] == "0", i + 1 < chars.count, let radix = radix(forPrefix: chars[i + 1]) {
            // 桁として不正な文字もリテラルに含めてから検証し、"0b12" が 0b1 と 2 に割れないようにする
            i += 2
            while i < chars.count, chars[i].isASCII, chars[i].isLetter || chars[i].isNumber { i += 1 }
            let literal = String(chars[start..<i])
            guard let value = UInt64(literal.dropFirst(2), radix: radix) else {
                throw CalculatorError.unexpectedToken(literal)
            }
            return (Double(value), i)
        }
        while i < chars.count, isDigit(chars[i]) || chars[i] == "." { i += 1 }
        // 指数部は直後に数字が続くときだけ取り込む。"1e" は e を未知の文字として扱う
        if i < chars.count, chars[i] == "e" || chars[i] == "E" {
            var j = i + 1
            if j < chars.count, chars[j] == "+" || chars[j] == "-" { j += 1 }
            if j < chars.count, isDigit(chars[j]) {
                i = j
                while i < chars.count, isDigit(chars[i]) { i += 1 }
            }
        }
        let literal = String(chars[start..<i])
        guard let value = Double(literal) else { throw CalculatorError.unexpectedToken(literal) }
        return (value, i)
    }

    private static func isDigit(_ c: Character) -> Bool {
        c.isASCII && c.isNumber
    }

    private static func radix(forPrefix c: Character) -> Int? {
        switch c {
        case "x", "X": 16
        case "o", "O": 8
        case "b", "B": 2
        default: nil
        }
    }
}
