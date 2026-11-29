import Testing
@testable import BrimCore

@Suite("Updates")
struct UpdateTests {
    private func v(_ text: String) -> ReleaseVersion { ReleaseVersion(text)! }

    @Test func parsesTagsAndShortForms() {
        #expect(v("v1.2.3").description == "1.2.3")
        #expect(v("1.2").description == "1.2.0")
        #expect(v(" 2 ").description == "2.0.0")
        #expect(v("1.3.0-beta.2").prerelease == ["beta", "2"])
        #expect(v("1.0.0+build.7") == v("1.0.0"))
        #expect(ReleaseVersion("") == nil)
        #expect(ReleaseVersion("dev") == nil)
        #expect(ReleaseVersion("1.x") == nil)
        #expect(ReleaseVersion("1.0-") == nil)
    }

    @Test func ordersNumerically() {
        #expect(v("1.0.0") < v("1.1.0"))
        #expect(v("1.9.0") < v("1.10.0"))
        #expect(v("1.1.0") < v("2.0"))
        #expect(!(v("1.1.0") < v("1.1.0")))
        #expect(v("1.1") == v("1.1.0"))
        #expect(v("1.1.0.1") > v("1.1.0"))
    }

    @Test func prereleasesComeFirst() {
        #expect(v("1.1.0-beta.1") < v("1.1.0"))
        #expect(v("1.1.0-beta.1") < v("1.1.0-beta.2"))
        #expect(v("1.1.0-beta.2") < v("1.1.0-beta.10"))
        #expect(v("1.1.0-alpha") < v("1.1.0-beta"))
        #expect(v("1.1.0-beta") < v("1.1.0-beta.1"))
        #expect(v("1.0.0") < v("1.1.0-beta.1"))
    }

    @Test func readsChecksumFiles() {
        let hash = String(repeating: "ab", count: 32)
        let other = String(repeating: "0F", count: 32)
        let sums = Checksums.parse("\(hash)  Brim-1.1.0.zip\n\(other) *Brim-1.1.0.dmg\nnot a line\n")
        #expect(sums["Brim-1.1.0.zip"] == hash)
        #expect(sums["Brim-1.1.0.dmg"] == other.lowercased())
        #expect(sums.count == 2)
    }
}
