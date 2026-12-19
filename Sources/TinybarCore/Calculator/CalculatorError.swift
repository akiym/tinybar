public enum CalculatorError: Error, Equatable, Sendable {
    case unexpectedCharacter(Character)
    case unexpectedEnd
    case unexpectedToken(String)
    case divisionByZero
    case notFinite
    case tooDeeplyNested
}
