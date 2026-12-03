//
//  SpotterPlayWorkoutCompletedView.swift
//  Goaliath Spotter On Demand
//
//  Created by Daudi Sagala on 8/13/26.
//

import SwiftUI


// MARK: - SpotterPlayWorkout Completed View

struct SpotterPlayWorkoutCompletedView: View {
    
    let workout: SpotterPlayWorkout
    
    let onFinished: () -> Void
    
    
    var body: some View {
        
        ZStack {
            
            // MARK: - Background
            
            LinearGradient(
                colors: [
                    .green,
                    .green.opacity(0.75),
                    .black
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            
            VStack(spacing: 24) {
                
                Spacer()
                
                
                // MARK: - Celebration Icon
                
                ZStack {
                    
                    Circle()
                        .fill(
                            .white.opacity(0.18)
                        )
                        .frame(
                            width: 150,
                            height: 150
                        )
                    
                    
                    Image(
                        systemName:
                            "trophy.fill"
                    )
                    .font(
                        .system(size: 75)
                    )
                    .foregroundStyle(.yellow)
                }
                
                
                // MARK: - Congratulations
                
                VStack(spacing: 8) {
                    
                    Text("WORKOUT COMPLETE!")
                        .font(
                            .system(
                                size: 30,
                                weight: .black,
                                design: .rounded
                            )
                        )
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    
                    
                    Text("Great work!")
                        .font(
                            .system(
                                size: 20,
                                weight: .bold,
                                design: .rounded
                            )
                        )
                        .foregroundStyle(
                            .white.opacity(0.85)
                        )
                }
                
                
                // MARK: - SpotterPlayWorkout Name
                
                Text(workout.name)
                    .font(
                        .system(
                            size: 24,
                            weight: .heavy,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                
                
                // MARK: - Progress
                
                VStack(spacing: 8) {
                    
                    Text("\(workout.progressPercentage)%")
                        .font(
                            .system(
                                size: 55,
                                weight: .black,
                                design: .rounded
                            )
                        )
                        .foregroundStyle(.white)
                    
                    
                    Text("EXERCISES COMPLETED")
                        .font(
                            .system(
                                size: 13,
                                weight: .heavy,
                                design: .rounded
                            )
                        )
                        .foregroundStyle(
                            .white.opacity(0.8)
                        )
                }
                
                
                Spacer()
                
                
                // MARK: - Report Message
                
                HStack(spacing: 8) {
                    
                    ProgressView()
                        .tint(.white)
                    
                    Text(
                        "Preparing your workout report..."
                    )
                    .font(
                        .system(
                            size: 14,
                            weight: .semibold,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(
                        .white.opacity(0.8)
                    )
                }
                
                
                Spacer()
                    .frame(height: 40)
            }
            .padding()
        }
        
        // MARK: - Automatically Show Report
        
        .task {
            
            do {
                
                try await _Concurrency.Task<Never, Never>.sleep(
                    for: .seconds(7)
                )
                
            } catch {
                return
            }
            
            guard !_Concurrency.Task<Never, Never>.isCancelled else {
                return
            }
            
            onFinished()
        }
    }
}
