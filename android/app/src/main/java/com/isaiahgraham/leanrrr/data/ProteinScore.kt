package com.isaiahgraham.leanrrr.data

import kotlin.math.min
import kotlin.math.roundToLong

/**
 * Protein for the calories, out of 10: 1 g of protein for every 10 Cal scores 10 (100 Cal with 10 g of protein is a 10).
 * It looks at protein and energy only, so it says nothing about how healthy a food is. A port of ProteinScore.swift.
 */
object ProteinScore {
    /** Grams of protein per 10 Cal that earn a 10. */
    const val FULL_MARKS = 1.0
    /** Below this the energy is too small for the ratio to mean anything (water, black coffee, diet soft drink). */
    const val MINIMUM_CALORIES = 5.0

    /** The score from 0 to 10, to one decimal place, or null when there are too few calories to score. */
    fun score(protein: Double, calories: Double): Double? {
        if (!calories.isFinite() || !protein.isFinite() || calories < MINIMUM_CALORIES || protein < 0) return null
        val perTen = protein / (calories / 10)
        return (min(10.0, perTen / FULL_MARKS * 10) * 10).roundToLong() / 10.0
    }
    fun score(total: Nutrition): Double? = score(total.p, total.cal)
    fun score(food: Food): Double? = score(food.p, food.cal)

    /**
     * A whole day's score: protein eaten against the day's protein target, out of 10. Reaching the target is a 10,
     * half of it a 5. Null when there's no protein target to measure against.
     */
    fun dayScore(protein: Double, target: Double?): Double? {
        if (target == null || !target.isFinite() || target <= 0 || !protein.isFinite() || protein < 0) return null
        return (min(10.0, protein / target * 10) * 10).roundToLong() / 10.0
    }

    /** "7.5" or "10", for "7.5/10". */
    fun text(score: Double): String = score.number

    /** A word for the score, so the number has a meaning at a glance. */
    fun label(score: Double): String = when {
        score >= 8 -> "Excellent"
        score >= 6 -> "Great"
        score >= 4 -> "Good"
        score >= 2 -> "Fair"
        else -> "Low"
    }

    data class Source(val title: String, val url: String)

    /** The rules the score's bars are measured against (see `ProteinScoreSources`). */
    val sources = listOf(
        Source("EU Regulation 1924/2006, nutrition claims (Annex)", "https://eur-lex.europa.eu/eli/reg/2006/1924/oj"),
        Source("NHMRC Nutrient Reference Values: macronutrient balance", "https://www.eatforhealth.gov.au/nutrient-reference-values/chronic-disease/macronutrient-balance"),
    )

    const val DISCLAIMER = "Protein for the calories only. It isn't a health rating: fibre, sugar, salt, fat and the rest still matter."

    /** Under a day's score, which measures progress to the target instead of protein for the calories. */
    fun dayNote(target: Double): String = "How much of your ${target.number} g protein target you've had. Reaching it scores 10."
}
