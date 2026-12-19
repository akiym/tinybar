import Foundation

@testable import TinybarCore

/// 各バイトを key で XOR し末尾に TAG を付ける偽の cipher。TAG が欠ければ open が失敗する
struct FakeCipher: DataCipher {
    struct Failure: Error {}
    static let tag = Data("TAG".utf8)
    var key: UInt8 = 0x5A

    func seal(_ plaintext: Data) throws -> Data {
        Data(plaintext.map { $0 ^ key }) + Self.tag
    }

    func open(_ ciphertext: Data) throws -> Data {
        guard ciphertext.count >= Self.tag.count, ciphertext.suffix(Self.tag.count) == Self.tag else { throw Failure() }
        return Data(ciphertext.dropLast(Self.tag.count).map { $0 ^ key })
    }
}
