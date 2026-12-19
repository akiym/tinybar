import Testing

@testable import TinybarCore

@Suite struct ControlProtocolTests {
    @Test func requestRoundTripsThroughWireLine() {
        for request in ControlRequest.allCases {
            #expect(ControlRequest(line: request.rawValue + "\n") == request)
        }
        #expect(ControlRequest(line: "reload") == .reload)
        #expect(ControlRequest(line: "  accessibility \r\n") == .accessibility)
    }

    @Test func unknownRequestIsNil() {
        #expect(ControlRequest(line: "") == nil)
        #expect(ControlRequest(line: "refresh\n") == nil)
    }

    @Test func responseEncodesStatusLineThenMessage() {
        #expect(ControlResponse.ok("reloaded").encoded() == "ok\nreloaded\n")
        #expect(ControlResponse.error("failed to load config: x").encoded() == "error\nfailed to load config: x\n")
        #expect(ControlResponse.ok("").encoded() == "ok\n")
    }

    @Test func responseParsesMultilineMessage() {
        let text = "error\nnot granted\nAllow tinybar in System Settings\n"
        let response = ControlResponse(text: text)
        #expect(response == .error("not granted\nAllow tinybar in System Settings"))
        #expect(ControlResponse(text: "ok\n") == .ok(""))
        #expect(ControlResponse(text: "ok\ngranted") == .ok("granted"))
    }

    @Test func garbageResponseIsNil() {
        #expect(ControlResponse(text: "") == nil)
        #expect(ControlResponse(text: "huh\nx") == nil)
    }
}
