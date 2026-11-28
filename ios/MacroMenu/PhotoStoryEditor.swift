import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

/// Where the photo and the macros card sit on a photo story, in the story's own 360 × 640 points.
struct PhotoLayout: Equatable {
    /// 1 fills the story; more zooms in.
    var zoom: CGFloat = 1
    /// How far the photo is moved from centre.
    var pan: CGSize = .zero
    var cardCentre: CGPoint
    var cardWidth: CGFloat
    /// How dark the photo goes behind the Clear card's white words, 0 to `shadeRange.upperBound`.
    var shade: CGFloat = 0.3

    /// The same 360 × 640 as `MealShareCard.size`, spelled out so this plain value type needs no main actor.
    static let story = CGSize(width: 360, height: 640)

    /// The strips at the top and bottom of a story that Instagram and TikTok cover with their own buttons and reply bar
    /// (about 250 and 340 pixels of 1920). The card is put clear of them, and snaps to their edges.
    static let coveredTop: CGFloat = 84
    static let coveredBottom: CGFloat = 112
    static let sideMargin: CGFloat = 18

    /// The Clear card's words straight across the photo; any other design as a half-width card in the bottom corner,
    /// sitting just above the story's reply bar so nothing covers it.
    static func standard(for design: ShareDesign) -> PhotoLayout {
        let s = story
        if design.isTransparent { return PhotoLayout(cardCentre: CGPoint(x: s.width / 2, y: s.height / 2), cardWidth: s.width) }
        let w = s.width * 0.5, h = w * s.height / s.width
        return PhotoLayout(cardCentre: CGPoint(x: sideMargin + w / 2, y: s.height - coveredBottom - h / 2), cardWidth: w)
    }

    /// How small and big the card may go: the Clear card's words stay readable, a solid card never hides the whole photo.
    static func widthRange(for design: ShareDesign) -> ClosedRange<CGFloat> {
        design.isTransparent ? story.width * 0.45 ... story.width : story.width * 0.25 ... story.width * 0.9
    }

    static let zoomRange: ClosedRange<CGFloat> = 1 ... 4
    static let shadeRange: ClosedRange<CGFloat> = 0 ... 0.7

    var cardHeight: CGFloat { cardWidth * Self.story.height / Self.story.width }
    var cardFrame: CGRect {
        CGRect(x: cardCentre.x - cardWidth / 2, y: cardCentre.y - cardHeight / 2, width: cardWidth, height: cardHeight)
    }

    /// The photo framing on its own, with the card left where it is.
    var framingIsStandard: Bool { zoom == 1 && pan == .zero }

    /// Keeps the card on the story and the photo covering it, with no gaps at the edges.
    func clamped(photo: CGSize, design: ShareDesign) -> PhotoLayout {
        var l = self
        let s = Self.story
        l.zoom = min(max(zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        l.shade = min(max(shade, Self.shadeRange.lowerBound), Self.shadeRange.upperBound)
        let range = Self.widthRange(for: design)
        l.cardWidth = min(max(cardWidth, range.lowerBound), range.upperBound)
        // The whole card stays on the story, so it's never cut off at an edge.
        let halfW = l.cardWidth / 2, halfH = l.cardHeight / 2
        l.cardCentre = CGPoint(x: min(max(cardCentre.x, halfW), s.width - halfW), y: min(max(cardCentre.y, halfH), s.height - halfH))
        if photo.width > 0, photo.height > 0 {
            let fill = max(s.width / photo.width, s.height / photo.height) * l.zoom
            let spareX = max(0, (photo.width * fill - s.width) / 2), spareY = max(0, (photo.height * fill - s.height) / 2)
            l.pan = CGSize(width: min(max(pan.width, -spareX), spareX), height: min(max(pan.height, -spareY), spareY))
        }
        return l
    }
}

/// A colour look and brightness for the photo under a story card. Applied to a copy; the photo itself is never changed.
struct PhotoFinish: Equatable {
    var look: Look = .original
    /// −1 to 1: darker to brighter.
    var brightness: Double = 0

    var isOriginal: Bool { look == .original && brightness == 0 }

    enum Look: String, CaseIterable, Identifiable {
        case original, vivid, warm, cool, fade, mono
        var id: Self { self }
        var name: String {
            switch self {
            case .original: String(localized: "Original", comment: "Photo look in the share image editor: no change")
            case .vivid: String(localized: "Vivid", comment: "Photo look in the share image editor: richer colour")
            case .warm: String(localized: "Warm", comment: "Photo look in the share image editor: golden tint")
            case .cool: String(localized: "Cool", comment: "Photo look in the share image editor: blue tint")
            case .fade: String(localized: "Fade", comment: "Photo look in the share image editor: soft, washed out")
            case .mono: String(localized: "Mono", comment: "Photo look in the share image editor: black and white")
            }
        }
    }

    private static let context = CIContext()
    /// Full brightness either way is this many stops, enough to rescue a dim photo without blowing out the plate.
    private static let maxExposure = 0.7

    /// The photo with this finish, drawn upright at its own size. The same picture back when nothing is changed.
    func apply(to photo: UIImage) -> UIImage {
        guard !isOriginal, let cg = photo.cgImage else { return photo }
        var image = CIImage(cgImage: cg)
        switch look {
        case .original: break
        case .vivid:
            let vibrance = CIFilter.vibrance(); vibrance.inputImage = image; vibrance.amount = 0.6
            let controls = CIFilter.colorControls(); controls.inputImage = vibrance.outputImage
            controls.saturation = 1.12; controls.contrast = 1.06; controls.brightness = 0
            image = controls.outputImage ?? image
        case .warm, .cool:
            let temp = CIFilter.temperatureAndTint(); temp.inputImage = image
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: look == .warm ? 5600 : 7600, y: 0)
            image = temp.outputImage ?? image
        case .fade:
            let fade = CIFilter.photoEffectFade(); fade.inputImage = image
            image = fade.outputImage ?? image
        case .mono:
            let mono = CIFilter.photoEffectMono(); mono.inputImage = image
            image = mono.outputImage ?? image
        }
        if brightness != 0 {
            let exposure = CIFilter.exposureAdjust(); exposure.inputImage = image; exposure.ev = Float(brightness * Self.maxExposure)
            image = exposure.outputImage ?? image
        }
        guard let out = Self.context.createCGImage(image, from: CIImage(cgImage: cg).extent) else { return photo }
        return UIImage(cgImage: out, scale: photo.scale, orientation: .up)
    }
}

extension UIImage {
    /// The picture upright (orientation `.up`), so filters see it the right way round.
    var upright: UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default(); format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// A copy no longer than `side` pixels on its long edge, for quick previews while editing.
    func shrunk(toLongSide side: CGFloat) -> UIImage {
        let long = max(size.width, size.height) * scale
        guard long > side else { return upright }
        let k = side / long
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        let target = CGSize(width: (size.width * scale * k).rounded(), height: (size.height * scale * k).rounded())
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }

    /// The picture turned a quarter clockwise, drawn upright so its orientation is plain `.up`.
    var rotatedClockwise: UIImage {
        let format = UIGraphicsImageRendererFormat.default(); format.scale = scale
        let turned = CGSize(width: size.height, height: size.width)
        return UIGraphicsImageRenderer(size: turned, format: format).image { ctx in
            ctx.cgContext.translateBy(x: turned.width / 2, y: turned.height / 2)
            ctx.cgContext.rotate(by: .pi / 2)
            draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }
}

/// Full-screen editing of a photo story. Touch the macros card to drag or pinch it; touch anywhere else to drag or pinch
/// the photo. Double-tap either to put it back. The Look tab colours the photo. Done hands back the layout, the photo
/// (turned, if it was rotated) and the finish.
struct PhotoStoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppAccent.storageKey) private var accentRaw = AppAccent.standard.rawValue
    var card: UIImage
    var design: ShareDesign
    var onDone: (PhotoLayout, UIImage, PhotoFinish) -> Void

    /// The full photo, turned if rotated; the finish goes on at the end.
    @State private var photo: UIImage
    /// A small copy of the photo with the finish on, drawn while editing so sliders keep up.
    @State private var preview: UIImage
    /// Small copies of the photo in every look, for the Look tab's buttons.
    @State private var swatches: [PhotoFinish.Look: UIImage] = [:]
    @State private var layout: PhotoLayout
    @State private var finish: PhotoFinish
    @State private var tab: Tab = .card
    /// What the finger that's down is moving, picked by where it first touched.
    @State private var active: Target?
    /// The layout when the current drag or pinch began, so each gesture moves from where things were.
    @State private var dragStart: PhotoLayout?
    @State private var pinchStart: PhotoLayout?
    @State private var snap = Snap()
    /// Earlier states, newest last, for Undo.
    @State private var history: [Snapshot] = []

    enum Target { case card, photo }

    enum Tab: String, CaseIterable {
        case card, photo, look
        var title: String {
            switch self {
            case .card: String(localized: "Macros")
            case .photo: String(localized: "Photo")
            case .look: String(localized: "Look", comment: "Share image editor tab for photo colour looks and brightness")
            }
        }
    }

    /// Which lines the card is sitting on, shown as guides while dragging.
    struct Snap: Equatable { var x = false; var y = false; var top = false; var bottom = false }

    struct Snapshot { var layout: PhotoLayout; var finish: PhotoFinish; var photo: UIImage }

    init(photo: UIImage, card: UIImage, design: ShareDesign, layout: PhotoLayout, finish: PhotoFinish = PhotoFinish(),
         onDone: @escaping (PhotoLayout, UIImage, PhotoFinish) -> Void) {
        self.card = card; self.design = design; self.onDone = onDone
        let upright = photo.upright
        _photo = State(initialValue: upright)
        _preview = State(initialValue: finish.apply(to: upright.shrunk(toLongSide: Self.previewSide)))
        _layout = State(initialValue: layout); _finish = State(initialValue: finish)
    }

    /// Long enough for a sharp preview at full zoom on a phone screen, small enough to filter as a slider moves.
    private static let previewSide: CGFloat = 1600

    private var accent: Color { AppAccent.resolvedColor(accentRaw) }
    private var standard: PhotoLayout { .standard(for: design) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                canvas
                controls
            }
            .padding()
            .navigationTitle("Edit photo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: undo) { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(history.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onDone(layout, photo, finish); dismiss() }.fontWeight(.semibold)
                }
            }
            .sensoryFeedback(.selection, trigger: snap) { old, new in
                (new.x && !old.x) || (new.y && !old.y) || (new.top && !old.top) || (new.bottom && !old.bottom)
            }
            .task(id: ObjectIdentifier(photo)) { await makeSwatches() }
        }
    }

    // MARK: Canvas

    private var canvas: some View {
        GeometryReader { geo in
            let s = PhotoLayout.story
            let k = min(geo.size.width / s.width, geo.size.height / s.height)
            PhotoStory(photo: preview, card: card, design: design, layout: layout)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: s.width * k, height: s.height * k, alignment: .topLeading)
                .overlay { overlays(k: k) }
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .contentShape(Rectangle())
                .gesture(drag(k: k).simultaneously(with: pinch(k: k)))
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { value in doubleTap(at: value.location, k: k) })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement()
                .accessibilityLabel(tab == .card ? "Macros card on your photo" : "Your photo")
                .accessibilityHint(tab == .card ? "Swipe up or down to resize the card. Use the actions to move it." : "Swipe up or down to zoom.")
                .accessibilityAdjustableAction { direction in
                    let step: CGFloat = direction == .increment ? 1.1 : 1 / 1.1
                    record()
                    update { tab == .card ? ($0.cardWidth *= step) : ($0.zoom *= step) }
                }
                .accessibilityAction(named: "Move up") { nudge(0, -40) }
                .accessibilityAction(named: "Move down") { nudge(0, 40) }
                .accessibilityAction(named: "Move left") { nudge(-40, 0) }
                .accessibilityAction(named: "Move right") { nudge(40, 0) }
        }
    }

    /// While the card is moving: the strips story apps cover, an outline round the card, and the lines it has snapped to.
    private func overlays(k: CGFloat) -> some View {
        let s = PhotoLayout.story
        let moving = active == .card
        let frame = layout.cardFrame
        return ZStack(alignment: .topLeading) {
            if moving {
                VStack(spacing: 0) {
                    coveredStrip(height: PhotoLayout.coveredTop * k, text: "Story buttons")
                    Spacer(minLength: 0)
                    coveredStrip(height: PhotoLayout.coveredBottom * k, text: "Reply bar")
                }
                .transition(.opacity)
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(width: frame.width * k, height: frame.height * k)
                    .offset(x: frame.minX * k, y: frame.minY * k)
            }
            if snap.x { Rectangle().fill(accent).frame(width: 1.5).frame(maxHeight: .infinity).offset(x: s.width / 2 * k - 0.75) }
            if snap.y { Rectangle().fill(accent).frame(height: 1.5).frame(maxWidth: .infinity).offset(y: s.height / 2 * k - 0.75) }
            if snap.top { Rectangle().fill(accent).frame(height: 1.5).frame(maxWidth: .infinity).offset(y: PhotoLayout.coveredTop * k) }
            if snap.bottom {
                Rectangle().fill(accent).frame(height: 1.5).frame(maxWidth: .infinity).offset(y: (s.height - PhotoLayout.coveredBottom) * k)
            }
        }
        .frame(width: s.width * k, height: s.height * k, alignment: .topLeading)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: snap)
        .animation(.easeOut(duration: 0.2), value: moving)
    }

    private func coveredStrip(height: CGFloat, text: LocalizedStringKey) -> some View {
        Color.black.opacity(0.35)
            .overlay { Text(text).font(.roboto(.caption2, weight: .semibold)).foregroundStyle(.white.opacity(0.85)) }
            .frame(height: height)
    }

    /// Whether a point on the canvas (in story points) is on the card, with a little give round the edge for fingers.
    private func onCard(_ point: CGPoint) -> Bool { layout.cardFrame.insetBy(dx: -14, dy: -14).contains(point) }

    private func storyPoint(_ p: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: p.x / k, y: p.y / k) }

    /// Picks what a new touch moves and records the state for Undo, once per gesture.
    private func begin(at point: CGPoint) {
        guard active == nil else { return }
        record()
        let target: Target = onCard(point) ? .card : .photo
        active = target
        if tab != .look { tab = target == .card ? .card : .photo }
    }

    private func end() {
        guard dragStart == nil, pinchStart == nil else { return }
        active = nil
        snap = Snap()
        dropUnchanged()
    }

    /// Forgets the last Undo step when nothing changed after it, such as a tap that didn't move anything.
    private func dropUnchanged() {
        if let last = history.last, last.layout == layout, last.finish == finish, last.photo === photo { history.removeLast() }
    }

    private func drag(k: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                begin(at: storyPoint(value.startLocation, k: k))
                let base = dragStart ?? layout
                if dragStart == nil { dragStart = layout }
                let dx = value.translation.width / k, dy = value.translation.height / k
                var next = layout
                switch active ?? .photo {
                case .card:
                    let (centre, lines) = snapped(CGPoint(x: base.cardCentre.x + dx, y: base.cardCentre.y + dy), height: base.cardHeight)
                    snap = lines
                    next.cardCentre = centre
                case .photo:
                    next.pan = CGSize(width: base.pan.width + dx, height: base.pan.height + dy)
                }
                layout = next.clamped(photo: photo.size, design: design)
            }
            .onEnded { _ in dragStart = nil; end() }
    }

    /// The card's centre pulled onto the story's centre lines, or its top or bottom edge onto the strips story apps cover,
    /// when it's within a few points of them.
    private func snapped(_ centre: CGPoint, height: CGFloat) -> (CGPoint, Snap) {
        let s = PhotoLayout.story, reach: CGFloat = 6
        var c = centre, lines = Snap()
        if abs(c.x - s.width / 2) < reach { c.x = s.width / 2; lines.x = true }
        if abs(c.y - s.height / 2) < reach { c.y = s.height / 2; lines.y = true }
        else if abs(c.y - height / 2 - PhotoLayout.coveredTop) < reach { c.y = PhotoLayout.coveredTop + height / 2; lines.top = true }
        else if abs(c.y + height / 2 - (s.height - PhotoLayout.coveredBottom)) < reach {
            c.y = s.height - PhotoLayout.coveredBottom - height / 2; lines.bottom = true
        }
        return (c, lines)
    }

    private func pinch(k: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                begin(at: storyPoint(value.startLocation, k: k))
                let base = pinchStart ?? layout
                if pinchStart == nil { pinchStart = layout }
                var next = layout
                switch active ?? .photo {
                case .card: next.cardWidth = base.cardWidth * value.magnification
                case .photo: next.zoom = base.zoom * value.magnification
                }
                layout = next.clamped(photo: photo.size, design: design)
            }
            .onEnded { _ in pinchStart = nil; end() }
    }

    /// Double-tap the card to put it back in its standard place, or the photo to frame it fresh.
    private func doubleTap(at location: CGPoint, k: CGFloat) {
        let point = storyPoint(location, k: k)
        if onCard(point) {
            guard layout.cardCentre != standard.cardCentre || layout.cardWidth != standard.cardWidth else { return }
            record()
            withAnimation(.snappy) { update { $0.cardCentre = standard.cardCentre; $0.cardWidth = standard.cardWidth } }
        } else {
            guard !layout.framingIsStandard else { return }
            record()
            withAnimation(.snappy) { update { $0.zoom = 1; $0.pan = .zero } }
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 12) {
            Picker("Edit", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            Group {
                switch tab {
                case .card: cardControls
                case .photo: photoControls
                case .look: lookControls
                }
            }
            .frame(minHeight: 124, alignment: .top)

            Text(tip).font(.roboto(.caption)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .contentTransition(.opacity).animation(.default, value: tab)
        }
        .font(.roboto(.subheadline))
    }

    private var tip: String {
        switch tab {
        case .card: String(localized: "Drag the card to move it and pinch to resize. It snaps clear of the story buttons. Double-tap to put it back.")
        case .photo: String(localized: "Drag the photo to frame your food and pinch to zoom. Double-tap to reset.")
        case .look: String(localized: "Pick a look and brightness for your photo. The card stays as it is.")
        }
    }

    private var cardControls: some View {
        VStack(spacing: 12) {
            slider(value: binding(\.cardWidth), in: PhotoLayout.widthRange(for: design), label: "Card size",
                   low: "textformat.size.smaller", high: "textformat.size.larger")
            if design.isTransparent {
                slider(value: binding(\.shade), in: PhotoLayout.shadeRange, label: "Shade behind the words",
                       low: "sun.max", high: "moon")
            }
            HStack(spacing: 10) {
                placeButton("Top", systemImage: "arrow.up.to.line", y: PhotoLayout.coveredTop + layout.cardHeight / 2)
                placeButton("Middle", systemImage: "arrow.up.and.down", y: PhotoLayout.story.height / 2)
                placeButton("Bottom", systemImage: "arrow.down.to.line", y: PhotoLayout.story.height - PhotoLayout.coveredBottom - layout.cardHeight / 2)
            }
            .buttonStyle(.bordered).controlSize(.small).tint(accent)
        }
    }

    /// Moves the card up or down to a spot clear of the story apps' buttons, keeping it where it is across.
    private func placeButton(_ title: LocalizedStringKey, systemImage: String, y target: CGFloat) -> some View {
        // Where the card can really go: a card as tall as the story has nowhere to move.
        let half = layout.cardHeight / 2
        let y = min(max(target, half), PhotoLayout.story.height - half)
        return Button {
            record()
            withAnimation(.snappy) { update { $0.cardCentre.y = y } }
        } label: {
            Label(title, systemImage: systemImage).frame(maxWidth: .infinity)
        }
        .disabled(abs(layout.cardCentre.y - y) < 0.5)
    }

    private var photoControls: some View {
        VStack(spacing: 12) {
            slider(value: binding(\.zoom), in: PhotoLayout.zoomRange, label: "Photo zoom",
                   low: "minus.magnifyingglass", high: "plus.magnifyingglass")
            HStack(spacing: 10) {
                Button(action: rotate) { Label("Rotate", systemImage: "rotate.right").frame(maxWidth: .infinity) }
                Button {
                    record()
                    withAnimation(.snappy) { layout = standard; finish = PhotoFinish(); refreshPreview() }
                } label: {
                    Label("Reset all", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
                }
                .disabled(layout == standard && finish.isOriginal)
            }
            .buttonStyle(.bordered).controlSize(.small).tint(accent)
        }
    }

    private var lookControls: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PhotoFinish.Look.allCases) { look in lookButton(look) }
                }
                .padding(.horizontal, 2).padding(.vertical, 2)
            }
            slider(value: brightnessBinding, in: -1 ... 1, label: "Brightness", low: "sun.min", high: "sun.max.fill")
        }
    }

    private func lookButton(_ look: PhotoFinish.Look) -> some View {
        let selected = finish.look == look
        return Button {
            guard !selected else { return }
            record()
            finish.look = look
            refreshPreview()
        } label: {
            VStack(spacing: 4) {
                Group {
                    if let swatch = swatches[look] { Image(uiImage: swatch).resizable().scaledToFill() }
                    else { Color.secondary.opacity(0.15) }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? accent : .clear, lineWidth: 2.5) }
                Text(look.name).font(.roboto(.caption2, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func slider(value: Binding<CGFloat>, in range: ClosedRange<CGFloat>, label: LocalizedStringKey,
                        low: String, high: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: low).foregroundStyle(.secondary).frame(width: 22)
            Slider(value: value, in: range) { editing in if editing { record() } else { dropUnchanged() } }
                .tint(accent)
                .accessibilityLabel(Text(label))
            Image(systemName: high).foregroundStyle(.secondary).frame(width: 22)
        }
    }

    private func binding(_ key: WritableKeyPath<PhotoLayout, CGFloat>) -> Binding<CGFloat> {
        Binding { layout[keyPath: key] } set: { value in update { $0[keyPath: key] = value } }
    }

    private var brightnessBinding: Binding<CGFloat> {
        Binding { CGFloat(finish.brightness) } set: { value in
            // Snaps to no change near the middle, so it's easy to go back to the photo as taken.
            finish.brightness = abs(value) < 0.04 ? 0 : Double(value)
            refreshPreview()
        }
    }

    // MARK: Changes

    private func update(_ change: (inout PhotoLayout) -> Void) {
        var next = layout
        change(&next)
        layout = next.clamped(photo: photo.size, design: design)
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        record()
        update {
            switch tab {
            case .card: $0.cardCentre.x += dx; $0.cardCentre.y += dy
            case .photo, .look: $0.pan.width += dx; $0.pan.height += dy
            }
        }
    }

    /// Saves the state before a change, for Undo. Keeps the last 30.
    private func record() {
        history.append(Snapshot(layout: layout, finish: finish, photo: photo))
        if history.count > 30 { history.removeFirst() }
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        let turned = last.photo !== photo
        withAnimation(.snappy) {
            layout = last.layout
            finish = last.finish
            photo = last.photo
        }
        refreshPreview()
        if turned { swatches = [:] }
    }

    private func refreshPreview() {
        preview = finish.apply(to: photo.shrunk(toLongSide: Self.previewSide))
    }

    /// Turns the photo a quarter clockwise and frames it fresh, since the old framing no longer fits it.
    private func rotate() {
        record()
        photo = photo.rotatedClockwise
        swatches = [:]
        update { $0.zoom = 1; $0.pan = .zero }
        refreshPreview()
    }

    /// A small square of the photo in each look, made off the main thread.
    private func makeSwatches() async {
        let small = photo.shrunk(toLongSide: 160)
        let made = await Task.detached(priority: .userInitiated) {
            Dictionary(uniqueKeysWithValues: PhotoFinish.Look.allCases.map { ($0, PhotoFinish(look: $0).apply(to: small)) })
        }.value
        swatches = made
    }
}
