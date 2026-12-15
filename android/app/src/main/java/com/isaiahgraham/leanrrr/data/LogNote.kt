package com.isaiahgraham.leanrrr.data

// A port of LogNote and AppStore.logNote(for:) in ios/MacroMenu/Models.swift. The alert itself is LogNoteAlert in FoodDetail.kt.

/** A chain's `logNote`, waiting to be read before something from that chain is logged or added. OK carries on. */
class LogNote(val chain: String, val title: String, val message: String, val proceed: () -> Unit)

object LogNotes {
    /** The chains whose note this phone has shown, comma-separated (a string array in UserDefaults on iOS). */
    const val SEEN_KEY = "leanr.logNotes.seen"

    fun seen(raw: String?): Set<String> = raw?.split(",")?.filter { it.isNotEmpty() }?.toSet() ?: emptySet()

    /** `raw` with `chain` added to the chains already shown. */
    fun marking(chain: String, raw: String?): String {
        val list = raw?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()
        return (if (chain in list) list else list + chain).joinToString(",")
    }

    /**
     * The note to show first when these are about to be logged: one of their chains has a `logNote` this phone hasn't shown yet.
     * Null means go ahead. `proceed` is what OK does.
     */
    fun note(items: List<Portion>, chain: (String) -> Chain?, seen: Set<String>, proceed: () -> Unit): LogNote? {
        for (id in items.map { it.food.chain }) {
            if (id in seen) continue
            val found = chain(id) ?: continue
            val note = found.logNote?.takeIf { it.isNotEmpty() } ?: continue
            return LogNote(id, found.name, note, proceed)
        }
        return null
    }
}

/** The note to show before logging or adding these, if one of their chains has one this phone hasn't shown. */
fun AppStore.logNote(items: List<Portion>, proceed: () -> Unit): LogNote? =
    LogNotes.note(items, ::chain, LogNotes.seen(Prefs.string(LogNotes.SEEN_KEY)), proceed)

fun AppStore.markLogNoteSeen(chain: String) = Prefs.set(LogNotes.SEEN_KEY, LogNotes.marking(chain, Prefs.string(LogNotes.SEEN_KEY)))
