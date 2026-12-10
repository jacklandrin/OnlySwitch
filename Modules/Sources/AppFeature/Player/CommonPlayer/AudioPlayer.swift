//
//  AudioPlayer.swift
//  SpringRadio
//
//  Created by jack on 2020/4/7.
//  Copyright © 2020 jack. All rights reserved.
//

/// What background noise needs from a player. `NoisePlaybackAdapter` is the only live conformance.
protocol AudioPlayer {
    var currentPlayerItem: CommonPlayerItem? {get set}

    var bufferring: Bool {get set}
    func play(stream item: CommonPlayerItem)
    func stop()
    func pause()
}
