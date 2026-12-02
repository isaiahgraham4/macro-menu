import Foundation

/// Protein for the calories, out of 10: 1 g of protein for every 10 Cal scores 10 (100 Cal with 10 g of protein is a 10).
/// It looks at protein and energy only, so it says nothing about how healthy a food is.
enum ProteinScore {
    /// Grams of protein per 10 Cal that earn a 10.
    static let fullMarks = 1.0
    /// Below this the energy is too small for the ratio to mean anything (water, black coffee, diet soft drink).
    static let minimumCalories = 5.0

    /// The score from 0 to 10, to one decimal place, or nil when there are too few calories to score.
    static func score(protein: Double, calories: Double) -> Double? {
        guard calories.isFinite, protein.isFinite, calories >= minimumCalories, protein >= 0 else { return nil }
        let perTen = protein / (calories / 10)
        return (min(10, perTen / fullMarks * 10) * 10).rounded() / 10
    }
    static func score(_ total: Nutrition) -> Double? { score(protein: total.p, calories: total.cal) }
    static func score(_ food: Food) -> Double? { score(protein: food.p, calories: food.cal) }

    /// A whole day's score: protein eaten against the day's protein target, out of 10. Reaching the target is a 10,
    /// half of it a 5. Nil when there's no protein target to measure against.
    static func dayScore(protein: Double, target: Double?) -> Double? {
        guard let target, target.isFinite, target > 0, protein.isFinite, protein >= 0 else { return nil }
        return (min(10, protein / target * 10) * 10).rounded() / 10
    }

    /// "7.5" or "10", for "7.5/10".
    static func text(_ score: Double) -> String { score.formatted(.number.precision(.fractionLength(0...1))) }

    /// A word for the score, so the number has a meaning at a glance.
    static func label(_ score: Double) -> String {
        switch score {
        case 8...: String(localized: "Excellent", comment: "Protein score of 8 to 10 out of 10")
        case 6..<8: String(localized: "Great", comment: "Protein score of 6 to 8 out of 10")
        case 4..<6: String(localized: "Good", comment: "Protein score of 4 to 6 out of 10")
        case 2..<4: String(localized: "Fair", comment: "Protein score of 2 to 4 out of 10")
        default: String(localized: "Low", comment: "Protein score under 2 out of 10")
        }
    }

    /// The rules the score's bars are measured against (see `ProteinScoreSources`).
    static let sources: [(title: String, url: URL)] = [
        (String(localized: "EU Regulation 1924/2006, nutrition claims (Annex)"), URL(string: "https://eur-lex.europa.eu/eli/reg/2006/1924/oj")!),
        (String(localized: "NHMRC Nutrient Reference Values: macronutrient balance"), URL(string: "https://www.eatforhealth.gov.au/nutrient-reference-values/chronic-disease/macronutrient-balance")!),
    ]

    static let disclaimer = String(localized: "Protein for the calories only. It isn't a health rating: fibre, sugar, salt, fat and the rest still matter.")

    /// Under a day's score, which measures progress to the target instead of protein for the calories.
    static func dayNote(target: Double) -> String {
        String(localized: "How much of your \(target.number) g protein target you've had. Reaching it scores 10.")
    }
}
