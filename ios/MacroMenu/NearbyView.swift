import SwiftUI
import MapKit

/// Map of the closest restaurant of each chain, near you or near a place you search for.
struct NearbyView: View {
    @Environment(LocationStore.self) private var location
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .userLocation(fallback: .region(Self.countryArea(.saved)))
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The restaurant pin tapped on the map, shown with Apple's place card.
    @State private var selected: MKMapItem?
    @State private var completer = PlaceCompleter()
    @State private var query = ""
    @State private var searchActive = false
    /// A searched place; nil shows restaurants near the user.
    @State private var area: (name: String, spot: CLLocation)?
    @State private var areaPlaces: [String: [NearbyPlace]] = [:]
    @State private var areaLoading = false
    @State private var noMatch = false
    @State private var searchTask: Task<Void, Never>?
    @State private var searchID = UUID()
    @State private var searchingFor = ""
    /// The best order at each nearby restaurant for what's left today, once worked out.
    @State private var fits: [String: MealMatch] = [:]
    /// What `fits` was worked out for; while it's behind `fitsNeeded` the rows show a placeholder.
    @State private var fitsDoneFor: FitsRequest?
    @State private var ordering: MealMatch?
    private struct FitsRequest: Equatable { var chains: [String]; var calories: Double?; var protein: Double?; var lateInDay: Bool; var diet: DietFilter; var foods: Int }
    private var fitsNeeded: FitsRequest {
        let left = Assistant.remaining(store.data, goals: store.goals)
        return FitsRequest(chains: nearest.map(\.chain), calories: left.calories, protein: left.protein,
                           lateInDay: Calendar.current.component(.hour, from: Date()) >= 16, diet: DietFilter.saved, foods: store.orderFoods.count)
    }
    /// Today's calories are used up, so there's nothing to suggest anywhere.
    private var nothingLeft: Bool { Assistant.remaining(store.data, goals: store.goals).calories.map { $0 < 100 } ?? false }
    private func fit(at chain: String) -> NearbyRow.Fit {
        if nothingLeft { return .hidden }
        if fitsDoneFor != fitsNeeded { return .finding }
        return fits[chain].map(NearbyRow.Fit.order) ?? .nothing
    }
    /// One finder run per restaurant, off the main thread, plain menu items only: the order to say at the counter.
    private func findFits() async {
        let request = fitsNeeded
        let queries = request.chains.compactMap { chain -> FindQuery? in
            var query = Assistant.budget(store.data, goals: store.goals, chain: chain)
            query?.diet = request.diet; query?.customise = false
            return query
        }
        let foods = store.orderFoods
        let found = await Task.detached(priority: .userInitiated) {
            queries.compactMap { MealFinder.find(foods, query: $0).first }
        }.value
        guard !Task.isCancelled else { return }
        fits = Dictionary(found.map { ($0.chain, $0) }) { first, _ in first }
        fitsDoneFor = request
    }
    var chains: [String] { store.catalog.chains.map(\.id).filter { ChainPlace.all[$0] != nil } }
    var places: [String: [NearbyPlace]] { area == nil ? location.places : areaPlaces }
    var nearest: [NearbyPlace] { chains.compactMap { places[$0]?.first }.sorted { $0.distance < $1.distance } }
    var showingList: Bool { area != nil || (location.isAuthorized && location.location != nil) }
    var searchingNow: Bool { areaLoading || (area == nil && !location.loading.isEmpty) }
    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera, selection: $selected) {
                UserAnnotation()
                if let area { Marker(area.name, systemImage: "mappin", coordinate: area.spot.coordinate).tint(.red) }
                // Tapping a restaurant shows Apple's place card: opening hours, whether it's open now, phone and more.
                ForEach(chains.flatMap { (places[$0] ?? []).prefix(5) }) { place in Marker(item: place.item).tag(place.item) }
                    .mapItemDetailSelectionAccessory(.callout)
            }
            .mapControls { MapUserLocationButton() }
            // A shorter map at the largest text sizes leaves room for the restaurant list.
            .frame(height: typeSize.isAccessibilitySize ? 200 : 250)
            LeanrList {
                if let area {
                    Section {
                        Label("Near \(area.name)", systemImage: "mappin.and.ellipse").font(.roboto(.headline))
                        Button { clearArea() } label: { Label("Back to my location", systemImage: "location") }
                    }
                } else {
                    LocationStatusRows(denied: String(localized: "Location access is off, so Leanrrr can't find restaurants near you."))
                    if !location.isAuthorized { Section { Text("Or search for a suburb or address above.").font(.roboto(.caption)).foregroundStyle(.secondary) } }
                }
                if noMatch { Section { Text("Couldn't find “\(query)”. Try a suburb or full address.").foregroundStyle(.secondary) } }
                if areaLoading && area == nil {
                    Section("Finding \(searchingFor)…") {
                        ForEach(0..<3, id: \.self) { _ in RowSkeleton().skeleton(String(localized: "Finding \(searchingFor)")) }
                    }
                }
                if showingList {
                    Section(searchingNow ? "Searching nearby…" : "Closest of each restaurant") {
                        if searchingNow && nearest.isEmpty { ForEach(0..<3, id: \.self) { _ in RowSkeleton().skeleton(String(localized: "Searching nearby")) } }
                        ForEach(nearest) { place in
                            NearbyRow(place: place, showChain: true, fit: fit(at: place.chain), open: { ordering = $0 }) { nav.showOptions(at: place.chain) }
                        }
                        if nothingLeft && !nearest.isEmpty {
                            Text("Today's calories are used up, so there's no order to suggest.").font(.roboto(.caption)).foregroundStyle(.secondary)
                        }
                        let missing = chains.filter { places[$0]?.isEmpty == true }.map { store.chainName($0) }
                        if !missing.isEmpty { Text("None within 15 km: \(missing.joined(separator: ", ")).").font(.roboto(.caption)).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .task(id: fitsNeeded) { await findFits() }
        .sheet(item: $ordering) { match in
            NavigationStack {
                OrderDetailView(match: match).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { ordering = nil } } }
            }
        }
        .navigationTitle("Map").navigationBarTitleDisplayMode(.inline)
        // Over the map the bar ignores the app-wide Bebas title, so the title is drawn here.
        .toolbar { ToolbarItem(placement: .principal) { Text("Map").font(.display(.title)).accessibilityAddTraits(.isHeader) } }
        .searchable(text: $query, isPresented: $searchActive, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search a suburb, address or place")
        .searchSuggestions {
            ForEach(completer.results, id: \.self) { result in
                Button { startSearch(MKLocalSearch.Request(completion: result), name: result.title) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.title).foregroundStyle(.primary)
                        if !result.subtitle.isEmpty { Text(result.subtitle).font(.roboto(.caption)).foregroundStyle(.secondary) }
                    }
                }.buttonStyle(.plain)
            }
        }
        .onSubmit(of: .search) {
            let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            let request = MKLocalSearch.Request(); request.naturalLanguageQuery = name
            startSearch(request, name: name)
        }
        .onChange(of: query) { noMatch = false; completer.update(query, in: searchArea) }
        .onAppear { location.request() }
        .task(id: location.location?.timestamp) { await location.load(chains) }
        .onChange(of: location.location?.timestamp) {
            if area == nil, let here = location.location { show(here) }
        }
        .onChange(of: store.region) {
            if area == nil, location.location == nil { camera = .userLocation(fallback: .region(Self.countryArea(store.region))) }
        }
        .onDisappear { searchTask?.cancel() }
    }

    /// Cancels an older lookup so a second tap or submission always wins.
    private func startSearch(_ request: MKLocalSearch.Request, name: String) {
        searchTask?.cancel()
        let id = UUID()
        searchID = id
        searchingFor = name
        areaLoading = true
        noMatch = false
        searchActive = false
        searchTask = Task { await go(to: request, name: name, id: id) }
    }

    /// Looks up a searched place, moves the map there and finds the restaurants around it.
    private func go(to request: MKLocalSearch.Request, name: String, id: UUID) async {
        request.region = searchArea
        guard let item = (try? await MKLocalSearch(request: request).start())?.mapItems.first else {
            guard id == searchID, !Task.isCancelled else { return }
            noMatch = true
            areaLoading = false
            return
        }
        guard id == searchID, !Task.isCancelled else { return }
        let spot = NearbyPlace.coordinate(of: item)
        let here = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
        area = (item.name ?? name, here); areaPlaces = [:]; noMatch = false
        query = ""; searchActive = false; completer.update("", in: searchArea)
        show(here)
        // Start every independent MapKit lookup at once instead of waiting on ten
        // consecutive network requests. Each lookup validates the active search before updating.
        let lookups = chains.map { chain in
            Task { @MainActor in
                let found = await LocationStore.find(chain, near: here)
                guard id == searchID, !Task.isCancelled else { return }
                areaPlaces[chain] = found
            }
        }
        defer { lookups.forEach { $0.cancel() } }
        for lookup in lookups { await lookup.value }
        guard id == searchID, !Task.isCancelled else { return }
        areaLoading = false
    }

    private func clearArea() {
        searchTask?.cancel()
        searchID = UUID()
        area = nil; areaPlaces = [:]; areaLoading = false
        if let here = location.location { show(here) } else { camera = .userLocation(fallback: .region(Self.countryArea(store.region))) }
    }

    private func show(_ spot: CLLocation) {
        camera = .region(MKCoordinateRegion(center: spot.coordinate, latitudinalMeters: 5_000, longitudinalMeters: 5_000))
    }
    /// Where a typed place is looked for first: around you, or the country chosen when there's no location.
    private var searchArea: MKCoordinateRegion {
        location.location.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 50_000, longitudinalMeters: 50_000) } ?? Self.countryArea(store.region)
    }
    private static func countryArea(_ region: MenuRegion) -> MKCoordinateRegion {
        let area = region.mapArea
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude),
                                  latitudinalMeters: area.metres, longitudinalMeters: area.metres)
    }
}

/// Place suggestions for the map search, as you type.
@MainActor @Observable
final class PlaceCompleter: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ text: String, in region: MKCoordinateRegion) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { results = []; completer.cancel(); return }
        completer.region = region
        completer.queryFragment = text
    }

    private func refresh() { results = Array(completer.results.prefix(8)) }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { refresh() }
    }
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { results = [] }
    }
}

/// A found restaurant: name, address, distance, directions and the chain's app.
struct NearbyRow: View {
    @Environment(LocationStore.self) private var location
    @Environment(AppStore.self) private var store
    var place: NearbyPlace
    var showChain = false
    enum Fit { case hidden, finding, nothing, order(MealMatch) }
    /// The best order here for what's left today.
    var fit = Fit.hidden
    var open: ((MealMatch) -> Void)?
    /// Shows this restaurant's options on Find; the button is hidden when nil.
    var showOptions: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let big = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: big ? 8 : 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(showChain ? store.chainName(place.chain) : (place.item.name ?? store.chainName(place.chain))).font(.roboto(.headline))
                Spacer()
                Text(place.distanceText).font(.roboto(.subheadline)).foregroundStyle(.secondary).monospacedDigit()
            }
            if !place.address.isEmpty { Text(place.address).font(.roboto(.caption)).foregroundStyle(.secondary) }
            fitLine
            if big {
                PlaceHoursView(place: place)
                DeliveryLine(place: place)
                // Stacked full width at the largest sizes, where they'd shrink to "…".
                VStack(alignment: .leading, spacing: 8) {
                    directions(iconOnly: false)
                    appButton(iconOnly: false)
                }.buttonStyle(.bordered).font(.roboto(.subheadline))
                if let showOptions { optionsButton(showOptions) }
            } else {
                // Hours and delivery share a line, and the actions share the next one, so each restaurant takes about half the height.
                HStack(spacing: 14) {
                    PlaceHoursView(place: place, compact: true).fixedSize()
                    DeliveryLine(place: place, compact: true)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    if let showOptions {
                        optionsButton(showOptions)
                        directions(iconOnly: true)
                        appButton(iconOnly: true)
                    } else {
                        directions(iconOnly: false)
                        appButton(iconOnly: false)
                    }
                }.buttonStyle(.bordered).font(.roboto(.subheadline))
            }
        }.padding(.vertical, 4)
    }

    @ViewBuilder private var fitLine: some View {
        switch fit {
        case .hidden: EmptyView()
        case .finding:
            VStack(alignment: .leading, spacing: 2) {
                Text("An order that fits what's left").font(.roboto(.subheadline, weight: .medium))
                Text("000 Cal · 00 g protein").font(.roboto(.caption))
            }.skeleton(String(localized: "Finding what fits"))
        case .nothing:
            Text("Nothing here fits what's left today.").font(.roboto(.caption)).foregroundStyle(.secondary)
        case .order(let match):
            Button { open?(match) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(match.items.map(\.food.name).joined(separator: " + ")).font(.roboto(.subheadline, weight: .medium))
                            .foregroundStyle(.primary).multilineTextAlignment(.leading).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        Text("\(match.total.cal.rounded().number) Cal · \(match.total.p.rounded().number) g protein")
                            .font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    // Takes the lines it needs at the largest text sizes rather than being cut short.
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(10).background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fits what's left: \(match.items.map(\.food.name).formatted(.list(type: .and))), \(match.total.cal.rounded().number) calories, \(match.total.p.rounded().number) grams of protein")
        }
    }

    private func optionsButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IconText(String(localized: "Show \(store.chainName(place.chain)) options"), systemImage: "list.bullet").frame(maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.8)
        }.buttonStyle(.borderedProminent).font(.roboto(.subheadline, weight: .semibold))
    }

    private func directions(iconOnly: Bool) -> some View {
        Button { place.directions() } label: {
            if iconOnly { Image(systemName: "arrow.triangle.turn.up.right.diamond").frame(minWidth: 24, minHeight: 22) }
            else { IconText(String(localized: "Directions"), systemImage: "arrow.triangle.turn.up.right.diamond").frame(maxWidth: .infinity, alignment: .leading) }
        }.accessibilityLabel("Directions to \(store.chainName(place.chain))")
    }

    @ViewBuilder private func appButton(iconOnly: Bool) -> some View {
        if let app = ChainPlace.all[place.chain], app.hasApp {
            Button { Task { await location.openApp(app) } } label: {
                if iconOnly { Image(systemName: "arrow.up.forward.app").frame(minWidth: 24, minHeight: 22) }
                else { IconText(app.launchTitle, systemImage: "arrow.up.forward.app").frame(maxWidth: .infinity, alignment: .leading) }
            }.accessibilityLabel(app.launchTitle)
        }
    }
}

/// Opens Apple's place card for a restaurant, which has its opening hours and whether it's open now.
/// Apple doesn't let apps read the hours themselves, so the card shows them.
struct HoursButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { IconText(String(localized: "Opening hours"), systemImage: "clock").frame(maxWidth: .infinity, alignment: .leading) }
            .buttonStyle(.borderless).font(.roboto(.subheadline))
            .accessibilityHint("Shows this restaurant's hours and whether it's open now")
    }
}

/// The nearest restaurant of a chain, with its opening hours and delivery estimate. Shown on suggested orders.
/// Nothing shows until location access is allowed; asking is left to the order's own page.
struct NearestPlaceLine: View {
    @Environment(LocationStore.self) private var location
    @Environment(AppStore.self) private var store
    let chain: String
    var body: some View {
        if location.isAuthorized, let place = location.nearest(chain) {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text("\(place.item.name ?? store.chainName(chain)) · \(place.distanceText)").lineLimit(2)
                } icon: { Image(systemName: "location.fill") }
                .font(.roboto(.caption)).foregroundStyle(.secondary)
                PlaceHoursView(place: place, compact: true)
                DeliveryLine(place: place, compact: true)
            }
        }
    }
}

/// Whether a restaurant is likely to deliver to you, as a menu of delivery apps to check and order in.
/// Distance is from your location (or the place you searched on the map).
struct DeliveryLine: View {
    @Environment(LocationStore.self) private var location
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    let place: NearbyPlace
    var compact = false
    var body: some View {
        if store.region.hasDeliveryApps { menu }
    }

    private var menu: some View {
        let delivery = Delivery.estimate(metres: place.distance)
        let name = store.chainName(place.chain)
        return Menu {
            Section("The delivery app confirms it for your address") {
                ForEach(DeliveryApp.all) { app in
                    Button(app.name, systemImage: "bag") { if let url = app.search(name) { openURL(url) } }
                }
                if let own = ChainPlace.all[place.chain], own.hasApp {
                    Button("\(own.appName) app", systemImage: "arrow.up.forward.app") { Task { await location.openApp(own) } }
                }
            }
        } label: {
            // Laid out like IconText, so the icon and text line up with "Opening hours" above it.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "scooter").foregroundStyle(.tint)
                Text(delivery.text).foregroundStyle(colour(delivery)).fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .font(.roboto(compact ? .caption : .subheadline, weight: .medium))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(delivery.text) from \(name), \(place.distanceText) away")
        .accessibilityHint("Shows delivery apps to check and order in")
    }

    private func colour(_ delivery: Delivery) -> Color {
        switch delivery {
        case .likely: .primary   // green is reserved for "Protein target met"; orange still flags "maybe"
        case .maybe: .orange
        case .tooFar: .secondary
        }
    }
}

/// Opening hours for a restaurant, shown in Apple's place card (Apple doesn't let apps read hours themselves).
/// Nothing about the restaurant or the user leaves the phone beyond Apple Maps.
struct PlaceHoursView: View {
    let place: NearbyPlace
    var compact = false
    @State private var appleCard: MKMapItem?
    var body: some View {
        HoursButton { appleCard = place.item }
            .font(.roboto(compact ? .caption : .subheadline, weight: compact ? .semibold : .regular))
            .mapItemDetailSheet(item: $appleCard)
    }
}

/// Explains or asks for location access; shows nothing once a location is available.
struct LocationStatusRows: View {
    @Environment(LocationStore.self) private var location
    @Environment(\.openURL) private var openURL
    /// The whole sentence shown when location access is off.
    var denied: String
    var body: some View {
        if location.isDenied {
            Section {
                Text(denied).foregroundStyle(.secondary)
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            }
        } else if !location.isAuthorized {
            Section {
                Button { location.request() } label: { Label("Use my location", systemImage: "location") }
                Text("Your location is only used while you're using the app.").font(.roboto(.caption)).foregroundStyle(.secondary)
            }
        } else if location.failed {
            Section {
                Text("Couldn't get your location.").foregroundStyle(.secondary)
                Button("Try again") { location.request() }
            }
        } else if location.location == nil {
            Section { ForEach(0..<3, id: \.self) { _ in RowSkeleton().skeleton(String(localized: "Finding your location")) } }.onAppear { location.request() }
        }
    }
}

/// The closest restaurant for one chain, with directions and a button to its app.
struct NearestPlaceSection: View {
    @Environment(LocationStore.self) private var location
    @Environment(AppStore.self) private var store
    var chain: String
    var body: some View {
        if let app = ChainPlace.all[chain] {
            let name = store.chainName(chain)
            if location.isAuthorized, location.location != nil {
                Section("Nearest \(name)") {
                    if let nearest = location.nearest(chain) { NearbyRow(place: nearest) }
                    else if location.places[chain] == nil { RowSkeleton().skeleton(String(localized: "Finding the nearest \(name)")) }
                    else {
                        Text("No \(name) found within 15 km.").foregroundStyle(.secondary)
                        if app.hasApp { Button { Task { await location.openApp(app) } } label: { Label(app.launchTitle, systemImage: "arrow.up.forward.app") } }
                    }
                }
                .task(id: location.location?.timestamp) { await location.load([chain]) }
            } else if location.isAuthorized || location.isDenied {
                LocationStatusRows(denied: String(localized: "Location access is off, so Leanrrr can't find the nearest \(name)."))
            } else {
                Section("Nearest \(name)") {
                    Button { location.request() } label: { Label("Find the nearest \(name)", systemImage: "location") }
                    if app.hasApp { Button { Task { await location.openApp(app) } } label: { Label(app.launchTitle, systemImage: "arrow.up.forward.app") } }
                    Text("Your location is only used while you're using the app.").font(.roboto(.caption)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A suggested order from Find: its items, nutrition and where to get it.
struct OrderDetailView: View {
    @Environment(AppStore.self) private var store
    var match: MealMatch
    var body: some View {
        LeanrForm {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(match.items.map { $0.food.name }.joined(separator: " + ")).font(.display(.title2)).balanced()
                    Text(store.chainName(match.chain)).foregroundStyle(.secondary)
                }.padding(.vertical, 4)
            }
            Section("Nutrition") { NutritionView(total: match.total) }
            NearestPlaceSection(chain: match.chain)
            Section {
                ForEach(match.items) { item in NavigationLink { FoodDetailView(food: item.food) } label: { FoodRow(food: item.food) } }
            } header: { Text("Items") } footer: {
                if match.customised > 0 {
                    Text("Ask for the changes listed after each item’s name when you order. They use \(store.chainName(match.chain).possessive) own figures for each part, so check the food's details for how each was worked out.")
                }
            }
        }.navigationTitle("Order").navigationBarTitleDisplayMode(.inline)
        // Over the map the bar ignores the app-wide Bebas title, so the title is drawn here.
        .toolbar { ToolbarItem(placement: .principal) { Text("Order").font(.display(.title)).accessibilityAddTraits(.isHeader) } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: mealText(String(localized: "Suggested order"), match.items)) { Label("Share order", systemImage: "square.and.arrow.up") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    HStack(spacing: 10) {
                        Button { store.logNow(match.items, name: match.items.map(\.food.name).joined(separator: " + ")) } label: {
                            Text("Log it · \(match.total.cal.number) Cal").frame(maxWidth: .infinity)
                        }
                        Button("Add to meal") { store.add(match.items) }.buttonStyle(.bordered)
                    }
                }
            }
    }
}

/// An icon and its text, like a Label. At the largest text sizes a Label with Roboto clipped its last
/// characters ("Openin"), so these rows lay the two out themselves and let the text wrap.
struct IconText: View {
    let title: String
    let systemImage: String
    init(_ title: String, systemImage: String) { self.title = title; self.systemImage = systemImage }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
