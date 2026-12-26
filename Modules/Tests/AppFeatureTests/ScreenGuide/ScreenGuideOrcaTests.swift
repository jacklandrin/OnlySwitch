import ComposableArchitecture
import Extensions
import Foundation
import Testing
@testable import AppFeature
@testable import ScreenGuide

/// Orca's command line tool, played by the test. Nothing is started.
struct ScreenGuideOrcaTests {
    private struct Call: Equatable { var tool: String, arguments: [String], environment: [String: String], limit: Duration }
    private let calls = LockIsolated<[Call]>([])
    private let order = ScreenGuideDelegateOrder(name: "fix-abcd", text: "--activate\nFix it; $(rm)", projectID: "-p", agentID: "codex")

    private func orca(isSigned: Bool = true, answer: @escaping @Sendable ([String]) throws -> String) -> ScreenGuideOrca {
        ScreenGuideOrca(locate: { URL(filePath: "/Apps/Orca.app") }, isSigned: { _ in isSigned }, run: { [calls] tool, arguments, environment, limit in
            calls.withValue { $0.append(Call(tool: tool.path, arguments: arguments, environment: environment, limit: limit)) }
            return BoundedCommandResult(exitCode: 0, stdout: try answer(arguments))
        })
    }

    private static let setups = #"""
    {"id":"1","ok":true,"result":{"setups":[
    {"id":"a","displayName":"One\u202e","kind":"git","hostId":"local","setupState":"ready","path":"/x"},
    {"id":"b","displayName":"Folder","kind":"folder","hostId":"local","setupState":"ready"},
    {"id":"c","displayName":"Far","kind":"git","hostId":"ssh:1","setupState":"ready"},
    {"id":"d","displayName":"Unready","kind":"git","hostId":"local","setupState":"pending"}]}}
    """#
    private static let agents = #"{"ok":true,"result":{"agents":[{"id":"claude","name":"Claude","default":true},{"id":"codex","name":"Codex"}]}}"#

    @Test func onlyReadyProjectsOnThisMacAreOffered() async throws {
        let targets = try await orca { $0[0] == "project" ? Self.setups : Self.agents }.targets().get()
        #expect(targets.projects == [ScreenGuideDelegateProject(id: "a", name: "One")])
        #expect(targets.agents.map(\.id) == ["claude", "codex"] && targets.agents.map(\.isDefault) == [true, false])
        #expect(Set(calls.value.map(\.arguments)) == [["project", "setups", "--json"], ["agent", "installed", "--json"]])
        for call in calls.value {
            #expect(call.tool == "/Apps/Orca.app/Contents/Resources/bin/orca")
            // Nothing inherited, above all nothing of Orca's own.
            #expect(Set(call.environment.keys) == ["HOME", "USER", "TMPDIR", "PATH"] && call.environment["PATH"] == "/usr/bin:/bin")
        }
    }

    /// The text cannot become an option of its own.
    @Test func theCommandIsFixed() async {
        let result = await orca { _ in #"{"ok":true,"result":{"launch":{"prompt":{"outcome":"journaled"}}}}"# }.create(order)
        #expect(result == nil)
        #expect(calls.value.map(\.arguments) == [[
            "worktree", "create", "--project-host-setup=-p", "--name=fix-abcd", "--agent=codex", "--prompt=--activate\nFix it; $(rm)", "--no-parent", "--json",
        ]])
        #expect(calls.value.first?.limit == .seconds(120))
    }

    @Test(arguments: [
        (#"{"ok":true,"result":{"launch":{"prompt":{"outcome":"handed-to-terminal"}}}}"#, nil),
        (#"{"ok":true,"result":{"launch":{"prompt":{"outcome":"lost"}}}}"#, .unknown),
        (#"{"ok":true,"result":{"launch":{}}}"#, .unknown), (#"{"ok":true,"result":{}}"#, .unknown), ("", .unknown), ("{", .unknown),
        (#"{"ok":false,"error":{"code":"incompatible_runtime","message":"m"}}"#, .refused),
        (#"{"ok":false,"error":{"code":"invalid_argument","message":"m","data":{"requestSent":false}}}"#, .refused),
        // Used all over Orca, so they do not tell when it happened.
        (#"{"ok":false,"error":{"code":"invalid_argument","message":"m"}}"#, .unknown),
        (#"{"ok":false,"error":{"code":"selector_not_found","message":"m"}}"#, .unknown),
        (#"{"ok":false,"error":{"code":"runtime_error","message":"Setup decision required for this repository","data":{"nextSteps":[]}}}"#, .needsSetup),
        (#"{"ok":false,"error":{"code":"runtime_unavailable","message":"m","data":{"requestSent":false}}}"#, .notRunning),
        // Orca uses the same code when the connection breaks after the request.
        (#"{"ok":false,"error":{"code":"runtime_unavailable","message":"m"}}"#, .unknown),
        (#"{"ok":false,"error":{"code":"runtime_timeout","message":"m"}}"#, .unknown),
        (#"{"ok":false,"error":{"code":"agent_session_operation_unknown","message":"m","data":{"launchOutcome":"unknown"}}}"#, .unknown),
        (#"{"ok":false,"error":{"code":"something_new","message":"m"}}"#, .unknown),
    ] as [(String, ScreenGuideDelegateFailure?)])
    func onlyAClearAnswerIsOne(reply: String, expected: ScreenGuideDelegateFailure?) async {
        #expect(await orca { _ in reply }.create(order) == expected)
        #expect(calls.value.count == 1)
    }

    @Test func aTimeLimitIsUnclearAndAMissingToolIsNot() async {
        #expect(await orca { _ in throw BoundedCommandFailure.timedOut }.create(order) == .unknown)
        #expect(await orca { _ in throw BoundedCommandFailure.outputLimit }.create(order) == .unknown)
        #expect(await orca { _ in throw BoundedCommandFailure.unavailable }.create(order) == .notInstalled)
    }

    @Test func listsTellThatOrcaIsNotRunning() async {
        let result = await orca { _ in #"{"ok":false,"error":{"code":"runtime_unavailable","message":"m"}}"# }.targets()
        #expect(result == .failure(.notRunning))
    }

    @Test func withoutAValidSignatureNothingIsRun() async {
        let fake = orca(isSigned: false) { _ in Self.agents }
        #expect(await !fake.isAvailable())
        #expect(await fake.targets() == .failure(.notInstalled))
        #expect(await fake.create(order) == .notInstalled)
        #expect(calls.value.isEmpty)
        // Signed, but by somebody else.
        #expect(await !ScreenGuideOrca.hasValidSignature(URL(filePath: "/System/Applications/Calculator.app")))
        #expect(await !ScreenGuideOrca.hasValidSignature(URL(filePath: "/nowhere/Orca.app")))
    }

    @Test func theSettingIsOffAndNotExported() throws {
        let defaults = try #require(UserDefaults(suiteName: "ScreenGuideOrcaTests"))
        defer { defaults.removePersistentDomain(forName: "ScreenGuideOrcaTests") }
        let client = ScreenGuideDelegateClient.live(orca { _ in "" }, defaults: defaults)
        #expect(!client.isOn())
        client.setIsOn(true)
        #expect(client.isOn())
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideDelegate))
    }
}
