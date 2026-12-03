//
//  SpotterPlayFullScreenVideoView.swift
//  Goaliath Spotter On Demand
//
//  Created by Daudi Sagala on 8/10/26.
//

import SwiftUI
import AVKit
import Combine


// MARK: - Video Player Cache

@MainActor
final class SpotterPlayExerciseVideoCache {

    static let shared =
        SpotterPlayExerciseVideoCache()

    private var players:
        [String: AVPlayer] = [:]

    private init() { }


    // MARK: Player

    func player(
        for url: URL, key: UUID
    ) -> AVPlayer {

        let cacheID = url.absoluteString + key.uuidString
        // Already created/preloaded.
        if let existingPlayer =
            players[cacheID] {

            return existingPlayer
        }


        // MARK: Create Player Item

        let item =
            AVPlayerItem(
                url: url
            )

        // Keep a small forward buffer so the video
        // is ready when it becomes the current exercise.
        item.preferredForwardBufferDuration = 5


        // MARK: Create Player

        let player =
            AVPlayer(
                playerItem: item
            )

        player.automaticallyWaitsToMinimizeStalling = true


        // Cache the player.
        players[cacheID] = player


        return player
    }


    // MARK: Preload

    func preload(
        url: URL, key: UUID
    ) {

        let player =
            player(
                for: url, key: key
            )

        // Force AVPlayer to begin preparing its asset/item
        // without actually playing it for the user.
        player.pause()

        player.currentItem?
            .preferredForwardBufferDuration = 5
    }


    // MARK: Remove Player

    func removePlayer(
        for url: URL, key: UUID
    ) {

        let cacheID = url.absoluteString + key.uuidString
        guard let player =
                players[cacheID] else {
            return
        }

        player.pause()

        players[cacheID] = nil
    }


    // MARK: Remove Everything

    func removeAll() {

        for player in
            players.values {

            player.pause()
        }

        players.removeAll()
    }
}


// MARK: - Full Screen Video

struct SpotterPlayFullScreenVideoView: View {

    let url: URL

    /// True only when this exercise is actually the
    /// current visible workout exercise.
    ///
    /// The next TikTok page should pass false so that
    /// its video can preload without playing.
    let isActive: Bool
    var cacheKey: UUID? = nil
    @State private var instanceID = UUID()


    @State private var player:
        AVPlayer?


    var body: some View {

        ZStack {

            // MARK: Background

            Color.black
                .ignoresSafeArea()


            // MARK: Video

            if let player {

                VideoPlayer(
                    player: player
                )
                .ignoresSafeArea()
                .transition(
                    .identity
                )

            } else {

                // Avoid flashing a ProgressView between
                // exercise page transitions.
                Color.black
                    .ignoresSafeArea()
            }
        }

        // MARK: Load / Preload

        .task(
            id: url
        ) {

            configurePlayer()
        }

        // MARK: Current Page Changed

        .onChange(
            of: isActive
        ) { _, newValue in

            updatePlayback(
                isActive: newValue
            )
        }

        // MARK: View Appeared

        .onAppear {

            if player == nil {

                configurePlayer()
            }

            updatePlayback(
                isActive: isActive
            )
        }

        .onDisappear { player?.pause() }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            guard isActive, let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
            player?.seek(to: .zero)
            player?.play()
        }
        // IMPORTANT:
        //
        // Do NOT blindly pause here.
        //
        // During a TikTok page transition, the same cached
        // AVPlayer may already have become the player for
        // the new current page.
        //
        // Playback is controlled by `isActive` instead.
    }


    // MARK: - Configure Player

    @MainActor
    private func configurePlayer() {

        let cachedPlayer =
            SpotterPlayExerciseVideoCache.shared.player(
                for: url, key: cacheKey ?? instanceID
            )

        // Assign without an animation.
        var transaction =
            Transaction()

        transaction.disablesAnimations = true


        withTransaction(
            transaction
        ) {

            player = cachedPlayer
        }


        // MARK: Playback

        updatePlayback(
            isActive: isActive
        )
    }


    // MARK: - Playback State

    @MainActor
    private func updatePlayback(
        isActive: Bool
    ) {

        guard let player else {
            return
        }


        if isActive {

            // MARK: Current Exercise

            player.play()

        } else {

            // MARK: Upcoming Exercise

            //
            // Keep the player/asset alive and prepared,
            // but do not play the next exercise underneath
            // the current one.
            player.pause()
        }
    }
}
