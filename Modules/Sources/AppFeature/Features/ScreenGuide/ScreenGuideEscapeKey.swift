import KeyboardShortcuts

/// Takes Escape from every app, only while a run is under way. Nothing is stored.
@MainActor
final class ScreenGuideEscapeKey {
    private var task: Task<Void, Never>?

    var isListening: Bool { task != nil }

    func start(_ onPress: @escaping @MainActor () -> Void) {
        guard task == nil else { return }
        task = Task {
            for await event in KeyboardShortcuts.events(for: .init(.escape)) where event == .keyDown { onPress() }
        }
    }

    /// Ending the stream unregisters the key.
    func stop() {
        task?.cancel()
        task = nil
    }
}
