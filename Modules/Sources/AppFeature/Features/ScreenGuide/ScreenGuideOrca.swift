import AppKit
import Dependencies
import Extensions
import Foundation
import ScreenGuide
import Security

/// Orca's own command line tool, with three fixed commands. There is no way to run any other.
struct ScreenGuideOrca: Sendable {
    typealias Runner = @Sendable (_ executable: URL, _ arguments: [String], _ environment: [String: String], Duration) async throws -> BoundedCommandResult

    static let bundleID = "com.stablyai.orca"
    static let requirement = #"identifier "com.stablyai.orca" and anchor apple generic and certificate leaf[subject.OU] = "6CX3WHS9HZ""#
    private static let listLimit: Duration = .seconds(10)
    /// A big project takes long to copy.
    private static let createLimit: Duration = .seconds(120)

    /// Where the app is, or nil.
    var locate: @Sendable () -> URL?
    var isSigned: @Sendable (URL) async -> Bool
    var run: Runner

    static let live = Self(
        locate: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) },
        isSigned: { await hasValidSignature($0) },
        run: { try await BoundedCommandRunner.run(executable: $0, arguments: $1, environment: $2, directory: URL(filePath: "/"), timeout: $3) }
    )

    func isAvailable() async -> Bool { await tool() != nil }

    func targets() async -> Result<ScreenGuideDelegateTargets, ScreenGuideDelegateFailure> {
        async let setups: Reply<Setups> = ask(["project", "setups", "--json"])
        async let installed: Reply<Installed> = ask(["agent", "installed", "--json"])
        switch await (setups, installed) {
        case let (.result(setups), .result(installed)):
            return .success(ScreenGuideDelegateTargets(
                projects: setups.setups.filter { $0.kind == "git" && $0.hostId == "local" && $0.setupState == "ready" && !$0.id.isEmpty }
                    .map { ScreenGuideDelegateProject(id: $0.id, name: ScreenGuideVisibleText.line($0.displayName)) },
                agents: installed.agents.filter { !$0.id.isEmpty }
                    .map { ScreenGuideDelegateAgent(id: $0.id, name: ScreenGuideVisibleText.line($0.name), isDefault: $0.default ?? false) }
            ))
        case let (.failed(failure), _), let (_, .failed(failure)): return .failure(failure)
        case let (.error(error), _), let (_, .error(error)): return .failure(error.code == "runtime_unavailable" ? .notRunning : .refused)
        }
    }

    func create(_ order: ScreenGuideDelegateOrder) async -> ScreenGuideDelegateFailure? {
        // With "=", a value that begins with "--" is still a value.
        let reply: Reply<Created> = await ask([
            "worktree", "create", "--project-host-setup=\(order.projectID)", "--name=\(order.name)", "--agent=\(order.agentID)",
            "--prompt=\(order.text)", "--no-parent", "--json",
        ], limit: Self.createLimit)
        switch reply {
        case let .result(created):
            return ["journaled", "handed-to-terminal"].contains(created.launch?.prompt?.outcome) ? nil : .unknown
        case let .failed(failure): return failure
        case let .error(error):
            // The same codes stand for a request that never left and for a reply that was lost. Orca also uses `invalid_argument` and
            // `selector_not_found` in many places, so they do not prove that nothing was created.
            if error.data?.requestSent == false { return error.code == "runtime_unavailable" ? .notRunning : .refused }
            if error.message == Self.setupRefusal { return .needsSetup }
            return error.code == "incompatible_runtime" ? .refused : .unknown
        }
    }

    /// The project wants to be asked about its setup script each time. Orca says so before it creates anything.
    private static let setupRefusal = "Setup decision required for this repository"

    // MARK: Running

    private enum Reply<Value: Decodable & Sendable>: Sendable {
        case result(Value)
        case error(Failure)
        case failed(ScreenGuideDelegateFailure)
    }

    private struct Failure: Decodable, Sendable {
        struct Details: Decodable, Sendable { var requestSent: Bool? }
        var code: String
        var message: String
        var data: Details?
        private enum CodingKeys: String, CodingKey { case code, message, data }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            code = try container.decode(String.self, forKey: .code)
            message = (try? container.decodeIfPresent(String.self, forKey: .message)) ?? ""
            data = try? container.decodeIfPresent(Details.self, forKey: .data)
        }
    }

    private struct Wire<Value: Decodable & Sendable>: Decodable {
        var result: Value?
        var error: Failure?
        private enum CodingKeys: String, CodingKey { case ok, result, error }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if try container.decode(Bool.self, forKey: .ok) {
                result = try container.decode(Value.self, forKey: .result)
            } else {
                error = try container.decode(Failure.self, forKey: .error)
            }
        }
    }

    private struct Setups: Decodable, Sendable {
        struct Setup: Decodable, Sendable { var id, displayName, kind, hostId, setupState: String }
        var setups: [Setup]
    }
    private struct Installed: Decodable, Sendable {
        struct Agent: Decodable, Sendable { var id, name: String; var `default`: Bool? }
        var agents: [Agent]
    }
    private struct Created: Decodable, Sendable {
        struct Launch: Decodable, Sendable { var prompt: Prompt? }
        struct Prompt: Decodable, Sendable { var outcome: String }
        var launch: Launch?
    }

    /// Never one from `PATH`, and only while the app around it is signed by its makers.
    private func tool() async -> URL? {
        guard let app = locate(), await isSigned(app) else { return nil }
        return app.appendingPathComponent("Contents/Resources/bin/orca")
    }

    private func ask<Value: Decodable & Sendable>(_ arguments: [String], limit: Duration = listLimit) async -> Reply<Value> {
        // Directly before each command.
        guard let tool = await tool() else { return .failed(.notInstalled) }
        let output: BoundedCommandResult
        do {
            output = try await run(tool, arguments, Self.environment, limit)
        } catch BoundedCommandFailure.unavailable {
            return .failed(.notInstalled)
        } catch {
            return .failed(.unknown)
        }
        guard let wire = try? JSONDecoder().decode(Wire<Value>.self, from: Data(output.stdout.utf8)) else { return .failed(.unknown) }
        if let result = wire.result { return .result(result) }
        return wire.error.map(Reply.error) ?? .failed(.unknown)
    }

    /// Nothing is inherited: a variable of Orca's own could lead to another host.
    static let environment = [
        "HOME": NSHomeDirectory(), "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin",
    ]

    /// Reads the whole app, so never on the main thread.
    @concurrent static func hasValidSignature(_ app: URL) async -> Bool {
        var code: SecStaticCode?
        var rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, [], rule) == errSecSuccess
    }
}

extension ScreenGuideDelegateClient {
    static let app = live(.live, defaults: .standard)

    static func live(_ orca: ScreenGuideOrca, defaults: UserDefaults) -> Self {
        // `UserDefaults` is documented as thread-safe but not declared `Sendable`.
        let defaults = UncheckedSendable(defaults)
        let key = UserDefaults.Key.screenGuideDelegate
        return Self(
            isOn: { defaults.value.bool(forKey: key) },
            setIsOn: { defaults.value.set($0, forKey: key) },
            isAvailable: { await orca.isAvailable() },
            targets: { await orca.targets() },
            create: { await orca.create($0) },
            openOrca: {
                guard let app = orca.locate(), await orca.isSigned(app) else { return }
                _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            }
        )
    }
}
