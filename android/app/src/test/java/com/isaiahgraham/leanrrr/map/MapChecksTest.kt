package com.isaiahgraham.leanrrr.map

import com.isaiahgraham.leanrrr.feature.map.ChainPlace
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Which OpenStreetMap names count as a chain on the Map. */
class MapChecksTest {
    private fun place(id: String) = ChainPlace.all.getValue(id)

    @Test fun matchWordsStartAWord() {
        assertTrue(place("mcd").matches("McDonald's"))
        assertTrue(place("mcd").matches("McDonalds Werribee"))
        assertTrue(place("us-cfa").matches("Chick-fil-A"))
        assertTrue(place("us-innout").matches("In-N-Out Burger"))
        assertTrue(place("us-jacks").matches("Jack's Family Restaurants"))
        assertFalse(place("us-jacks").matches("Flapjacks Cafe"))
    }

    @Test fun shortNamesMustBeWholeWords() {
        assertTrue(place("uk-pret").matches("Pret A Manger"))
        assertTrue(place("uk-pret").matches("Pret"))
        assertFalse(place("uk-pret").matches("Auntie Anne's Pretzels"))
        assertTrue(place("uk-leon").matches("LEON"))
        assertFalse(place("uk-leon").matches("Napoleon's Bakery"))
        assertFalse(place("uk-leon").matches("Leonardo's Pizza"))
        assertTrue(place("uk-costa").matches("Costa Coffee"))
        assertFalse(place("uk-costa").matches("Costanza Deli"))
        assertTrue(place("uk-itsu").matches("itsu"))
    }
}
