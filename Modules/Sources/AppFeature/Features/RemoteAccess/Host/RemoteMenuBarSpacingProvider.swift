import ComposableArchitecture
import Foundation
import MenuBarSpacing
import RemoteCore

/// Bridges the session-retained spacing store to remote peers. A subscribed peer counts as a store host,
/// so the Mac reads the spacing and looks for apps only while someone is looking.
///
/// A peer can never relaunch OnlySwitch or open a permission prompt: both need someone at the Mac.
@MainActor
final class RemoteMenuBarSpacingProvider {
    static let shared = RemoteMenuBarSpacingProvider(store: SettingsVM.shared.menuBarSpacingStore)

    private static let maximumApps = 64

    private let store: StoreOf<MenuBarSpacingFeature>
    private let pollInterval: Duration
    private var revision: UInt64 = 0
    /// Commands accepted, and those among them after which the app list has to be found again. A stream
    /// publishes after each, because a command can finish within one poll and leave the state as it was.
    private var commands: UInt64 = 0
    private var listCommands: UInt64 = 0

    init(store: StoreOf<MenuBarSpacingFeature>, pollInterval: Duration = .milliseconds(400)) {
        self.store = store
        self.pollInterval = pollInterval
    }

    /// - Parameter isAwaitingList: A command just asked for a new list, so it counts as updating even
    ///   when that has already happened.
    func currentSnapshot(isAwaitingList: Bool = false) -> RemoteMenuBarSpacingSnapshot {
        revision &+= 1
        return Self.remoteSnapshot(from: store.state, revision: revision, isAwaitingList: isAwaitingList)
    }

    func snapshots(hostID: UUID) -> AsyncStream<RemoteMenuBarSpacingSnapshot> {
        // One registration per stream: the end of an older stream of the same peer arrives late, and must
        // not take the newer one's host with it.
        let registration = UUID()
        let commandsAtStart = commands
        let listCommandsAtStart = listCommands
        return AsyncStream { continuation in
            store.send(.appeared(hostID: registration))
            // The task alone owns the host registration, so it is released exactly once when the loop
            // ends (consumer cancelled/terminated, or provider gone), even if cancelled while sleeping.
            let task = Task { @MainActor [weak self, store, pollInterval] in
                var last: RemoteMenuBarSpacingSnapshot?
                var seenCommands = commandsAtStart
                var seenListCommands = listCommandsAtStart
                // `guard let self` per iteration so the loop ends once the provider is gone.
                while !Task.isCancelled {
                    guard let self else { break }
                    // Compared without a revision, which differs every time.
                    let next = Self.remoteSnapshot(from: store.state, revision: 0)
                    // Until the spacing is read, the store holds a default that is not the Mac's value.
                    if store.isLoaded {
                        // The phone waits for "updating" and then a settled list. The stream sends both
                        // itself: a push can overtake the command's reply, which is then dropped as old.
                        let marksUpdate = seenListCommands != self.listCommands && next.isUpdatingApps == false
                        if marksUpdate { continuation.yield(self.currentSnapshot(isAwaitingList: true)) }
                        if marksUpdate || next != last || seenCommands != self.commands {
                            continuation.yield(self.currentSnapshot())
                            last = next
                        }
                        seenCommands = self.commands
                        seenListCommands = self.listCommands
                    }
                    try? await Task.sleep(for: pollInterval)
                }
                // Does not stop a run: the store and the restarter follow it to its end.
                store.send(.disappeared(hostID: registration))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func perform(_ command: RemoteMenuBarSpacingCommand) throws(RemoteProtocolError) -> RemoteMenuBarSpacingSnapshot {
        guard store.isLoaded else {
            throw RemoteProtocolError(code: .controlUnavailable, message: "The menu bar spacing is not known yet")
        }
        switch command {
        case let .setSpacing(spacing):
            guard MenuBarSpacingLimits.range.contains(spacing) else {
                throw RemoteProtocolError(code: .executionFailed, message: "The spacing must be from 0 to 24")
            }
            // Ignored by the store during a run; the reply then carries the unchanged spacing.
            store.send(.spacingChanged(Double(spacing)))
        case .reset:
            store.send(.resetTapped)
        case .refreshApps:
            store.send(.refresh)
        case let .apply(appIDs):
            store.send(.applyRequested(ids: try restartableIDs(appIDs)))
        }
        let changesList = if case .apply = command { false } else { true }
        commands &+= 1
        if changesList { listCommands &+= 1 }
        return currentSnapshot(isAwaitingList: changesList)
    }

    /// The requested apps that this Mac offers to peers right now, each once.
    private func restartableIDs(_ requested: [String]) throws(RemoteProtocolError) -> [String] {
        guard requested.count <= Self.maximumApps else {
            throw RemoteProtocolError(code: .executionFailed, message: "Too many apps")
        }
        guard store.isApplying == false else {
            throw RemoteProtocolError(code: .controlUnavailable, message: "Apps are already being reopened")
        }
        // The ids and pending marks the phone saw may belong to an earlier spacing.
        guard store.isUpdatingApps == false else {
            throw RemoteProtocolError(code: .controlUnavailable, message: "The list of apps is being updated")
        }
        var offered = Set(Self.remoteSnapshot(from: store.state, revision: 0).apps.map(\.id))
        let ids = requested.filter { offered.remove($0) != nil }
        guard ids.isEmpty == false else {
            throw RemoteProtocolError(code: .controlNotFound, message: "These apps are no longer running")
        }
        return ids
    }

    private static func remoteSnapshot(
        from state: MenuBarSpacingFeature.State, revision: UInt64, isAwaitingList: Bool = false
    ) -> RemoteMenuBarSpacingSnapshot {
        // Restarting a VPN or network app could cut the connection the command came through.
        let offered = state.owners.apps.filter { MenuBarSpacingCare.isConnection(bundleID: $0.bundleID) == false }
        let withheld = state.owners.apps.filter { MenuBarSpacingCare.isConnection(bundleID: $0.bundleID) }.map(\.name)
        let results = state.report?.results ?? [:]
        let problems = results.filter { $0.value == .stillRunning || $0.value == .couldNotReopen }
        return .init(
            revision: revision,
            spacing: state.spacing,
            appsStatus: .init(state.owners.status),
            apps: offered.map {
                .init(id: $0.id, name: $0.name, hasDockIcon: $0.hasDockIcon, isPending: $0.isPending,
                      needsCare: $0.needsCare)
            },
            manualNames: sorted(Set(state.owners.manualNames + withheld)),
            ownAppIsPending: state.ownAppIsPending,
            isApplying: state.isApplying,
            completed: results.count,
            total: state.report?.total ?? 0,
            problems: sorted(problems.keys.compactMap { state.reportNames[$0] }),
            isUpdatingApps: state.isUpdatingApps || isAwaitingList,
            saveFailed: state.saveFailed
        )
    }

    private static func sorted(_ names: some Sequence<String>) -> [String] {
        names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

private extension RemoteMenuBarSpacingSnapshot.AppsStatus {
    init(_ status: MenuBarSpacingOwners.Status) {
        switch status {
        case .notScanned: self = .notScanned
        case .needsAccessibility: self = .needsAccessibility
        case .complete: self = .complete
        case .incomplete: self = .incomplete
        }
    }
}
