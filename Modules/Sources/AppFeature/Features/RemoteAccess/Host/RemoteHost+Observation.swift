import Foundation
import RemoteCore

extension RemoteHost {
    func listenerFailed(generation: UInt64) async {
        guard lifecycle.isActive(generation: generation) else { return }
        let sessionIDs = lifecycle.fail(generation: generation)
        let peers = sessionIDs.compactMap { sessions.removeValue(forKey: $0) }
        listener?.cancel()
        listener = nil
        configuration = nil
        if pairing != nil { cancelPairing() }
        publish(.connectionCountChanged(0))
        publish(.statusChanged(.failed("Remote access could not start")))
        for peer in peers { await peer.close() }
        await statusScheduler.stop()
        await catalogMonitor.setAuthenticatedSessionCount(0)
    }

    func startCatalogObservationIfNeeded() {
        guard catalogMonitorTask == nil else { return }
        let changes = catalogMonitor.changes
        catalogMonitorTask = Task { [weak self] in
            for await snapshot in changes {
                guard Task.isCancelled == false else { return }
                await self?.broadcastCatalogChange(snapshot.revision)
            }
        }
    }

    private func broadcastCatalogChange(_ revision: UInt64) async {
        for (id, peer) in Array(sessions) {
            do {
                try await peer.catalogDidChange(revision: revision)
            } catch {
                await evictSession(id)
            }
        }
    }
}
