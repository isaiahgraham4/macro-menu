package com.isaiahgraham.leanrrr.feature.meal

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.RotateRight
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.BrightnessHigh
import androidx.compose.material.icons.filled.BrightnessLow
import androidx.compose.material.icons.filled.DarkMode
import androidx.compose.material.icons.filled.LightMode
import androidx.compose.material.icons.filled.PhotoSizeSelectLarge
import androidx.compose.material.icons.filled.PhotoSizeSelectSmall
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.VerticalAlignBottom
import androidx.compose.material.icons.filled.VerticalAlignCenter
import androidx.compose.material.icons.filled.VerticalAlignTop
import androidx.compose.material.icons.filled.ZoomIn
import androidx.compose.material.icons.filled.ZoomOut
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import com.isaiahgraham.leanrrr.ui.theme.Leanr
import com.isaiahgraham.leanrrr.ui.theme.LeanrType
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

// A port of PhotoStoryEditor.swift: where the photo and the macros card sit on a photo story (PhotoLayout), a colour look
// and brightness for the photo (PhotoFinish), and the full-screen direct-touch editor, built with Compose gestures.

/** Where the photo and the macros card sit on a photo story, in the story's own 360 × 640 points. */
data class PhotoLayout(
    /** 1 fills the story; more zooms in. */
    val zoom: Float = 1f,
    /** How far the photo is moved from centre. */
    val panX: Float = 0f,
    val panY: Float = 0f,
    val cardX: Float,
    val cardY: Float,
    val cardWidth: Float,
    /** How dark the photo goes behind the Clear card's white words, 0 to the top of [SHADE_RANGE]. */
    val shade: Float = 0.3f,
) {
    val cardHeight: Float get() = cardWidth * STORY_HEIGHT / STORY_WIDTH
    val cardLeft: Float get() = cardX - cardWidth / 2
    val cardTop: Float get() = cardY - cardHeight / 2

    /** The photo framing on its own, with the card left where it is. */
    val framingIsStandard: Boolean get() = zoom == 1f && panX == 0f && panY == 0f

    /** Whether a point on the story is on the card, with a little give round the edge for fingers. */
    fun onCard(x: Float, y: Float): Boolean =
        x >= cardLeft - 14 && x <= cardLeft + cardWidth + 14 && y >= cardTop - 14 && y <= cardTop + cardHeight + 14

    /** Keeps the card on the story and the photo covering it, with no gaps at the edges. */
    fun clamped(photoWidth: Float, photoHeight: Float, design: ShareDesign): PhotoLayout {
        val z = zoom.coerceIn(ZOOM_RANGE)
        val width = cardWidth.coerceIn(widthRange(design))
        val halfW = width / 2; val halfH = width * STORY_HEIGHT / STORY_WIDTH / 2
        // The whole card stays on the story, so it's never cut off at an edge.
        val x = cardX.coerceIn(halfW, max(halfW, STORY_WIDTH - halfW))
        val y = cardY.coerceIn(halfH, max(halfH, STORY_HEIGHT - halfH))
        var px = panX; var py = panY
        if (photoWidth > 0 && photoHeight > 0) {
            val fill = max(STORY_WIDTH / photoWidth, STORY_HEIGHT / photoHeight) * z
            val spareX = max(0f, (photoWidth * fill - STORY_WIDTH) / 2); val spareY = max(0f, (photoHeight * fill - STORY_HEIGHT) / 2)
            px = panX.coerceIn(-spareX, spareX); py = panY.coerceIn(-spareY, spareY)
        }
        return copy(zoom = z, panX = px, panY = py, cardX = x, cardY = y, cardWidth = width, shade = shade.coerceIn(SHADE_RANGE))
    }

    companion object {
        /** The same 360 × 640 as the share card. */
        const val STORY_WIDTH = 360f
        const val STORY_HEIGHT = 640f

        /**
         * The strips at the top and bottom of a story that Instagram and TikTok cover with their own buttons and reply bar
         * (about 250 and 340 pixels of 1920). The card is put clear of them, and snaps to their edges.
         */
        const val COVERED_TOP = 84f
        const val COVERED_BOTTOM = 112f
        const val SIDE_MARGIN = 18f

        val ZOOM_RANGE = 1f..4f
        val SHADE_RANGE = 0f..0.7f

        /**
         * The Clear card's words straight across the photo; any other design as a half-width card in the bottom corner,
         * sitting just above the story's reply bar so nothing covers it.
         */
        fun standard(design: ShareDesign): PhotoLayout {
            if (design.isTransparent) return PhotoLayout(cardX = STORY_WIDTH / 2, cardY = STORY_HEIGHT / 2, cardWidth = STORY_WIDTH)
            val w = STORY_WIDTH * 0.5f; val h = w * STORY_HEIGHT / STORY_WIDTH
            return PhotoLayout(cardX = SIDE_MARGIN + w / 2, cardY = STORY_HEIGHT - COVERED_BOTTOM - h / 2, cardWidth = w)
        }

        /** How small and big the card may go: the Clear card's words stay readable, a solid card never hides the whole photo. */
        fun widthRange(design: ShareDesign): ClosedFloatingPointRange<Float> =
            if (design.isTransparent) STORY_WIDTH * 0.45f..STORY_WIDTH else STORY_WIDTH * 0.25f..STORY_WIDTH * 0.9f
    }
}

/**
 * A colour look and brightness for the photo under a story card. Drawn as a colour filter over the photo, so the photo
 * itself is never changed (Core Image filters on iOS; colour matrices here).
 */
data class PhotoFinish(val look: Look = Look.ORIGINAL, /** −1 to 1: darker to brighter. */ val brightness: Float = 0f) {
    val isOriginal: Boolean get() = look == Look.ORIGINAL && brightness == 0f

    enum class Look(val title: String) {
        ORIGINAL("Original"), VIVID("Vivid"), WARM("Warm"), COOL("Cool"), FADE("Fade"), MONO("Mono")
    }

    /** The filter to draw the photo with, or null when nothing is changed. */
    val colorFilter: ColorFilter? get() = matrix()?.let { ColorFilter.colorMatrix(ColorMatrix(it)) }

    /** A 4 × 5 colour matrix (offsets out of 255) for this finish, or null for the photo as taken. */
    fun matrix(): FloatArray? {
        if (isOriginal) return null
        var m = when (look) {
            Look.ORIGINAL -> IDENTITY
            // Richer colour and a touch more contrast.
            Look.VIVID -> concat(saturation(1.3f), contrast(1.06f))
            // A golden or blue tint, like moving the white balance about 900 K either way.
            Look.WARM -> scale(1.08f, 1.02f, 0.88f)
            Look.COOL -> scale(0.9f, 0.98f, 1.1f)
            // Soft and washed out: less contrast and colour, the blacks lifted.
            Look.FADE -> concat(concat(saturation(0.75f), contrast(0.82f)), scale(1f, 1f, 1f, 12f))
            Look.MONO -> saturation(0f)
        }
        if (brightness != 0f) {
            // Full brightness either way is this many stops, enough to rescue a dim photo without blowing out the plate.
            val k = 2f.pow(brightness * MAX_EXPOSURE)
            m = concat(m, scale(k, k, k))
        }
        return m
    }

    companion object {
        private const val MAX_EXPOSURE = 0.7f
        private val IDENTITY = floatArrayOf(1f, 0f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 0f, 1f, 0f)

        private fun scale(r: Float, g: Float, b: Float, offset: Float = 0f) =
            floatArrayOf(r, 0f, 0f, 0f, offset, 0f, g, 0f, 0f, offset, 0f, 0f, b, 0f, offset, 0f, 0f, 0f, 1f, 0f)

        private fun saturation(s: Float): FloatArray {
            val r = 0.213f * (1 - s); val g = 0.715f * (1 - s); val b = 0.072f * (1 - s)
            return floatArrayOf(r + s, g, b, 0f, 0f, r, g + s, b, 0f, 0f, r, g, b + s, 0f, 0f, 0f, 0f, 0f, 1f, 0f)
        }

        private fun contrast(c: Float): FloatArray { val t = 127.5f * (1 - c); return scale(c, c, c, t) }

        /** `first`, then `then`. */
        private fun concat(first: FloatArray, then: FloatArray): FloatArray {
            val out = FloatArray(20)
            for (i in 0 until 4) {
                for (j in 0 until 5) {
                    var sum = if (j == 4) then[i * 5 + 4] else 0f
                    for (k in 0 until 4) sum += then[i * 5 + k] * first[k * 5 + j]
                    out[i * 5 + j] = sum
                }
            }
            return out
        }
    }
}

/** The picture turned a quarter clockwise. */
fun ImageBitmap.rotatedClockwise(): ImageBitmap {
    val source = asAndroidBitmap()
    val turn = android.graphics.Matrix().apply { postRotate(90f) }
    return Bitmap.createBitmap(source, 0, 0, source.width, source.height, turn, true).asImageBitmap()
}

/** A copy no longer than `side` pixels on its long edge, for the Look tab's buttons. */
private fun ImageBitmap.shrunk(side: Int): ImageBitmap {
    val long = max(width, height)
    if (long <= side) return this
    val k = side.toFloat() / long
    return Bitmap.createScaledBitmap(asAndroidBitmap(), max(1, (width * k).roundToInt()), max(1, (height * k).roundToInt()), true).asImageBitmap()
}

private enum class EditTarget { CARD, PHOTO }

private enum class EditTab(val title: String) { CARD("Macros"), PHOTO("Photo"), LOOK("Look") }

/** Which lines the card is sitting on, shown as guides while dragging. */
private data class Snap(val x: Boolean = false, val y: Boolean = false, val top: Boolean = false, val bottom: Boolean = false)

private data class EditSnapshot(val layout: PhotoLayout, val finish: PhotoFinish, val photo: ImageBitmap)

/**
 * Full-screen editing of a photo story. Touch the macros card to drag or pinch it; touch anywhere else to drag or pinch the
 * photo. Double-tap either to put it back. The Look tab colours the photo. Done hands back the layout, the photo (turned,
 * if it was rotated) and the finish. `card` draws the card at its own 360 × 640 size.
 */
@Composable
fun PhotoStoryEditor(
    photo: ImageBitmap,
    design: ShareDesign,
    layout: PhotoLayout,
    finish: PhotoFinish,
    onCancel: () -> Unit,
    onDone: (PhotoLayout, ImageBitmap, PhotoFinish) -> Unit,
    card: @Composable () -> Unit,
) {
    val c = Leanr.colours
    val haptics = LocalHapticFeedback.current
    var picture by remember { mutableStateOf(photo) }
    var current by remember { mutableStateOf(layout) }
    var look by remember { mutableStateOf(finish) }
    var tab by remember { mutableStateOf(EditTab.CARD) }
    /** What the finger that's down is moving, picked by where it first touched. */
    var active by remember { mutableStateOf<EditTarget?>(null) }
    var snap by remember { mutableStateOf(Snap()) }
    /** Earlier states, newest last, for Undo. */
    val history = remember { mutableStateListOf<EditSnapshot>() }
    val standard = PhotoLayout.standard(design)
    val thumbnail = remember(picture) { picture.shrunk(160) }
    BackHandler(onBack = onCancel)

    fun clamp(l: PhotoLayout) = l.clamped(picture.width.toFloat(), picture.height.toFloat(), design)
    fun update(change: (PhotoLayout) -> PhotoLayout) { current = clamp(change(current)) }
    /** Saves the state before a change, for Undo. Keeps the last 30. */
    fun record() {
        history.add(EditSnapshot(current, look, picture))
        if (history.size > 30) history.removeAt(0)
    }
    /** Forgets the last Undo step when nothing changed after it, such as a tap that didn't move anything. */
    fun dropUnchanged() {
        val last = history.lastOrNull() ?: return
        if (last.layout == current && last.finish == look && last.photo === picture) history.removeAt(history.lastIndex)
    }
    fun undo() {
        val last = history.removeLastOrNull() ?: return
        current = last.layout; look = last.finish; picture = last.photo
    }
    fun nudge(dx: Float, dy: Float) {
        record()
        update { if (tab == EditTab.CARD) it.copy(cardX = it.cardX + dx, cardY = it.cardY + dy) else it.copy(panX = it.panX + dx, panY = it.panY + dy) }
    }
    fun setSnap(new: Snap) {
        val old = snap
        if ((new.x && !old.x) || (new.y && !old.y) || (new.top && !old.top) || (new.bottom && !old.bottom)) {
            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        }
        snap = new
    }

    Column(Modifier.fillMaxSize().background(c.paper).statusBarsPadding().navigationBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = onCancel) { Text("Cancel", color = c.accent) }
            Text("Edit photo", style = LeanrType.headline, color = c.text, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
            IconButton(onClick = ::undo, enabled = history.isNotEmpty()) {
                Icon(Icons.AutoMirrored.Filled.Undo, "Undo", tint = if (history.isNotEmpty()) c.accent else c.tertiaryText)
            }
            TextButton(onClick = { onDone(current, picture, look) }) { Text("Done", color = c.accent, fontWeight = FontWeight.SemiBold) }
        }

        // The canvas: the story as it will be shared, scaled to fit, taking the touches.
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
            val density = LocalDensity.current
            val boxW = constraints.maxWidth.toFloat(); val boxH = constraints.maxHeight.toFloat()
            /** Screen pixels per story point. */
            val k = min(boxW / PhotoLayout.STORY_WIDTH, boxH / PhotoLayout.STORY_HEIGHT)
            val widthPx = PhotoLayout.STORY_WIDTH * k; val heightPx = PhotoLayout.STORY_HEIGHT * k
            val storyScale = widthPx / (CARD_WIDTH * 3f)
            val moving = active == EditTarget.CARD
            Box(Modifier.align(Alignment.Center).size(with(density) { widthPx.toDp() }, with(density) { heightPx.toDp() })
                .clip(RoundedCornerShape(18.dp))
                .semantics {
                    contentDescription = if (tab == EditTab.CARD) "Macros card on your photo" else "Your photo"
                    customActions = listOf(
                        CustomAccessibilityAction("Move up") { nudge(0f, -40f); true },
                        CustomAccessibilityAction("Move down") { nudge(0f, 40f); true },
                        CustomAccessibilityAction("Move left") { nudge(-40f, 0f); true },
                        CustomAccessibilityAction("Move right") { nudge(40f, 0f); true },
                        CustomAccessibilityAction("Bigger") { record(); update { if (tab == EditTab.CARD) it.copy(cardWidth = it.cardWidth * 1.1f) else it.copy(zoom = it.zoom * 1.1f) }; true },
                        CustomAccessibilityAction("Smaller") { record(); update { if (tab == EditTab.CARD) it.copy(cardWidth = it.cardWidth / 1.1f) else it.copy(zoom = it.zoom / 1.1f) }; true },
                    )
                }
                .pointerInput(k, design) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        // Picks what this touch moves and records the state for Undo, once per gesture.
                        record()
                        val target = if (current.onCard(down.position.x / k, down.position.y / k)) EditTarget.CARD else EditTarget.PHOTO
                        active = target
                        if (tab != EditTab.LOOK) tab = if (target == EditTarget.CARD) EditTab.CARD else EditTab.PHOTO
                        // Where the card would be without snapping, so it can pull away from a guide again.
                        var rawX = current.cardX; var rawY = current.cardY
                        while (true) {
                            val event = awaitPointerEvent()
                            if (event.changes.none { it.pressed }) break
                            val zoom = event.calculateZoom(); val pan = event.calculatePan()
                            if (zoom == 1f && pan == Offset.Zero) continue
                            when (target) {
                                EditTarget.CARD -> {
                                    rawX += pan.x / k; rawY += pan.y / k
                                    val width = (current.cardWidth * zoom).coerceIn(PhotoLayout.widthRange(design))
                                    val (x, y, lines) = snapped(rawX, rawY, width * PhotoLayout.STORY_HEIGHT / PhotoLayout.STORY_WIDTH)
                                    setSnap(lines)
                                    update { it.copy(cardX = x, cardY = y, cardWidth = width) }
                                }
                                EditTarget.PHOTO -> update { it.copy(panX = it.panX + pan.x / k, panY = it.panY + pan.y / k, zoom = it.zoom * zoom) }
                            }
                            event.changes.forEach { if (it.positionChanged()) it.consume() }
                        }
                        active = null
                        snap = Snap()
                        dropUnchanged()
                    }
                }
                .pointerInput(k, design) {
                    // Double-tap the card to put it back in its standard place, or the photo to frame it fresh.
                    detectTapGestures(onDoubleTap = { p ->
                        if (current.onCard(p.x / k, p.y / k)) {
                            if (current.cardX != standard.cardX || current.cardY != standard.cardY || current.cardWidth != standard.cardWidth) {
                                record(); update { it.copy(cardX = standard.cardX, cardY = standard.cardY, cardWidth = standard.cardWidth) }
                            }
                        } else if (!current.framingIsStandard) {
                            record(); update { it.copy(zoom = 1f, panX = 0f, panY = 0f) }
                        }
                    })
                }) {
                Box(Modifier.layout { m, cs ->
                    val p = m.measure(Constraints.fixed((CARD_WIDTH * 3f).toInt(), (CARD_HEIGHT * 3f).toInt()))
                    layout(cs.maxWidth, cs.maxHeight) { p.placeWithLayer(0, 0) { scaleX = storyScale; scaleY = storyScale; transformOrigin = TransformOrigin(0f, 0f) } }
                }) {
                    StoryFrame { PhotoStory(picture, design, current, look, card) }
                }
                // While the card is moving: the strips story apps cover, an outline round the card, and the lines it has snapped to.
                if (moving) {
                    CoveredStrip("Story buttons", with(density) { (PhotoLayout.COVERED_TOP * k).toDp() }, Modifier.align(Alignment.TopStart))
                    CoveredStrip("Reply bar", with(density) { (PhotoLayout.COVERED_BOTTOM * k).toDp() }, Modifier.align(Alignment.BottomStart))
                }
                val accent = c.accent
                Canvas(Modifier.fillMaxSize()) {
                    val line = 1.5.dp.toPx()
                    if (moving) {
                        drawRoundRect(Color.White.copy(alpha = 0.9f), topLeft = Offset(current.cardLeft * k, current.cardTop * k),
                            size = Size(current.cardWidth * k, current.cardHeight * k), cornerRadius = CornerRadius(8.dp.toPx()),
                            style = Stroke(line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
                    }
                    if (snap.x) drawLine(accent, Offset(size.width / 2, 0f), Offset(size.width / 2, size.height), line)
                    if (snap.y) drawLine(accent, Offset(0f, size.height / 2), Offset(size.width, size.height / 2), line)
                    if (snap.top) drawLine(accent, Offset(0f, PhotoLayout.COVERED_TOP * k), Offset(size.width, PhotoLayout.COVERED_TOP * k), line)
                    if (snap.bottom) {
                        val y = (PhotoLayout.STORY_HEIGHT - PhotoLayout.COVERED_BOTTOM) * k
                        drawLine(accent, Offset(0f, y), Offset(size.width, y), line)
                    }
                }
            }
        }

        // The controls.
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                EditTab.entries.forEachIndexed { i, t ->
                    SegmentedButton(selected = tab == t, onClick = { tab = t }, shape = SegmentedButtonDefaults.itemShape(i, EditTab.entries.size),
                        colors = SegmentedButtonDefaults.colors(activeContainerColor = c.accent.copy(alpha = 0.16f), activeContentColor = c.text)) {
                        Text(t.title, style = LeanrType.subheadline)
                    }
                }
            }
            Column(Modifier.heightIn(min = 124.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                when (tab) {
                    EditTab.CARD -> {
                        EditSlider(current.cardWidth, PhotoLayout.widthRange(design), "Card size", Icons.Filled.PhotoSizeSelectSmall, Icons.Filled.PhotoSizeSelectLarge,
                            ::record, ::dropUnchanged) { v -> update { it.copy(cardWidth = v) } }
                        if (design.isTransparent) {
                            EditSlider(current.shade, PhotoLayout.SHADE_RANGE, "Shade behind the words", Icons.Filled.LightMode, Icons.Filled.DarkMode,
                                ::record, ::dropUnchanged) { v -> update { it.copy(shade = v) } }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            // Moves the card up or down to a spot clear of the story apps' buttons, keeping it where it is across.
                            val half = current.cardHeight / 2
                            listOf(
                                Triple("Top", Icons.Filled.VerticalAlignTop, PhotoLayout.COVERED_TOP + half),
                                Triple("Middle", Icons.Filled.VerticalAlignCenter, PhotoLayout.STORY_HEIGHT / 2),
                                Triple("Bottom", Icons.Filled.VerticalAlignBottom, PhotoLayout.STORY_HEIGHT - PhotoLayout.COVERED_BOTTOM - half),
                            ).forEach { (title, icon, target) ->
                                // Where the card can really go: a card as tall as the story has nowhere to move.
                                val y = target.coerceIn(half, max(half, PhotoLayout.STORY_HEIGHT - half))
                                EditButton(title, icon, Modifier.weight(1f), enabled = abs(current.cardY - y) >= 0.5f) {
                                    record(); update { it.copy(cardY = y) }
                                }
                            }
                        }
                    }
                    EditTab.PHOTO -> {
                        EditSlider(current.zoom, PhotoLayout.ZOOM_RANGE, "Photo zoom", Icons.Filled.ZoomOut, Icons.Filled.ZoomIn,
                            ::record, ::dropUnchanged) { v -> update { it.copy(zoom = v) } }
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            // Turns the photo a quarter clockwise and frames it fresh, since the old framing no longer fits it.
                            EditButton("Rotate", Icons.AutoMirrored.Filled.RotateRight, Modifier.weight(1f)) {
                                record()
                                picture = picture.rotatedClockwise()
                                update { it.copy(zoom = 1f, panX = 0f, panY = 0f) }
                            }
                            EditButton("Reset all", Icons.Filled.RestartAlt, Modifier.weight(1f), enabled = !(current == standard && look.isOriginal)) {
                                record(); current = clamp(standard); look = PhotoFinish()
                            }
                        }
                    }
                    EditTab.LOOK -> {
                        Row(Modifier.horizontalScroll(rememberScrollState()).padding(2.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            PhotoFinish.Look.entries.forEach { option ->
                                val selected = look.look == option
                                Column(Modifier.clickable(onClickLabel = option.title) {
                                    if (!selected) { record(); look = look.copy(look = option) }
                                }.semantics { this.selected = selected }, horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Image(thumbnail, option.title, contentScale = ContentScale.Crop, colorFilter = PhotoFinish(option).colorFilter,
                                        modifier = Modifier.size(52.dp).clip(RoundedCornerShape(10.dp))
                                            .border(2.5.dp, if (selected) c.accent else Color.Transparent, RoundedCornerShape(10.dp)))
                                    Text(option.title, style = LeanrType.caption2.copy(fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal),
                                        color = if (selected) c.text else c.secondaryText)
                                }
                            }
                        }
                        // Snaps to no change near the middle, so it's easy to go back to the photo as taken.
                        EditSlider(look.brightness, -1f..1f, "Brightness", Icons.Filled.BrightnessLow, Icons.Filled.BrightnessHigh,
                            ::record, ::dropUnchanged) { v -> look = look.copy(brightness = if (abs(v) < 0.04f) 0f else v) }
                    }
                }
            }
            Text(when (tab) {
                EditTab.CARD -> "Drag the card to move it and pinch to resize. It snaps clear of the story buttons. Double-tap to put it back."
                EditTab.PHOTO -> "Drag the photo to frame your food and pinch to zoom. Double-tap to reset."
                EditTab.LOOK -> "Pick a look and brightness for your photo. The card stays as it is."
            }, style = LeanrType.caption, color = c.secondaryText, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        }
    }
}

/**
 * The card's centre pulled onto the story's centre lines, or its top or bottom edge onto the strips story apps cover,
 * when it's within a few points of them.
 */
private fun snapped(x: Float, y: Float, height: Float): Triple<Float, Float, Snap> {
    val reach = 6f
    var cx = x; var cy = y; var lines = Snap()
    val w = PhotoLayout.STORY_WIDTH; val h = PhotoLayout.STORY_HEIGHT
    if (abs(cx - w / 2) < reach) { cx = w / 2; lines = lines.copy(x = true) }
    if (abs(cy - h / 2) < reach) { cy = h / 2; lines = lines.copy(y = true) }
    else if (abs(cy - height / 2 - PhotoLayout.COVERED_TOP) < reach) { cy = PhotoLayout.COVERED_TOP + height / 2; lines = lines.copy(top = true) }
    else if (abs(cy + height / 2 - (h - PhotoLayout.COVERED_BOTTOM)) < reach) {
        cy = h - PhotoLayout.COVERED_BOTTOM - height / 2; lines = lines.copy(bottom = true)
    }
    return Triple(cx, cy, lines)
}

@Composable
private fun CoveredStrip(text: String, height: androidx.compose.ui.unit.Dp, modifier: Modifier) {
    Box(modifier.fillMaxWidth().height(height).background(Color.Black.copy(alpha = 0.35f)), contentAlignment = Alignment.Center) {
        Text(text, style = LeanrType.caption2.copy(fontWeight = FontWeight.SemiBold), color = Color.White.copy(alpha = 0.85f))
    }
}

/** A slider between two icons. Each drag is one Undo step. */
@Composable
private fun EditSlider(
    value: Float, range: ClosedFloatingPointRange<Float>, label: String, low: ImageVector, high: ImageVector,
    record: () -> Unit, finished: () -> Unit, onChange: (Float) -> Unit,
) {
    val c = Leanr.colours
    var sliding by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(low, null, tint = c.secondaryText, modifier = Modifier.width(22.dp))
        Slider(value = value.coerceIn(range), onValueChange = { if (!sliding) { record(); sliding = true }; onChange(it) },
            onValueChangeFinished = { sliding = false; finished() }, valueRange = range,
            colors = SliderDefaults.colors(thumbColor = c.accent, activeTrackColor = c.accent),
            modifier = Modifier.weight(1f).semantics { contentDescription = label })
        Icon(high, null, tint = c.secondaryText, modifier = Modifier.width(22.dp))
    }
}

@Composable
private fun EditButton(title: String, icon: ImageVector, modifier: Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    val c = Leanr.colours
    val tint = if (enabled) c.accent else c.tertiaryText
    OutlinedButton(onClick = onClick, enabled = enabled, modifier = modifier, contentPadding = PaddingValues(horizontal = 8.dp, vertical = 6.dp)) {
        Icon(icon, null, tint = tint, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(6.dp))
        Text(title, style = LeanrType.subheadline, color = tint, maxLines = 1)
    }
}

/**
 * Your photo filling a story with the card on it, placed by `layout`: by default the Clear card's words straight across the
 * photo and any other design as a small card in the bottom corner, so the food stays in view. `card` draws the card at its
 * own 360 × 640 size; it's scaled to the layout's width.
 */
@Composable
fun PhotoStory(photo: ImageBitmap, design: ShareDesign, layout: PhotoLayout? = null, finish: PhotoFinish = PhotoFinish(), card: @Composable () -> Unit) {
    val l = layout ?: PhotoLayout.standard(design)
    val fill = max(CARD_WIDTH / photo.width.toFloat(), CARD_HEIGHT / photo.height.toFloat())
    Box(Modifier.size(CARD_WIDTH.dp, CARD_HEIGHT.dp).clip(androidx.compose.ui.graphics.RectangleShape)) {
        Image(photo, null, contentScale = ContentScale.FillBounds, colorFilter = finish.colorFilter,
            modifier = Modifier.align(Alignment.Center).offset(l.panX.dp, l.panY.dp)
                .layout { m, _ ->
                    // The photo at the size that fills the story, even where that's bigger than the story, so panning shows the rest.
                    val w = (photo.width * fill).dp.roundToPx(); val h = (photo.height * fill).dp.roundToPx()
                    val p = m.measure(Constraints.fixed(w, h))
                    layout(CARD_WIDTH.dp.roundToPx(), CARD_HEIGHT.dp.roundToPx()) {
                        p.placeWithLayer((CARD_WIDTH.dp.roundToPx() - w) / 2, (CARD_HEIGHT.dp.roundToPx() - h) / 2) { scaleX = l.zoom; scaleY = l.zoom }
                    }
                })
        if (design.isTransparent) {
            // A flat dim, so white words read over a bright plate. How dark is set in the editor.
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = l.shade)))
            PlacedCard(l, rounded = false, card)
        } else {
            PlacedCard(l, rounded = true, card)
        }
    }
}

/** The card at the layout's place and size. A solid card's corners and shadow keep their look at any size. */
@Composable
private fun PlacedCard(l: PhotoLayout, rounded: Boolean, card: @Composable () -> Unit) {
    val scale = l.cardWidth / CARD_WIDTH
    // 12 and 10 points on the half-width card.
    val k = l.cardWidth / (CARD_WIDTH * 0.5f)
    val shape = RoundedCornerShape((12 * k).dp)
    var modifier = Modifier.offset(l.cardLeft.dp, l.cardTop.dp).size(l.cardWidth.dp, l.cardHeight.dp)
    if (rounded) modifier = modifier.shadow((10 * k).dp, shape).clip(shape)
    Box(modifier) {
        Box(Modifier.layout { m, _ ->
            val p = m.measure(Constraints.fixed(CARD_WIDTH.dp.roundToPx(), CARD_HEIGHT.dp.roundToPx()))
            layout((p.width * scale).roundToInt(), (p.height * scale).roundToInt()) {
                p.placeWithLayer(0, 0) { scaleX = scale; scaleY = scale; transformOrigin = TransformOrigin(0f, 0f) }
            }
        }) { card() }
    }
}
