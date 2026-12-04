//
//  OnlyWidget.swift
//  OnlyWidget
//
//  Created by Jacklandrin on 2024/2/4.
//

import WidgetKit
import SwiftUI
import Switches

struct OnlyWidgetBuiltInProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> OnlySwitchBuiltInEntry {
        .init(
            date: .now,
            builtInSwitchType: .darkMode,
            id: String(SwitchType.darkMode.legacyIdentifier)
        )
    }

    func snapshot(for configuration: SelectBuiltInSwitchesIntent, in context: Context) async -> OnlySwitchBuiltInEntry {
        guard let selection = configuration.builtInSwitch else { return placeholder(in: context) }
        let snapshot = await WidgetSwitchStatus.read(WidgetSwitchStatus.builtInKind)
        return .init(
            date: .now, builtInSwitchType: selection.type, id: selection.id,
            switchState: snapshot?.state(for: selection.id, at: .now)
        )
    }

    func timeline(for configuration: SelectBuiltInSwitchesIntent, in context: Context) async -> Timeline<OnlySwitchBuiltInEntry> {
        guard let type = configuration.builtInSwitch?.type,
              let id = configuration.builtInSwitch?.id
        else {
            return Timeline(entries: [], policy: .never)
        }
        let now = Date.now
        let snapshot = await WidgetSwitchStatus.read(WidgetSwitchStatus.builtInKind)
        let entry = OnlySwitchBuiltInEntry(
            date: now, builtInSwitchType: type, id: id,
            switchState: snapshot?.state(for: id, at: now)
        )
        guard type.barInfo().controlType != .Button else {
            return Timeline(entries: [entry], policy: .never)
        }
        var entries = [entry]
        if let expiry = snapshot?.expiresAt, expiry > now {
            entries.append(.init(date: expiry, builtInSwitchType: type, id: id, switchState: .unknown))
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(1_800)))
    }
}

struct OnlySwitchBuiltInEntry: TimelineEntry {
    let date: Date
    let builtInSwitchType: SwitchType
    let id: String
    var switchState: WidgetSwitchState? = nil
}

struct OnlyWidgetBuiltInEntryView: View {
    var entry: OnlyWidgetBuiltInProvider.Entry
    var body: some View {
        let info = entry.builtInSwitchType.barInfo()
        let state = info.controlType == .Button ? nil : entry.switchState ?? .unknown
        SmallWidget(
            id: entry.id,
            title: info.title,
            image: state == .off ? info.offImage ?? info.onImage : info.onImage,
            switchState: state
        )
    }
}

public struct OnlyWidgetBuildIn: Widget {
    let kind = WidgetSwitchStatus.builtInKind

    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectBuiltInSwitchesIntent.self,
            provider: OnlyWidgetBuiltInProvider()
        ) { entry in
            OnlyWidgetBuiltInEntryView(entry: entry)
                .containerBackground(.fill.quaternary, for: .widget)
        }
        .supportedFamilies([.systemSmall])
        .configurationDisplayName("Only Widget - BuiltIn".localized())
        .description("Widgets can control the built-in switches".localized())
        .contentMarginsDisabled()
    }
}
