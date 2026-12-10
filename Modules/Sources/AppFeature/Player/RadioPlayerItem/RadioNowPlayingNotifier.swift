import Combine
import Extensions
import Foundation
import Switches

/// Posts the "Now Playing" notice when the radio's station or track changes, as decided by
/// `RadioNotificationPolicy`.
@MainActor
final class RadioNowPlayingNotifier {
    typealias Notify = @MainActor (RadioNotificationPolicy.Notice) async -> Void

    static let shared = RadioNowPlayingNotifier(
        radio: { RadioStationSwitch.shared.radio },
        policy: {
            RadioNotificationPolicy(notifyStationChange: Preferences.shared.allNotificationChangingStation,
                                    notifyTrackChange: Preferences.shared.allNotificationTrack)
        },
        notify: { notice in
            _ = try? await displayNotificationCMD(title: "Now Playing".localized(),
                                                  content: notice.content,
                                                  subtitle: notice.subtitle).runAppleScript()
        }
    )

    private let radio: () -> RadioPlaybackController
    private let policy: () -> RadioNotificationPolicy
    private let notify: Notify
    private var subscription: AnyCancellable?
    private var previous: RadioPlayerItem?

    init(radio: @escaping () -> RadioPlaybackController,
         policy: @escaping () -> RadioNotificationPolicy,
         notify: @escaping Notify) {
        self.radio = radio
        self.policy = policy
        self.notify = notify
    }

    /// Idempotent; call once the app has launched.
    func start() {
        guard subscription == nil else { return }
        let controller = radio()
        previous = controller.item
        // `@Published` emits before the property changes, so the previous value is tracked here.
        subscription = controller.$item.sink { [weak self] new in
            guard let self else { return }
            if let old = previous, let notice = policy().notice(from: old, to: new) {
                let notify = notify
                Task { @MainActor in await notify(notice) }
            }
            previous = new
        }
    }
}
