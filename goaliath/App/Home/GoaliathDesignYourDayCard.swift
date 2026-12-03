import SwiftUI

enum GoaliathDesignYourDayCard {
    static let type = "designYourDay"
    static let id = "local:designYourDay"
    static var card: CardData {
        CardData(cardDataId: id, cardDataTypeId: type, cardDataTypeTitle: "Plan day",
                 cardDataType: CardDataType(cardDataTypeId: type, activity: nil, formData: nil, gift: nil,
                    suggestedMeal: nil, message: nil, post: nil, task: nil, userStatus: nil, workout: nil),
                 title: "Design Your Day", description: "Make time for what matters.", imageUrl: "", startHour: "", endHour: "")
    }
}

struct GoaliathDesignYourDayCardView: View {
    var onOpen: () -> Void
    @EnvironmentObject private var live: GoaliathLiveStore
    private let ink = Color(red: 0.149, green: 0.231, blue: 0.333)
    private let accent = Color(red: 0.322, green: 0.435, blue: 0.647)
    var body: some View {
        let ready = live.profile.map { GoaliathDayPlanningPolicy.load(viewer: $0.userId, day: Date()).ready } ?? false
        VStack(alignment: .leading, spacing: 18) {
            Label(ready ? "YOUR DAY IS DESIGNED" : "A LITTLE TIME FOR YOU", systemImage: ready ? "checkmark.seal.fill" : "sun.max.fill")
                .font(.caption.weight(.heavy)).tracking(1).foregroundStyle(accent)
            Text("Design Your Day").font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text(ready ? "Your plan is ready. Revisit it anytime as your day changes." : "Make time for what matters. Build your day one hour at a time.")
                .font(.body).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                mini("Meals", "fork.knife", .orange)
                mini("Workouts", "figure.run", .green)
                mini("Work & tasks", "checkmark.square", accent)
            }
            Button(action: onOpen) {
                Label(ready ? "View my day" : "Design my day", systemImage: "arrow.right")
                    .font(.headline).frame(maxWidth: .infinity).padding(8)
            }
            .buttonStyle(.borderedProminent).tint(accent)
            Label("Your plan is private unless you choose to share it elsewhere.", systemImage: "lock.fill")
                .font(.caption).foregroundStyle(.secondary)
        }
        .foregroundStyle(ink).padding(22)
        .background(.white, in: RoundedRectangle(cornerRadius: 26))
    }
    private func mini(_ title: String, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.title2).foregroundStyle(color)
            Text(title).font(.caption2.weight(.semibold)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }
}
