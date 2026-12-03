//
//  SpotterPlayWorkoutMoodEmojiPicker.swift
//  Goaliath Spotter On Demand
//
//  Created by Daudi Sagala on 8/17/26.
//


import SwiftUI


// MARK: - SpotterPlayWorkout Mood Emoji Picker

struct SpotterPlayWorkoutMoodEmojiPicker: View {

    let onSelect:
        (String) -> Void


    private let emojis: [SpotterPlayMoodEmoji] = [

        SpotterPlayMoodEmoji(
            emoji: "🔥",
            label: "Fired up"
        ),

        SpotterPlayMoodEmoji(
            emoji: "💪",
            label: "Strong"
        ),

        SpotterPlayMoodEmoji(
            emoji: "😄",
            label: "Great"
        ),

        SpotterPlayMoodEmoji(
            emoji: "🙂",
            label: "Good"
        ),

        SpotterPlayMoodEmoji(
            emoji: "😐",
            label: "Okay"
        ),

        SpotterPlayMoodEmoji(
            emoji: "🥵",
            label: "Exhausted"
        ),

        SpotterPlayMoodEmoji(
            emoji: "😤",
            label: "Pushing"
        ),

        SpotterPlayMoodEmoji(
            emoji: "😫",
            label: "Struggling"
        ),

        SpotterPlayMoodEmoji(
            emoji: "❤️",
            label: "Loving it"
        )
    ]


    private let columns = [

        GridItem(
            .flexible()
        ),

        GridItem(
            .flexible()
        ),

        GridItem(
            .flexible()
        )
    ]


    var body: some View {

        VStack(
            alignment: .leading,
            spacing: 16
        ) {

            VStack(
                alignment: .leading,
                spacing: 3
            ) {

                Text(
                    "How is your workout?"
                )
                .font(
                    .headline
                )

                Text(
                    "Share your mood"
                )
                .font(
                    .caption
                )
                .foregroundStyle(
                    .secondary
                )
            }


            LazyVGrid(
                columns:
                    columns,
                spacing: 16
            ) {

                ForEach(emojis) { mood in

                    Button {

                        onSelect(
                            mood.emoji
                        )

                    } label: {

                        VStack(
                            spacing: 5
                        ) {

                            Text(
                                mood.emoji
                            )
                            .font(
                                .system(
                                    size: 34
                                )
                            )

                            Text(
                                mood.label
                            )
                            .font(
                                .system(
                                    size: 10,
                                    weight: .semibold
                                )
                            )
                            .foregroundStyle(
                                .primary
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(
                                0.7
                            )
                        }
                        .frame(
                            maxWidth:
                                .infinity
                        )
                    }
                    .buttonStyle(
                        .plain
                    )
                }
            }
        }
        .padding(20)
        .frame(
            width: 300
        )
    }
}


// MARK: - Mood Emoji Model

private struct SpotterPlayMoodEmoji:
    Identifiable {

    let id = UUID()

    let emoji: String
    let label: String
}
