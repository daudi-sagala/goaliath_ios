import SwiftUI
import UIKit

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

/// Drawn from the date instead of a static asset, so month and day always match the prompt.
struct GoaliathDesignDayCalendarTile: View {
    let day: Date
    var body: some View {
        GeometryReader { geometry in
            let width = max(1, min(geometry.size.width - 8, 60))
            let height = max(1, min(geometry.size.height - 12, 56))
            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.month(.wide)))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.55).lineLimit(1).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: height * 0.36)
                    .background(Color(red: 0.98, green: 0.25, blue: 0.25))
                Text(day.formatted(.dateTime.day(.twoDigits)))
                    .font(.system(size: 29, weight: .medium, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(Color(red: 0.09, green: 0.13, blue: 0.21))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 0.97, green: 0.97, blue: 0.98))
            }
            .frame(width: max(1, width), height: max(1, height))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(alignment: .top) {
                HStack(spacing: max(3, width / 7)) {
                    ForEach(0..<3) { _ in
                        Capsule().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, x: 1, y: 1)
                            .frame(width: 4, height: 8)
                    }
                }.offset(y: -3)
            }
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.black.opacity(0.07)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true) // Parent button supplies the complete date.
    }
}

/// Used both on the Home card and in the catalog chooser. Never substitutes a stock photo.
struct GoaliathDesignDayCatalogPhoto: View {
    let item: GoaliathActivityCatalogItem
    var prefetchedData: Data? = nil
    var body: some View {
        GeometryReader { geometry in
            Group {
                if let prefetchedData, let image = UIImage(data: prefetchedData) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let url = item.thumbnailURL {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else if phase.error != nil { placeholder }
                        else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray.opacity(0.08)) }
                    }
                } else { placeholder }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .accessibilityHidden(true)
    }
    private var placeholder: some View {
        Text("No photo").font(.caption2).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray.opacity(0.08))
    }
}

struct GoaliathDesignYourDayCardView: View {
    let day: Date
    var onOpen: (Date, Bool) -> Void
    @EnvironmentObject private var live: GoaliathLiveStore
    private let ink = Color(red: 0.149, green: 0.231, blue: 0.333)
    private let accent = Color(red: 0.322, green: 0.435, blue: 0.647)
    private var dayName: String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide))
    }
    var body: some View {
        let ready = live.profile.map { GoaliathDayPlanningPolicy.load(viewer: $0.userId, day: day).ready } ?? false
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Design Your Day").font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text("\(dayName) · \(day.formatted(.dateTime.month(.wide).day()))")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                }
                Spacer(minLength: 0)
                GoaliathDesignDayCalendarTile(day: day).frame(width: 62, height: 68)
            }
            Text(ready ? "Your plan is ready. Revisit it anytime as your day changes." : "Choose what you'd like to eat, how you'd like to move, and what you want to get done.")
                .font(.body).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 9) {
                example("Meals", kind: "meal")
                example("Workouts", kind: "workout")
                example("Tasks", kind: "task")
            }
            if !live.designDayExamplesLoading && live.designDayExamples.count < 3,
               let viewer = live.profile?.userId, !live.isPreviewMode {
                Button("Refresh suggestions") {
                    _Concurrency.Task { await live.prefetchDesignDayExamples(expectedViewer: viewer) }
                }.font(.caption.weight(.semibold)).foregroundStyle(accent)
            }
            Button { onOpen(day, false) } label: {
                Label(ready ? "View my day" : "Plan \(dayName.lowercased())", systemImage: "arrow.right")
                    .font(.headline).frame(maxWidth: .infinity).padding(8)
            }
            .buttonStyle(.borderedProminent).tint(accent)
            HStack {
                if !Calendar.current.isDateInToday(day) {
                    Button("View today") { onOpen(Date(), false) }
                    Spacer()
                }
                Button { onOpen(day, true) } label: { Label("Choose another day", systemImage: "calendar") }
                .frame(maxWidth: .infinity, alignment: .center)
            }.font(.subheadline.weight(.semibold)).foregroundStyle(accent)
            Label("Your plan is private unless you choose to share it elsewhere.", systemImage: "lock.fill")
                .font(.caption).foregroundStyle(.secondary)
        }
        .foregroundStyle(ink).padding(20)
        .background(.white, in: RoundedRectangle(cornerRadius: 26))
    }
    private func example(_ category: String, kind: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(category).font(.caption.weight(.semibold)).foregroundStyle(accent)
            if let item = live.designDayExamples[kind] {
                GoaliathDesignDayCatalogPhoto(item: item, prefetchedData: live.designDayExampleImages[kind])
                    .frame(height: 86).clipShape(RoundedRectangle(cornerRadius: 12))
                Text(item.title).font(.caption.weight(.bold)).lineLimit(2)
            } else {
                Group {
                    if live.designDayExamplesLoading { ProgressView() }
                    else { Text("No examples yet").font(.caption2).multilineTextAlignment(.center).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity).frame(height: 86)
                    .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                Text("Add your own").font(.caption2).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
