//
//  TopOverlay.swift
//  goaliath
//
//  Created by Daudi Sagala on 11/11/26.
//

import SwiftUI

struct TopOverlay: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    var geometry: GeometryProxy
    @Binding var showMenu: Bool
    @State private var showIntentDiscovery = false
    private let primary = Color(hex: "263B55")
    
    var body: some View {
        HStack {
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    showMenu.toggle()
                }
            } label: {
                ZStack {
                    Circle().fill(.white)
                        .frame(width: 40, height: 40)
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 24))
                        .foregroundStyle(primary)
                        .padding(10)
                }
                
            }
            
            Spacer()
            
            Button { showIntentDiscovery = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    Text("I'm looking for…").lineLimit(1).minimumScaleFactor(0.75)
                }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Discover what you're looking for")

            Spacer()
            
            //MARK: token count button
            GoaliathTokenHeaderButton(wallet: live.profile?.tokens ?? UserToken(balance: 0, earnedTotal: 0, purchasedTotal: 0, giftsReceivedTotal: 0, giftsSentTotal: 0, spentTotal: 0, recentTransactions: []))
        }
        .padding(.horizontal)
        .sheet(isPresented: $showIntentDiscovery) { GoaliathInstantIntentView() }
    }
    
}
