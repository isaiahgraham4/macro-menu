import SwiftUI

extension YearReview {
    /// The review as story cards, one for each thing there is to say.
    @MainActor func cards(chainName: (String) -> String) -> [StoryCard] {
        let name = String(year), footnote = name
        var cards = [StoryCard(icon: "calendar", title: String(localized: "\(name) in Leanrrr"), figure: (meals.formatted(), String(localized: "meals logged")),
                               detail: String(localized: "Across \(days) days."), footnote: footnote)]
        if let topMeal {
            let chain = topChain.map { " " + String(localized: "\(chainName($0.id)) was your most logged restaurant.") } ?? ""
            cards.append(StoryCard(icon: "fork.knife", title: topMeal.name, detail: String(localized: "Your most logged meal, \(topMeal.count) times.") + chain, footnote: footnote))
        } else if let topChain {
            cards.append(StoryCard(icon: "fork.knife", title: chainName(topChain.id), detail: String(localized: "Your most logged restaurant, \(topChain.count) items."), footnote: footnote))
        }
        cards.append(StoryCard(icon: "flame.fill", title: String(localized: "Longest streak"),
                               figure: (bestStreak.formatted(), bestStreak == 1 ? String(localized: "day", comment: "Unit under a number, e.g. 1 / day") : String(localized: "days", comment: "Unit under a number, e.g. 12 / days")),
                               detail: proteinDays > 0 ? String(localized: "And you hit your protein target on \(proteinDays) days.") : String(localized: "That's how habits start."), footnote: footnote))
        if let weight {
            cards.append(StoryCard(icon: "scalemass.fill", title: weight.losing ? String(localized: "You lost") : String(localized: "You gained"), figure: (weight.moved.number, String(localized: "kg", comment: "Kilograms")),
                                   detail: String(localized: "On your way to \(weight.goal.number) kg."), footnote: footnote))
        }
        return cards
    }
}

/// The year's cards to swipe through, each one shareable as a story image.
struct YearReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    let review: YearReview
    @State private var images: [UIImage] = []
    @State private var page = 0
    @AppStorage(ShareDesign.storageKey) private var designRaw = ShareDesign.night.rawValue
    private var design: ShareDesign {
        let saved = ShareDesign(rawValue: designRaw) ?? .night
        return ShareDesign.forMoments.contains(saved) ? saved : .night
    }

    var body: some View {
        VStack(spacing: 16) {
            if images.isEmpty {
                ShareCardSkeleton().padding(.bottom, 36).frame(maxHeight: .infinity)
            } else {
                TabView(selection: $page) {
                    ForEach(images.indices, id: \.self) { index in
                        Image(uiImage: images[index]).resizable().scaledToFit()
                            .background { if design.isTransparent { Checkerboard() } }
                            .clipShape(RoundedRectangle(cornerRadius: 18)).padding(.bottom, 36).tag(index)
                            .accessibilityLabel("Card \(index + 1) of \(images.count)")
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always)).indexViewStyle(.page(backgroundDisplayMode: .always))
                ShareDesignPicker(designs: ShareDesign.forMoments, selection: $designRaw)
                ShareCardActions(image: images[min(page, images.count - 1)], shareTitle: String(localized: "Share this card"),
                                 hint: design.hint ?? ShareCardActions.standardHint, transparent: design.isTransparent)
            }
        }
        .padding()
        .navigationTitle("Your \(String(review.year))").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task(id: design) {
            images = review.cards(chainName: store.chainName).compactMap { card in
                var card = card
                card.design = design
                return card.image
            }
        }
    }
}
