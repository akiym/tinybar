import Foundation

struct Parser {
    // 再帰下降なので、入れ子の深さがそのままスタックの深さになる。手で打つ式には十分な深さで打ち切る
    private static let maxDepth = 200

    private let tokens: [Token]
    private var index = 0
    private var depth = 0

    private init(tokens: [Token]) {
        self.tokens = tokens
    }

    static func parse(_ tokens: [Token]) throws -> Double {
        var parser = Parser(tokens: tokens)
        let value = try parser.expression()
        if let extra = parser.peek {
            throw CalculatorError.unexpectedToken(extra.text)
        }
        return value
    }

    private var peek: Token? {
        index < tokens.count ? tokens[index] : nil
    }

    private mutating func nested<T>(_ body: (inout Parser) throws -> T) throws -> T {
        guard depth < Self.maxDepth else { throw CalculatorError.tooDeeplyNested }
        depth += 1
        defer { depth -= 1 }
        return try body(&self)
    }

    private mutating func expression() throws -> Double {
        var value = try term()
        while let token = peek, token == .plus || token == .minus {
            index += 1
            let rhs = try term()
            value = token == .plus ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func term() throws -> Double {
        var value = try power()
        while let token = peek, token == .star || token == .slash {
            index += 1
            let rhs = try power()
            if token == .slash {
                guard rhs != 0 else { throw CalculatorError.divisionByZero }
                value /= rhs
            } else {
                value *= rhs
            }
        }
        return value
    }

    private mutating func power() throws -> Double {
        let base = try unary()
        guard peek == .caret else { return base }
        index += 1
        let exponent = try nested { try $0.power() }
        return pow(base, exponent)
    }

    private mutating func unary() throws -> Double {
        if peek == .minus {
            index += 1
            return -(try nested { try $0.unary() })
        }
        return try postfix()
    }

    private mutating func postfix() throws -> Double {
        var value = try primary()
        while peek == .percent {
            index += 1
            value /= 100
        }
        return value
    }

    private mutating func primary() throws -> Double {
        guard let token = peek else { throw CalculatorError.unexpectedEnd }
        index += 1
        switch token {
        case .number(let value):
            return value
        case .leftParen:
            let value = try nested { try $0.expression() }
            guard let closing = peek else { throw CalculatorError.unexpectedEnd }
            guard closing == .rightParen else { throw CalculatorError.unexpectedToken(closing.text) }
            index += 1
            return value
        default:
            throw CalculatorError.unexpectedToken(token.text)
        }
    }
}
