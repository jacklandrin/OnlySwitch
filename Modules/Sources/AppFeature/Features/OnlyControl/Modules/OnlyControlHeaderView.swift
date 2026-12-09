import ComposableArchitecture
import Extensions
import OnlyControl
import SwiftUI
import Utilities

/// Time, date, Pomodoro countdown, AirPods battery and the edit button.
struct OnlyControlHeaderView: View {
    let store: StoreOf<OnlyControlReducer>
    @ObservedObject private var languageManager = LanguageManager.sharedManager

    var body: some View {
        WithPerceptionTracking {
            HStack(alignment: .top, spacing: 16) {
                clock
                Spacer(minLength: 16)
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 12) {
                        TimerCountDownView(ptswitch: PomodoroTimerSwitch.shared, showImage: true)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        editButton
                    }
                    if store.isAirPodsConnected && !store.airPodsLevels.isEmpty {
                        AirPodsBatteryGaugeView(levels: store.airPodsLevels)
                            .fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// `.everyMinute` fires on the minute boundary, unlike a free-running 60 s timer.
    private var clock: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date, style: .time)
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .environment(\.locale, Locale(identifier: languageManager.currentLang))
        }
        .layoutPriority(1)
    }

    @ViewBuilder
    private var editButton: some View {
        if store.layout.isEditing {
            Button("Done".localized()) { store.send(.layout(.doneTapped)) }
                .buttonStyle(.borderedProminent)
        } else if store.layout.canEnterEditMode {
            Button("Edit Controls".localized(), systemImage: "slider.horizontal.3") {
                store.send(.layout(.editTapped))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.title3)
            .help("Edit Controls".localized())
        }
    }
}
