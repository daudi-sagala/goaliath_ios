import SwiftUI
import Foundation

/// A local discovery card, never persisted as a fake backend post.
enum GoaliathGoalResolutionCard {
    static let type = "goalResolution"
    static let id = "local:goalResolution"
    static var card: CardData {
        CardData(cardDataId: id, cardDataTypeId: type, cardDataTypeTitle: "Goals",
                 cardDataType: CardDataType(cardDataTypeId: type, activity: nil, formData: nil, gift: nil,
                    suggestedMeal: nil, message: nil, post: nil, task: nil, userStatus: nil, workout: nil),
                 title: "Add Goals & Resolutions", description: "What do you want to achieve?",
                 imageUrl: "", startHour: "", endHour: "")
    }
}

struct GoaliathGoalResolutionCardView: View {
    var onFinished: (() -> Void)?
    var body: some View {
        GoaliathGoalPickerContent(isCard: true, onFinished: onFinished)
            .padding(.bottom, 20)
    }
}
