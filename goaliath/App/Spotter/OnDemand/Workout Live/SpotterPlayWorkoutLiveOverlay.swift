//
//  SpotterPlayWorkoutLiveOverlay.swift
//  Goaliath Spotter On Demand
//
//  Created by Daudi Sagala on 8/16/26.
//


import SwiftUI


// MARK: - SpotterPlayWorkout Live Overlay
struct SpotterPlayWorkoutLiveOverlay: View {
    let geometry: GeometryProxy
    let messages: [SpotterPlayWorkoutLiveMessage]

    @State private var hearts: [SpotterPlayFloatingHeart] = []

    var body: some View {

        ZStack {


            HStack(
                alignment: .bottom,
                spacing: 8
            ) {

                // MARK: Messages

                SpotterPlayWorkoutLiveMessageStream(
                    messages: messages
                )
                .frame(
                    maxWidth: .infinity,
                    maxHeight: geometry.size.height * 0.35,
                    alignment: .bottomLeading
                )
                .shadow(color: .black.opacity(0.25), radius: 2, x: 1, y: 1)

                // MARK: Hearts

                SpotterPlayFloatingHeartsView(
                    hearts: hearts
                )
                .frame(width: 55)
                .frame(
                    maxHeight: geometry.size.height * 0.2,
                    alignment: .bottom
                )
                .shadow(color: .black.opacity(0.25), radius: 2, x: 1, y: 1)
              
            }
            .padding(12)
        }
        .padding(.bottom)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 10,
                style: .continuous
            )
        )

        // The live UI remains visual-only.
        // Buttons and GoaliathSpotterPlayView's swipe gesture continue
        // receiving interaction normally.
        .allowsHitTesting(false)
        .onChange(of: messages.last?.id) { _, _ in
            guard let message = messages.last else { return }
            addHeart(emoji: message.message)
        }

    }
}


private extension SpotterPlayWorkoutLiveOverlay {

    func generateDemoHearts() async {

        while !_Concurrency.Task<Never, Never>.isCancelled {

            let delay =
                Double.random(
                    in: 0.7...1.7
                )

            do {

                try await _Concurrency.Task<Never, Never>.sleep(
                    for: .seconds(delay)
                )

            } catch {

                return
            }

            guard !_Concurrency.Task<Never, Never>.isCancelled else {
                return
            }

            await MainActor.run {

                addHeart()
            }
        }
    }


    func addHeart(emoji: String? = nil) {

        let possibleHearts = [
            "❤️",
            "💙",
            "💚",
            "🧡",
            "💜",
            "🔥",
            "💪"
        ]

        let heart = SpotterPlayFloatingHeart(

            emoji:
                emoji ?? possibleHearts.randomElement()
                ?? "❤️",

            horizontalOffset:
                CGFloat.random(
                    in: -30...15
                ),

            size:
                CGFloat.random(
                    in: 24...38
                ),

            duration:
                Double.random(
                    in: 2.3...3.6
                )
        )

        hearts.append(heart)


        // Prevent the array from growing forever.

        if hearts.count > 15 {

            hearts.removeFirst(
                hearts.count - 15
            )
        }
    }
}
