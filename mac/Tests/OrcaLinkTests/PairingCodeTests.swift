import Foundation
import Testing
@testable import OrcaLink

@Suite struct PairingCodeTests {
    static let key = Base64.encode(V.bobPk)

    static func code(_ o: [String: Any]) -> String {
        let d = try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
        return d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static let offer: [String: Any] = ["v": 2, "endpoint": "ws://127.0.0.1:6768", "deviceToken": "fake-token-for-tests",
                                       "publicKeyB64": key, "pairedDeviceId": "dev-1", "scope": "runtime"]

    @Test func parsesTheDeepLinkTheBareCodeAndTheFragment() throws {
        let c = Self.code(Self.offer)
        for input in ["orca://pair?code=\(c)", "  \(c)\n", "orca://pair#\(c)", "ORCA://pair?code=\(c)", "orca://pair/?code=\(c)"] {
            let o = try PairingOffer.parse(input)
            #expect(o.endpoint == "ws://127.0.0.1:6768" && o.deviceToken == "fake-token-for-tests")
            #expect(o.publicKeyB64 == Self.key && o.pairedDeviceId == "dev-1" && o.scope == "runtime" && !o.hasRelay)
        }
    }

    @Test func roundTripsThroughEncoded() throws {
        let o = try PairingOffer.parse(Self.code(Self.offer))
        #expect(try PairingOffer.parse(o.encoded()) == o)
    }

    @Test func toleratesUnknownFieldsAndPadding() throws {
        var extra = Self.offer
        extra["hostDescriptor"] = ["whatever": true]
        extra["futureField"] = 42
        let c = Self.code(extra)
        let padded = c + String(repeating: "=", count: (4 - c.count % 4) % 4)
        #expect(try PairingOffer.parse(padded).endpoint == "ws://127.0.0.1:6768")
    }

    @Test func rejectsWhatOrcaRejects() {
        func bad(_ change: (inout [String: Any]) -> Void) -> String { var o = Self.offer; change(&o); return Self.code(o) }
        #expect(throws: PairingCodeError.unsupportedVersion(1)) { try PairingOffer.parse(bad { $0["v"] = 1 }) }
        #expect(throws: PairingCodeError.unsupportedVersion(nil)) { try PairingOffer.parse(bad { $0["v"] = true }) }
        #expect(throws: PairingCodeError.missingField("deviceToken")) { try PairingOffer.parse(bad { $0["deviceToken"] = nil }) }
        #expect(throws: PairingCodeError.badField("deviceToken")) { try PairingOffer.parse(bad { $0["deviceToken"] = "" }) }
        #expect(throws: PairingCodeError.badField("publicKeyB64")) { try PairingOffer.parse(bad { $0["publicKeyB64"] = "AAAA" }) }
        #expect(throws: PairingCodeError.badField("endpoint")) { try PairingOffer.parse(bad { $0["endpoint"] = "http://x:1" }) }
        #expect(throws: PairingCodeError.badField("scope")) { try PairingOffer.parse(bad { $0["scope"] = "admin" }) }
        #expect(throws: PairingCodeError.notAPairingLink) { try PairingOffer.parse("orca://pairing?code=\(Self.code(Self.offer))") }
        #expect(throws: PairingCodeError.notAPairingLink) { try PairingOffer.parse("orca://pair/extra?code=abc") }
        #expect(throws: PairingCodeError.badEncoding) { try PairingOffer.parse("not base64!") }
        #expect(throws: PairingCodeError.badEncoding) { try PairingOffer.parse("A") } // length % 4 == 1
        #expect(throws: PairingCodeError.badJSON) { try PairingOffer.parse("bm90IGpzb24") } // "not json"
        #expect(throws: PairingCodeError.empty) { try PairingOffer.parse("   ") }
        #expect(throws: PairingCodeError.tooLong) { try PairingOffer.parse(String(repeating: "A", count: PairingLimits.inputMaxCharacters + 1)) }
    }

    @Test func descriptionsNeverCarryTheToken() throws {
        let o = try PairingOffer.parse(Self.code(Self.offer))
        #expect(!o.description.contains("fake-token-for-tests"))
        let c = HostCredential(name: "h", offer: o)
        #expect(!c.description.contains("fake-token-for-tests") && !"\(c)".contains("fake-token-for-tests"))
    }

    @Test func redaction() {
        #expect(Redact.secret("abcdef") == "<redacted 6 chars>")
        #expect(Redact.firstWords("name a tertiary colour please", 3) == "name a tertiary …[14 chars]")
        #expect(Redact.firstWords("short", 3) == "short")
        #expect(Redact.scrub("token=abcdefgh123 here", secrets: ["abcdefgh123"]) == "token=<redacted> here")
        #expect(Redact.fingerprint(Self.key).count == 11)
    }
}
