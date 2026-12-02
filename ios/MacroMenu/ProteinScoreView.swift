import SwiftUI

/// The protein score under a food's or meal's macros: the number, a 10-step meter and a link to how it works.
/// With a `dayTarget` (a whole day's totals) it scores progress to that protein target instead of protein for the calories.
struct ProteinScoreView: View {
    @AppStorage(MacroColours.proteinKey) private var proteinColour = "blue"
    @AppStorage(MacroColours.carbsKey) private var carbsColour = "orange"
    @AppStorage(MacroColours.fatKey) private var fatColour = "red"
    var total: Nutrition
    var dayTarget: Double?
    @State private var explaining = false

    private var score: Double? {
        dayTarget == nil ? ProteinScore.score(total) : ProteinScore.dayScore(protein: total.p, target: dayTarget)
    }

    var body: some View {
        if let score {
            let colour = MacroColours.colour("p", choices: Premium.macroChoices(proteinColour, carbsColour, fatColour))
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Protein score").font(.roboto(.caption)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(ProteinScore.text(score))/10").font(.roboto(.headline, weight: .bold)).foregroundStyle(colour).monospacedDigit()
                            Text(ProteinScore.label(score)).font(.roboto(.subheadline)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    ProteinScoreMeter(score: score, colour: colour).frame(width: 110, height: 8)
                    Button { explaining = true } label: {
                        Image(systemName: "info.circle").font(.body).frame(minWidth: 32, minHeight: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .accessibilityLabel("How the protein score works")
                }
                Text(dayTarget.map(ProteinScore.dayNote) ?? ProteinScore.disclaimer).font(.roboto(.caption2)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Protein score \(ProteinScore.text(score)) out of 10, \(ProteinScore.label(score))")
            .sheet(isPresented: $explaining) { ProteinScoreInfo(day: dayTarget != nil).presentationDetents([.medium, .large]) }
        }
    }
}

/// Ten steps, filled up to the score.
struct ProteinScoreMeter: View {
    var score: Double
    var colour: Color
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<10, id: \.self) { step in
                let fill = min(1, max(0, score - Double(step)))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.secondary.opacity(0.2))
                        Rectangle().fill(colour).frame(width: geo.size.width * fill)
                    }
                }
            }
        }
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// "7.5/10", small, for food rows and match lists.
struct ProteinScoreTag: View {
    @AppStorage(MacroColours.proteinKey) private var proteinColour = "blue"
    @AppStorage(MacroColours.carbsKey) private var carbsColour = "orange"
    @AppStorage(MacroColours.fatKey) private var fatColour = "red"
    var protein: Double
    var calories: Double
    var body: some View {
        if let score = ProteinScore.score(protein: protein, calories: calories) {
            let colour = MacroColours.colour("p", choices: Premium.macroChoices(proteinColour, carbsColour, fatColour))
            Text("Protein \(ProteinScore.text(score))/10")
                .font(.roboto(.caption, weight: .semibold)).monospacedDigit()
                .foregroundStyle(colour)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(colour.opacity(0.12), in: Capsule())
                .accessibilityLabel("Protein score \(ProteinScore.text(score)) out of 10")
        }
    }
}

/// How the protein score is worked out, and what it leaves out.
struct ProteinScoreInfo: View {
    @Environment(\.dismiss) private var dismiss
    /// Opened from a day's breakdown, so the day's own rule comes first.
    var day = false
    var body: some View {
        NavigationStack {
            LeanrList {
                if day {
                    Section {
                        Text("A day's score shows how much of your protein target you've had. Reaching your target scores 10, and half of it scores 5.")
                        Text("Foods and meals are scored differently, on protein for their calories, as explained below.")
                    } header: { Text("For the day") }
                }
                Section {
                    Text("The protein score rates how much protein you get for the calories, out of 10.")
                    Text("1 g of protein for every 10 Cal scores 10. A food with 100 Cal and 10 g of protein is a 10. Half that protein, 5 g for 100 Cal, is a 5.")
                } header: { Text("How it works") }
                Section {
                    Text("A high score doesn't make a food healthy, and a low one doesn't make it bad. The score looks at protein and calories only.")
                    Text("Fibre, sugar, salt, saturated fat, vitamins and minerals, and how processed a food is still matter for your health. Check the full nutrition too.")
                } header: { Text("What it leaves out") }
                Section {
                    LabeledContent("8 to 10", value: String(localized: "Excellent", comment: "Protein score of 8 to 10 out of 10"))
                    LabeledContent("6 to 8", value: String(localized: "Great", comment: "Protein score of 6 to 8 out of 10"))
                    LabeledContent("4 to 6", value: String(localized: "Good", comment: "Protein score of 4 to 6 out of 10"))
                    LabeledContent("2 to 4", value: String(localized: "Fair", comment: "Protein score of 2 to 4 out of 10"))
                    LabeledContent("Under 2", value: String(localized: "Low", comment: "Protein score under 2 out of 10"))
                } header: { Text("Scores") } footer: {
                    Text("Foods under 5 Cal, like water or black coffee, aren't scored. Scores stop at 10.")
                }
                ProteinScoreSources()
            }
            .navigationTitle("Protein score").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Where the score's bars come from, for the explainer and Menu sources.
struct ProteinScoreSources: View {
    var body: some View {
        Section {
            Text("Protein has about 4 Cal per gram, so a 10 means 40% of the calories come from protein.")
            Text("Under EU food law, a food can only be called high protein when at least 20% of its energy comes from protein. That's a 5 here. A source of protein needs 12%, a 3.")
            Text("Australian guidelines suggest getting 15 to 25% of a day's energy from protein, about a 3.8 to 6.3 on this scale.")
            Text("The 10 itself is Leanrrr's own rule of thumb, set at twice the EU's high protein mark.").foregroundStyle(.secondary)
            ForEach(ProteinScore.sources, id: \.url) { source in
                Link(destination: source.url) { Label(source.title, systemImage: "doc.text") }
            }
        } header: { Text("Where the numbers come from") }
    }
}
