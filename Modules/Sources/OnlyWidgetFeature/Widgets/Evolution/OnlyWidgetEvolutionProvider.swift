//
//  OnlyWidgetEvolutionProvider.swift
//  OnlyWidgetExtension
//
//  Created by Jacklandrin on 2024/6/9.
//

import Extensions
import WidgetKit
import SwiftUI

struct OnlyWidgetEvolutionProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> OnlyWidgetEvolutionEntry {
        .init(date: .now, content: .init(id: UUID(), title: "Evolution", imageName: "lightswitch.on.square"))
    }

    func snapshot(for configuration: SelectEvolutionIntent, in context: Context) async -> OnlyWidgetEvolutionEntry {
        guard let evolution = configuration.evolution else { return placeholder(in: context) }
        let snapshot = await WidgetSwitchStatus.read(WidgetSwitchStatus.evolutionKind)
        return .init(date: .now, content: evolution, switchState: snapshot?.state(for: evolution.id.uuidString, at: .now))
    }

    func timeline(for configuration: SelectEvolutionIntent, in context: Context) async -> Timeline<OnlyWidgetEvolutionEntry> {
        let now = Date.now
        guard let evolution = configuration.evolution, evolution.supportsStatus else {
            return Timeline(entries: [.init(date: now, content: configuration.evolution)], policy: .never)
        }
        let snapshot = await WidgetSwitchStatus.read(WidgetSwitchStatus.evolutionKind)
        var entries = [OnlyWidgetEvolutionEntry(
            date: now, content: evolution, switchState: snapshot?.state(for: evolution.id.uuidString, at: now)
        )]
        if let expiry = snapshot?.expiresAt, expiry > now {
            entries.append(.init(date: expiry, content: evolution, switchState: .unknown))
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(1_800)))
    }
}

struct OnlyWidgetEvolutionEntry: TimelineEntry {
    let date: Date
    let content: EvolutionWidgetModel?
    var switchState: WidgetSwitchState? = nil
}

struct OnlyWidgetEvolutionEntryView: View {
    var entry: OnlyWidgetEvolutionProvider.Entry
    var body: some View {
        if let evolution = entry.content {
            SmallWidget(
                type: .evolution,
                id: evolution.id.uuidString,
                title: evolution.title,
                image: NSImage(systemSymbolName: evolution.imageName ?? "lightswitch.on.square"),
                switchState: evolution.supportsStatus ? entry.switchState ?? .unknown : nil
            )
        } else {
            ErrorView(unitType: .evolution)
        }
    }
}

public struct OnlyWidgetEvolution: Widget {
    let kind = WidgetSwitchStatus.evolutionKind

    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectEvolutionIntent.self,
            provider: OnlyWidgetEvolutionProvider()
        ) { entry in
            OnlyWidgetEvolutionEntryView(entry: entry)
                .containerBackground(.fill.quaternary, for: .widget)
        }
        .supportedFamilies([.systemSmall])
        .configurationDisplayName("Only Widget - Evolution".localized())
        .description("Widgets can control the evolution switches".localized())
        .contentMarginsDisabled()
    }
}
