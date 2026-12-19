import Foundation
import Testing

@testable import TinybarCore

@Suite struct HexdumpTests {
    @Test func emptyDataIsEmpty() {
        #expect(Hexdump.format(Data()) == "")
    }

    @Test func shortLineIsPadded() {
        let line = Hexdump.format(Data("hello world".utf8))
        #expect(line == "00000000: 68 65 6c 6c 6f 20 77 6f 72 6c 64                 hello world\n")
    }

    @Test func fullLineHasTwoSpacesBeforeText() {
        let line = Hexdump.format(Data("0123456789abcdef".utf8))
        #expect(line == "00000000: 30 31 32 33 34 35 36 37 38 39 61 62 63 64 65 66  0123456789abcdef\n")
    }

    @Test func wrapsAfterSixteenBytes() {
        let dump = Hexdump.format(Data("0123456789abcdefg".utf8))
        let lines = dump.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[1] == "00000010: 67                                               g")
    }

    @Test func nonPrintableBytesBecomeDots() {
        let dump = Hexdump.format(Data([0x00, 0x1f, 0x20, 0x7e, 0x7f, 0xff]))
        #expect(dump.hasSuffix("  .. ~..\n"))
    }

    @Test func hexString() {
        #expect(Hexdump.hexString(Data()) == "")
        #expect(Hexdump.hexString(Data([0x00, 0xab, 0xff])) == "00abff")
    }

    @Test func reportHasStatsDumpAndText() {
        let report = Hexdump.report(Data("hi there\nyo".utf8))
        #expect(
            report == """
                Words: 3  Lines: 2  Characters: 11  Bytes: 11

                00000000: 68 69 20 74 68 65 72 65 0a 79 6f                 hi there.yo

                hi there
                yo
                """)
    }

    @Test func reportCountsEmptyAsOneLine() {
        #expect(Hexdump.report(Data()).hasPrefix("Words: 0  Lines: 1  Characters: 0  Bytes: 0"))
    }
}
