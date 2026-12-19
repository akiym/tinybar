import Foundation

public enum KeyComboError: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case missingModifier
    case missingKey
    case unknownModifier(String)
    case unknownKey(String)

    public var description: String {
        switch self {
        case .empty: "hotkey is empty"
        case .missingModifier: "requires a modifier: cmd / ctrl / opt / shift"
        case .missingKey: "requires a key after the modifiers"
        case .unknownModifier(let name): "unknown modifier: \(name)"
        case .unknownKey(let name): "unknown key: \(name)"
        }
    }
}

public struct KeyCombo: Hashable, Sendable, CustomStringConvertible {
    public enum Modifier: String, CaseIterable, Sendable {
        case command, control, option, shift

        var displayName: String {
            switch self {
            case .command: "cmd"
            case .control: "ctrl"
            case .option: "opt"
            case .shift: "shift"
            }
        }
    }

    public struct Key: Hashable, Sendable {
        public let name: String
        public let code: UInt32
    }

    public var modifiers: Set<Modifier>
    public var key: Key

    public init(modifiers: Set<Modifier>, key: Key) {
        self.modifiers = modifiers
        self.key = key
    }

    public init(parsing text: String) throws {
        let parts = text.split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { throw KeyComboError.empty }

        let keyName = Self.canonicalKeyNames[parts[parts.count - 1]] ?? parts[parts.count - 1]
        if Self.modifierNames[keyName] != nil {
            throw KeyComboError.missingKey
        }
        guard let code = Self.keyCodes[keyName] else {
            if parts.count == 1 { throw KeyComboError.missingModifier }
            throw KeyComboError.unknownKey(keyName)
        }
        guard parts.count >= 2 else { throw KeyComboError.missingModifier }

        var modifiers = Set<Modifier>()
        for name in parts.dropLast() {
            guard let modifier = Self.modifierNames[name] else { throw KeyComboError.unknownModifier(name) }
            modifiers.insert(modifier)
        }
        self.init(modifiers: modifiers, key: Key(name: keyName, code: code))
    }

    public var description: String {
        let ordered = Modifier.allCases.filter { modifiers.contains($0) }.map(\.displayName)
        return (ordered + [key.name]).joined(separator: "+")
    }

    private static let modifierNames: [String: Modifier] = [
        "cmd": .command, "command": .command,
        "ctrl": .control, "control": .control,
        "opt": .option, "option": .option, "alt": .option,
        "shift": .shift,
    ]

    private static let canonicalKeyNames: [String: String] = [
        "enter": "return", "esc": "escape", "backspace": "delete",
    ]

    // Carbon (HIToolbox/Events.h) の kVK_* 値
    private static let keyCodes: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
        ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "delete": 51, "escape": 53,
        "f5": 96, "f6": 97, "f7": 98, "f3": 99, "f8": 100, "f9": 101, "f11": 103,
        "f10": 109, "f12": 111, "f4": 118, "f2": 120, "f1": 122,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]
}
