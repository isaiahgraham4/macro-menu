import SwiftUI

/// The restaurants you use most, in your order, so their chips come first.
/// Kept as restaurant IDs on this device; IDs from another country's menus wait there until you switch back.
enum RestaurantOrder {
    static let storageKey = "restaurants.first"

    static func ids(_ raw: String) -> [String] { raw.split(separator: ",").map(String.init) }
    static func raw(_ ids: [String]) -> String { ids.joined(separator: ",") }

    /// Your restaurants first, in your order, then the rest as the menus list them.
    @MainActor static func sorted(_ chains: [Chain], raw: String) -> [Chain] {
        let first = favourites(chains, raw: raw)
        return first + chains.filter { chain in !first.contains { $0.id == chain.id } }
    }

    /// Your restaurants in your order, as the chip rows use them: an Even Leanrrr extra, so none without it.
    /// The picks stay saved and come back when Even Leanrrr does.
    @MainActor static func favourites(_ chains: [Chain], raw: String) -> [Chain] {
        Premium.isUnlocked ? picked(chains, raw: raw) : []
    }

    /// Just your restaurants that this country's menus have, in your order, whether or not they're in use.
    static func picked(_ chains: [Chain], raw: String) -> [Chain] {
        ids(raw).compactMap { id in chains.first { $0.id == id } }
    }
}

/// Settings → Restaurant order: choose the restaurants that come first, and drag them into order.
struct RestaurantOrderView: View {
    @Environment(AppStore.self) private var store
    @AppStorage(RestaurantOrder.storageKey) private var raw = ""

    private var restaurants: [Chain] { store.catalog.chains.filter { $0.id != "mine" } }
    private var first: [Chain] { RestaurantOrder.picked(restaurants, raw: raw) }
    private var unlocked: Bool { Premium.isUnlocked }
    private var others: [Chain] { restaurants.filter { chain in !first.contains { $0.id == chain.id } } }

    /// Changes only this country's part of the list, so other countries' picks stay put.
    private func setFirst(_ chains: [Chain]) {
        let here = Set(restaurants.map(\.id))
        raw = RestaurantOrder.raw(chains.map(\.id) + RestaurantOrder.ids(raw).filter { !here.contains($0) })
    }

    var body: some View {
        LeanrList {
            if !unlocked { Section { PremiumPromptRow(message: String(localized: "Choosing your restaurant order comes with Even Leanrrr.")) } }
            // Rows added while edit mode is fixed on can come without their handles, so the section is rebuilt when one is
            // added or removed (not while dragging). No placeholder row either, for the same reason.
            Section {
                ForEach(first) { chain in Text(chain.name).font(.roboto(.body)) }
                    .onMove { from, to in var list = first; list.move(fromOffsets: from, toOffset: to); setFirst(list) }
                    .onDelete { offsets in var list = first; list.remove(atOffsets: offsets); setFirst(list) }
            } header: { Text("Shown first") } footer: {
                if first.isEmpty {
                    Text("Tap + on a restaurant below to put it first in the restaurant filters on Find and when choosing a food.")
                } else {
                    Text("These come first in the restaurant filters on Find and when choosing a food. Drag to change the order.")
                }
            }
            .id(first.count)
            .disabled(!unlocked)
            if !others.isEmpty {
                Section("Other restaurants") {
                    ForEach(others) { chain in
                        HStack {
                            Text(chain.name).font(.roboto(.body))
                            Spacer()
                            Button { setFirst(first + [chain]) } label: {
                                Image(systemName: "plus.circle.fill").font(.title3).frame(width: 44, height: 32).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(!unlocked)
                            .accessibilityLabel("Put \(chain.name) first")
                        }
                    }
                }
            }
            if !first.isEmpty {
                Section { Button("Reset to the usual order", role: .destructive) { setFirst([]) } }.disabled(!unlocked)
            }
        }
        // Drag handles and remove buttons only with Even Leanrrr.
        .environment(\.editMode, .constant(unlocked ? .active : .inactive))
        .navigationTitle("Restaurant order")
        .navigationBarTitleDisplayMode(.inline)
    }
}
