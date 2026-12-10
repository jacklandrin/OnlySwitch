//
//  RadioPlayerItem.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/7/6.
//

import Foundation

/// The radio station shown and played by the app, as a plain value: no side effects, no preferences.
struct RadioPlayerItem: Equatable, Sendable {
    var id: UUID
    var title: String
    var streamURL: String
    var streamInfo: String
    var phase: OwnPlaybackPhase = .idle

    /// Desired playing: includes connecting, buffering and reconnecting.
    var isPlaying: Bool { phase != .idle && phase != .failed }
}
