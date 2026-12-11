import SwiftUI

/// "+120 Cal · +4 g protein", or "Same calories" for a swap that changes next to nothing.
private func swapDifference(_ mod: Modifier?) -> String? {
    guard let mod else { return nil }
    let cal = (mod.kj / 4.184).rounded()
    func signed(_ value: Double) -> String { (value > 0 ? "+" : value < 0 ? "−" : "") + abs(value).number }
    if abs(mod.p) >= 1 { return String(localized: "\(signed(cal)) Cal · \(signed(mod.p.rounded())) g protein") }
    if cal == 0 { return String(localized: "Same calories", comment: "A meal swap with the same calories as what comes in the meal") }
    return String(localized: "\(signed(cal)) Cal")
}

/// The food screen's rows for a meal: one per slot, showing what's in it now and opening the list of swaps.
struct ComboSlotRows: View {
    let slots: [ComboSlot]
    @Binding var changes: [String: Double]

    var body: some View {
        ForEach(slots) { slot in
            let picked = slot.choices.first { (changes[$0.key] ?? 0) > 0 }
            NavigationLink {
                ComboSlotPicker(slot: slot, changes: $changes)
            } label: {
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(picked?.choiceName ?? slot.included).multilineTextAlignment(.trailing)
                            .foregroundStyle(picked == nil ? Color.secondary : Color.accentColor)
                        if let difference = swapDifference(picked) {
                            Text(difference).font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                } label: { Text(slot.displayTitle) }
            }
            .accessibilityHint(Text("Choose what comes in the meal"))
        }
    }
}

/// Every choice for one slot: what comes in the meal first, then the swaps with how each changes it.
struct ComboSlotPicker: View {
    @Environment(\.dismiss) private var dismiss
    let slot: ComboSlot
    @Binding var changes: [String: Double]
    @State private var query = ""

    private var picked: Modifier? { slot.choices.first { (changes[$0.key] ?? 0) > 0 } }
    private var shown: [Modifier] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return slot.choices }
        return slot.choices.filter { $0.choiceName.localizedCaseInsensitiveContains(words) }
    }

    var body: some View {
        LeanrForm {
            if query.isEmpty {
                Section("Comes with the meal") {
                    row(name: slot.included, detail: nil, chosen: picked == nil) { choose(nil) }
                }
            }
            Section("Swap for") {
                ForEach(shown, id: \.key) { mod in
                    row(name: mod.choiceName, detail: swapDifference(mod), chosen: picked?.key == mod.key) { choose(mod) }
                }
            }
        }
        .navigationTitle(slot.displayTitle).navigationBarTitleDisplayMode(.inline)
        .modifier(SearchWhenLong(count: slot.choices.count, query: $query))
    }

    private func row(name: String, detail: String?, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit() }
                }
                Spacer()
                if chosen { Image(systemName: "checkmark").foregroundStyle(Color.accentColor).fontWeight(.semibold) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// One swap per slot: picking one clears the others; nil goes back to what comes in the meal.
    private func choose(_ mod: Modifier?) {
        for other in slot.choices { changes[other.key] = 0 }
        if let mod { changes[mod.key] = 1 }
        dismiss()
    }
}

/// A search field only for long lists, such as a drink list of twenty-odd choices.
private struct SearchWhenLong: ViewModifier {
    let count: Int
    @Binding var query: String
    func body(content: Content) -> some View {
        if count > 10 { content.searchable(text: $query, prompt: Text("Search")) } else { content }
    }
}
