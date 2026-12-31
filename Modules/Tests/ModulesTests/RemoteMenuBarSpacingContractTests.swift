import Foundation
import Testing
@testable import RemoteCore

struct RemoteMenuBarSpacingContractTests {
    private static let app = RemoteMenuBarSpacingApp(id: "com.example.craft|2|20", name: "Craft", hasDockIcon: true, isPending: true)
    private static let snapshot = RemoteMenuBarSpacingSnapshot(
        revision: 7, spacing: 10, appsStatus: .incomplete, apps: [app], manualNames: ["Helper"],
        ownAppIsPending: true, isApplying: true, completed: 1, total: 3, problems: ["Zoom"]
    )

    @Test(arguments: [
        RemoteMessage.menuBarSpacingSubscriptionUpdate(true),
        .menuBarSpacingSubscriptionUpdate(false),
        .menuBarSpacingSnapshot(snapshot),
        .menuBarSpacingCommand(.setSpacing(8)),
        .menuBarSpacingCommand(.reset),
        .menuBarSpacingCommand(.refreshApps),
        .menuBarSpacingCommand(.apply(appIDs: ["com.example.craft|2|20", "b|1|2"])),
    ])
    func messagesRoundTrip(message: RemoteMessage) throws {
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test(arguments: [(-5, 0), (0, 0), (16, 16), (24, 24), (99, 24)])
    func spacingIsLimited(sent: Int, shown: Int) throws {
        #expect(Self.snapshot(spacing: sent).spacing == shown)
        let json = #"{"revision":1,"spacing":\#(sent)}"#
        #expect(try JSONDecoder().decode(RemoteMenuBarSpacingSnapshot.self, from: Data(json.utf8)).spacing == shown)
    }

    @Test func listsAndNamesAreLimited() {
        let long = String(repeating: "x", count: 500)
        #expect(RemoteMenuBarSpacingApp(id: "a", name: long, hasDockIcon: false, isPending: false).name.count == 120)

        let snapshot = Self.snapshot(
            apps: Array(repeating: Self.app, count: 70), names: Array(repeating: long, count: 70)
        )
        #expect(snapshot.apps.count == 64)
        #expect(snapshot.manualNames.count == 64)
        #expect(snapshot.problems.count == 64)
        #expect(snapshot.manualNames.allSatisfy { $0.count == 120 })
        #expect(snapshot.problems.allSatisfy { $0.count == 120 })
    }

    @Test(arguments: [(-1, -1, 0, 0), (5, 3, 3, 3), (1, 3, 1, 3)])
    func progressNeverPassesTheTotal(completed: Int, total: Int, shownCompleted: Int, shownTotal: Int) {
        let snapshot = Self.snapshot(completed: completed, total: total)
        #expect(snapshot.completed == shownCompleted)
        #expect(snapshot.total == shownTotal)
    }

    /// The whole message, as it arrives: an error here would close the session.
    @Test func aStatusFromANewerMacMeansNotScanned() throws {
        let json = try #require(String(data: JSONEncoder().encode(RemoteMessage.menuBarSpacingSnapshot(Self.snapshot)), encoding: .utf8))
        try #require(json.contains(#""incomplete""#))
        let newer = json.replacingOccurrences(of: #""incomplete""#, with: #""somethingNew""#)
        guard case let .menuBarSpacingSnapshot(decoded) = try JSONDecoder().decode(RemoteMessage.self, from: Data(newer.utf8)) else {
            Issue.record("Expected a snapshot")
            return
        }
        #expect(decoded.appsStatus == .notScanned)
        #expect(decoded.apps == [Self.app])
    }

    @Test func missingDetailsHaveQuietDefaults() throws {
        let json = #"{"revision":3,"spacing":8,"apps":[{"id":"a","name":"A"}],"somethingNew":1}"#
        let decoded = try JSONDecoder().decode(RemoteMenuBarSpacingSnapshot.self, from: Data(json.utf8))
        #expect(decoded == .init(
            revision: 3, spacing: 8, appsStatus: .notScanned,
            apps: [.init(id: "a", name: "A", hasDockIcon: false, isPending: false)], manualNames: [],
            ownAppIsPending: false, isApplying: false, completed: 0, total: 0, problems: []
        ))
    }

    @Test func theCareMarkRoundTripsAndDefaultsToFalse() throws {
        let app = RemoteMenuBarSpacingApp(id: "a", name: "A", hasDockIcon: false, isPending: true, needsCare: true)
        #expect(try JSONDecoder().decode(RemoteMenuBarSpacingApp.self, from: JSONEncoder().encode(app)).needsCare)
        let old = try JSONDecoder().decode(RemoteMenuBarSpacingApp.self, from: Data(#"{"id":"a","name":"A"}"#.utf8))
        #expect(old.needsCare == false)
    }

    @Test func theUpdatingAndFailureMarksRoundTripAndDefaultToFalse() throws {
        let marked = RemoteMenuBarSpacingSnapshot(
            revision: 1, spacing: 8, appsStatus: .complete, apps: [], manualNames: [], ownAppIsPending: false,
            isApplying: false, completed: 0, total: 0, problems: [], isUpdatingApps: true, saveFailed: true
        )
        let decoded = try JSONDecoder().decode(RemoteMenuBarSpacingSnapshot.self, from: JSONEncoder().encode(marked))
        #expect(decoded.isUpdatingApps)
        #expect(decoded.saveFailed)
        let old = try JSONDecoder().decode(RemoteMenuBarSpacingSnapshot.self, from: Data(#"{"revision":1,"spacing":8}"#.utf8))
        #expect(old.isUpdatingApps == false)
        #expect(old.saveFailed == false)
    }

    @Test func versionGate() throws {
        let old = RemoteProtocolVersion(major: 1, minor: 14)
        #expect(RemoteProtocolVersion.current == .init(major: 1, minor: 15))
        #expect(RemoteProtocolVersion.current.supportsMenuBarSpacingRemote)
        #expect(old.supportsMenuBarSpacingRemote == false)
        // Whichever side is older decides.
        #expect(try #require(RemoteProtocolVersion.current.negotiated(with: old)).supportsMenuBarSpacingRemote == false)
        #expect(try #require(old.negotiated(with: .current)).supportsMenuBarSpacingRemote == false)
    }

    private static func snapshot(
        spacing: Int = 10, apps: [RemoteMenuBarSpacingApp] = [], names: [String] = [], completed: Int = 0, total: Int = 0
    ) -> RemoteMenuBarSpacingSnapshot {
        .init(
            revision: 1, spacing: spacing, appsStatus: .complete, apps: apps, manualNames: names,
            ownAppIsPending: false, isApplying: false, completed: completed, total: total, problems: names
        )
    }
}
