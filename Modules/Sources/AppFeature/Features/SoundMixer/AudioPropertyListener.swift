import CoreAudio
import os

/// Observes properties of one audio object until it is released.
///
/// Never on the main queue: when a device disappears, CoreAudio waits for its listeners while it holds a lock.
/// AVFoundation, once it has used a microphone, takes the same lock on the main thread at that moment, and the app would
/// hang forever. So `onChange` runs on CoreAudio's own thread and must return at once.
///
/// Not `AudioObjectAddPropertyListenerBlock`: Swift makes a new block for each call, so removing one never finds it.
final class AudioPropertyListener: Sendable {
    private struct Registry {
        var last = 0
        var handlers: [Int: @Sendable () -> Void] = [:]
    }

    /// CoreAudio gets a number instead of a reference, so a call that is still under way after the removal finds nothing.
    private static let registry = OSAllocatedUnfairLock(initialState: Registry())
    private static let callback: AudioObjectPropertyListenerProc = { _, _, _, number in
        let number = Int(bitPattern: number)
        let onChange = registry.withLock { $0.handlers[number] }
        onChange?()
        return noErr
    }

    private let object: AudioObjectID
    private let addresses: [AudioObjectPropertyAddress]
    private let number: Int

    init(_ object: AudioObjectID, _ addresses: [AudioObjectPropertyAddress], onChange: @escaping @Sendable () -> Void) {
        self.object = object
        self.addresses = addresses
        number = Self.registry.withLock { registry in
            registry.last += 1
            registry.handlers[registry.last] = onChange
            return registry.last
        }
        for var address in addresses {
            AudioObjectAddPropertyListener(object, &address, Self.callback, UnsafeMutableRawPointer(bitPattern: number))
        }
    }

    deinit {
        let number = number
        Self.registry.withLock { _ = $0.handlers.removeValue(forKey: number) }
        for var address in addresses {
            AudioObjectRemovePropertyListener(object, &address, Self.callback, UnsafeMutableRawPointer(bitPattern: number))
        }
    }
}
