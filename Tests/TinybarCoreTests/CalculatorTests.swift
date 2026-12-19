import Testing

@testable import TinybarCore

@Suite struct CalculatorTests {
    @Test(arguments: [
        ("1+2", 3.0),
        ("2*3+4", 10.0),
        ("2+3*4", 14.0),
        ("(2+3)*4", 20.0),
        ("2^3^2", 512.0),
        ("2^-1", 0.5),
        ("-3+5", 2.0),
        ("-2^2", 4.0),
        ("10%", 0.1),
        ("200*10%", 20.0),
        ("1e3+1", 1001.0),
        ("2.5E-1*4", 1.0),
        ("3×4÷2", 6.0),
        ("7/2", 3.5),
        (" 1 + 2 ", 3.0),
        ("0xaabb", 43707.0),
        ("0XFF+1", 256.0),
        ("0o777", 511.0),
        ("0b1011*2", 22.0),
        ("0x10-0b1", 15.0),
    ])
    func evaluates(input: String, expected: Double) throws {
        let value = try Calculator.evaluate(input)
        #expect(abs(value - expected) < 1e-9, "\(input) -> \(value)")
    }

    @Test func divisionByZero() {
        #expect(throws: CalculatorError.divisionByZero) { try Calculator.evaluate("1/0") }
    }

    @Test func unbalancedParens() {
        #expect(throws: CalculatorError.unexpectedEnd) { try Calculator.evaluate("(1+2") }
        #expect(throws: CalculatorError.unexpectedToken(")")) { try Calculator.evaluate("1+2)") }
    }

    @Test func unexpectedCharacter() {
        #expect(throws: CalculatorError.unexpectedCharacter("a")) { try Calculator.evaluate("1+a") }
    }

    @Test func incompleteInput() {
        #expect(throws: CalculatorError.unexpectedEnd) { try Calculator.evaluate("") }
        #expect(throws: CalculatorError.unexpectedEnd) { try Calculator.evaluate("1+") }
    }

    @Test func malformedNumbers() {
        #expect(throws: CalculatorError.unexpectedToken(".")) { try Calculator.evaluate(".") }
        #expect(throws: CalculatorError.unexpectedCharacter("e")) { try Calculator.evaluate("1e") }
        #expect(throws: CalculatorError.unexpectedToken("1.2.3")) { try Calculator.evaluate("1.2.3") }
    }

    @Test func malformedRadixLiterals() {
        #expect(throws: CalculatorError.unexpectedToken("0x")) { try Calculator.evaluate("0x") }
        #expect(throws: CalculatorError.unexpectedToken("0b12")) { try Calculator.evaluate("0b12") }
        #expect(throws: CalculatorError.unexpectedToken("0xzz")) { try Calculator.evaluate("0xzz") }
        #expect(throws: CalculatorError.unexpectedToken("0o8")) { try Calculator.evaluate("0o8") }
        #expect(throws: CalculatorError.unexpectedToken("0x10000000000000000")) {
            try Calculator.evaluate("0x10000000000000000")
        }
    }

    @Test func overflowIsNotFinite() {
        #expect(throws: CalculatorError.notFinite) { try Calculator.evaluate("10^400") }
    }

    // root モードは毎キー入力で評価するので、貼り付けた入力でスタックを使い切って落ちないこと
    @Test func deepNestingIsRejectedInsteadOfCrashing() {
        let depth = 100_000
        let parens = String(repeating: "(", count: depth) + "1" + String(repeating: ")", count: depth)
        #expect(throws: CalculatorError.tooDeeplyNested) { try Calculator.evaluate(parens) }
        #expect(throws: CalculatorError.tooDeeplyNested) {
            try Calculator.evaluate(String(repeating: "-", count: depth) + "1")
        }
        #expect(throws: CalculatorError.tooDeeplyNested) {
            try Calculator.evaluate(String(repeating: "2^", count: depth) + "2")
        }
    }

    @Test func moderateNestingStillEvaluates() throws {
        let parens = String(repeating: "(", count: 50) + "1" + String(repeating: ")", count: 50)
        #expect(try Calculator.evaluate(parens) == 1)
        #expect(try Calculator.evaluate(String(repeating: "-", count: 50) + "1") == 1)
    }

    @Test func formatting() {
        #expect(Calculator.format(9) == "9")
        #expect(Calculator.format(-42) == "-42")
        #expect(Calculator.format(3.5) == "3.5")
        #expect(Calculator.format(0.1 + 0.2) == "0.3")
        #expect(Calculator.format(1.0 / 3.0) == "0.333333333333")
        #expect(Calculator.format(-0.0) == "0")
        #expect(Calculator.format(1e20) == "100000000000000000000")
    }

    @Test func integerResultsListEveryRadix() {
        #expect(
            Calculator.results(for: 26796) == [
                EvaluationResult(name: "dec", value: "26796"),
                EvaluationResult(name: "hex", value: "0x68ac"),
                EvaluationResult(name: "oct", value: "0o64254"),
                EvaluationResult(name: "bin", value: "0b110100010101100"),
            ])
        #expect(
            Calculator.results(for: -1) == [
                EvaluationResult(name: "dec", value: "-1"),
                EvaluationResult(name: "hex", value: "-0x1"),
                EvaluationResult(name: "oct", value: "-0o1"),
                EvaluationResult(name: "bin", value: "-0b1"),
            ])
        #expect(Calculator.results(for: -0.0).first == EvaluationResult(name: "dec", value: "0"))
    }

    @Test func nonIntegerResultsAreSingleRow() {
        #expect(Calculator.results(for: 3.5) == [EvaluationResult(value: "3.5")])
        // Int64 に収まらない整数は進数表示できないので従来の書式だけ
        #expect(Calculator.results(for: 1e20) == [EvaluationResult(value: "100000000000000000000")])
    }

    @Test func looksLikeExpression() {
        #expect(Calculator.looksLikeExpression("1+2"))
        #expect(Calculator.looksLikeExpression("(3)"))
        #expect(Calculator.looksLikeExpression("3×4"))
        #expect(Calculator.looksLikeExpression("0xaabb"))
        #expect(Calculator.looksLikeExpression("0B11"))
        #expect(Calculator.looksLikeExpression("42"))
        #expect(!Calculator.looksLikeExpression("3.14"))
        #expect(!Calculator.looksLikeExpression("42a"))
        #expect(!Calculator.looksLikeExpression(""))
        #expect(!Calculator.looksLikeExpression("0b"))
        #expect(!Calculator.looksLikeExpression("safari"))
    }
}
