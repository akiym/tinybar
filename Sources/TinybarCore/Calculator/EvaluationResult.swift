/// 評価結果の 1 行。整数は dec/hex/oct/bin の各行に name が付き、それ以外は name なしの 1 行
public struct EvaluationResult: Hashable, Sendable, Decodable {
    public var name: String?
    public var value: String

    public init(name: String? = nil, value: String) {
        self.name = name
        self.value = value
    }
}
