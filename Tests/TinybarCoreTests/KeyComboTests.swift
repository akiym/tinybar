import Testing

@testable import TinybarCore

@Suite struct KeyComboTests {
    @Test func parsesModifiersAndKey() throws {
        let combo = try KeyCombo(parsing: "cmd+shift+v")
        #expect(combo.modifiers == [.command, .shift])
        #expect(combo.key.name == "v")
        #expect(combo.key.code == 9)
    }

    @Test func parsesAliasesAndCase() throws {
        let combo = try KeyCombo(parsing: "Control+Option+Left")
        #expect(combo.modifiers == [.control, .option])
        #expect(combo.key.code == 123)
        #expect(try KeyCombo(parsing: "opt+space").modifiers == [.option])
        #expect(try KeyCombo(parsing: "command+return") == KeyCombo(parsing: "cmd+enter"))
        #expect(try KeyCombo(parsing: "cmd+esc") == KeyCombo(parsing: "cmd+escape"))
    }

    @Test func toleratesWhitespace() throws {
        #expect(try KeyCombo(parsing: " cmd + v ") == KeyCombo(parsing: "cmd+v"))
    }

    @Test func parsesSymbolsAndFunctionKeys() throws {
        #expect(try KeyCombo(parsing: "cmd+,").key.code == 43)
        #expect(try KeyCombo(parsing: "cmd+f12").key.code == 111)
        #expect(try KeyCombo(parsing: "ctrl+`").key.code == 50)
    }

    @Test func errors() {
        #expect(throws: KeyComboError.empty) { try KeyCombo(parsing: "") }
        #expect(throws: KeyComboError.missingModifier) { try KeyCombo(parsing: "space") }
        #expect(throws: KeyComboError.missingKey) { try KeyCombo(parsing: "cmd") }
        #expect(throws: KeyComboError.missingKey) { try KeyCombo(parsing: "cmd+shift") }
        #expect(throws: KeyComboError.unknownKey("foo")) { try KeyCombo(parsing: "cmd+foo") }
        #expect(throws: KeyComboError.unknownModifier("hyper")) { try KeyCombo(parsing: "hyper+a") }
    }

    @Test func descriptionIsNormalized() throws {
        #expect(try KeyCombo(parsing: "shift+cmd+v").description == "cmd+shift+v")
        #expect(try KeyCombo(parsing: "Option+Control+Up").description == "ctrl+opt+up")
        #expect(try KeyCombo(parsing: "alt+space").description == "opt+space")
    }
}
