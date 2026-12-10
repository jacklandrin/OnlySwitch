import Testing
import Foundation
@testable import AppFeature

struct StreamMetadataNormalizerTests {
    typealias Entry = StreamMetadataNormalizer.Entry

    @Test func prefersIcyStreamTitleOverOtherEntries() {
        let groups = [[Entry(identifier: "common/title", value: "Station"),
                       Entry(identifier: "icy/StreamTitle", value: "Artist - Song")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Artist - Song")
    }

    @Test func prefersCommonTitleOverId3TitleAndOtherStrings() {
        let groups = [[Entry(identifier: "quickTimeMetadata/displayname", value: "Other"),
                       Entry(identifier: "id3/TIT2", value: "ID3 Title"),
                       Entry(identifier: "common/title", value: "Common Title")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Common Title")
    }

    @Test func prefersId3TitleOverOtherStrings() {
        let groups = [[Entry(identifier: "quickTimeMetadata/displayname", value: "Other"),
                       Entry(identifier: "id3/TIT2", value: "ID3 Title")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "ID3 Title")
    }

    @Test func fallsBackToAnyOtherUsableString() {
        let groups = [[Entry(identifier: "quickTimeMetadata/artwork", value: nil),
                       Entry(identifier: "quickTimeMetadata/displayname", value: "Fallback")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Fallback")
    }

    @Test func readsAllGroupsNotOnlyFirst() {
        let groups = [[Entry(identifier: "quickTimeMetadata/artwork", value: nil)],
                      [Entry(identifier: "icy/StreamTitle", value: "Artist - Song")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Artist - Song")
    }

    @Test func preferredIdentifierInLaterGroupWinsOverFallbackInEarlierGroup() {
        let groups = [[Entry(identifier: "quickTimeMetadata/displayname", value: "Other")],
                      [Entry(identifier: "icy/StreamTitle", value: "Artist - Song")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Artist - Song")
    }

    @Test func skipsUnusablePreferredEntryForNextUsableOne() {
        let groups = [[Entry(identifier: "icy/StreamTitle", value: " - "),
                       Entry(identifier: "common/title", value: "Station")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Station")
    }

    @Test func matchesIdentifiersBySuffix() {
        let groups = [[Entry(identifier: "common/title", value: "Station"),
                       Entry(identifier: "urn:x/icy/StreamTitle", value: "Artist - Song")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "Artist - Song")
    }

    @Test func titleIsCleaned() {
        let groups = [[Entry(identifier: "icy/StreamTitle", value: "StreamTitle='  A  -  B ';")]]
        #expect(StreamMetadataNormalizer.title(from: groups) == "A - B")
    }

    @Test(arguments: [
        [[Entry]](),
        [[]],
        [[Entry(identifier: "icy/StreamTitle", value: nil)]],
        [[Entry(identifier: "icy/StreamTitle", value: "-"), Entry(identifier: "common/title", value: "  ")]],
        [[Entry(identifier: "icy/StreamTitle", value: "StreamTitle='';StreamUrl='';")]]
    ])
    func returnsNilWhenNothingIsUsable(groups: [[Entry]]) {
        #expect(StreamMetadataNormalizer.title(from: groups) == nil)
    }

    @Test func stripsIcyWrapper() {
        #expect(StreamMetadataNormalizer.clean("StreamTitle='A - B';StreamUrl='';") == "A - B")
    }

    @Test func stripsIcyWrapperKeepingInnerApostrophes() {
        #expect(StreamMetadataNormalizer.clean("StreamTitle='Don't Stop';StreamUrl='';") == "Don't Stop")
    }

    @Test func trimsAndCollapsesWhitespace() {
        #expect(StreamMetadataNormalizer.clean("  A \n -  B\t") == "A - B")
    }

    @Test(arguments: ["", "-", " - ", "Unknown", "http://x", "https://example.com/stream.mp3"])
    func rejectsPlaceholders(raw: String) {
        #expect(StreamMetadataNormalizer.clean(raw) == nil)
    }

    @Test func truncatesToMaximumLength() throws {
        let cleaned = try #require(StreamMetadataNormalizer.clean(String(repeating: "a", count: 1000)))
        #expect(cleaned.count == StreamMetadataNormalizer.maximumLength)
    }

    @Test func truncationCutsOnCharacterBoundary() throws {
        let grapheme: Character = "👍🏽"
        let cleaned = try #require(StreamMetadataNormalizer.clean(String(repeating: grapheme, count: 1000)))
        #expect(cleaned.count == StreamMetadataNormalizer.maximumLength)
        #expect(cleaned.allSatisfy { $0 == grapheme })
    }

    @Test func ignoresControlCharacters() {
        #expect(StreamMetadataNormalizer.clean("A\u{0}B") == "AB")
    }

    @Test func keepsOrdinaryTitleUnchanged() {
        #expect(StreamMetadataNormalizer.clean("Daft Punk - One More Time") == "Daft Punk - One More Time")
    }
}
