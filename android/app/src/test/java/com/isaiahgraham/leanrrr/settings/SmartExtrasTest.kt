package com.isaiahgraham.leanrrr.settings

import com.isaiahgraham.leanrrr.billing.PremiumAccess
import com.isaiahgraham.leanrrr.billing.TrialReminder
import com.isaiahgraham.leanrrr.billing.TrialReminderBooking
import com.isaiahgraham.leanrrr.data.Food
import com.isaiahgraham.leanrrr.data.MenuCatalog
import com.isaiahgraham.leanrrr.data.MenuRegion
import com.isaiahgraham.leanrrr.feature.onboarding.FirstRun
import com.isaiahgraham.leanrrr.feature.onboarding.Goal
import com.isaiahgraham.leanrrr.feature.settings.AdaptiveTargets
import com.isaiahgraham.leanrrr.feature.settings.CalorieFloor
import com.isaiahgraham.leanrrr.feature.settings.MenuChangeAlerts
import com.isaiahgraham.leanrrr.feature.settings.TravelMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Duration
import java.time.LocalDateTime
import java.time.ZoneId

/** The Even Leanrrr smart extras, the trial reminder and who sees the paywall (the matching checks in ios/Tests/AppChecks.swift). */
class SmartExtrasTest {
    private val melbourne = ZoneId.of("Australia/Melbourne")
    private val trialStart = LocalDateTime.of(2026, 12, 3, 23, 30).atZone(melbourne).toInstant()
    private val trialEnds = trialStart.atZone(melbourne).plusDays(7).toInstant()
    private val trialEntitlement = PremiumAccess.Entitlement(PremiumAccess.YEARLY, expires = trialEnds.epochSecond, renews = true, trial = true)

    @Test fun trialReminderIsDayFiveAtTenAm() {
        val fire = TrialReminder.fireDate(trialEntitlement, trialStart, melbourne)!!
        val local = fire.atZone(melbourne)
        assertEquals(8, local.dayOfMonth)   // started 3 Dec late, reminded 8 Dec 10 am
        assertEquals(10, local.hour); assertEquals(0, local.minute)
        assertTrue(Duration.between(fire, trialEnds).seconds > 24 * 3600)   // still time to cancel
    }

    @Test fun trialReminderOnlyWhileItWillTurnIntoAPaidPlan() {
        val ends = trialEnds.epochSecond
        // Renewal unknown still reminds; set not to renew, not a trial, Lifetime, no end date, or already past: no reminder.
        assertNotNull(TrialReminder.fireDate(PremiumAccess.Entitlement(PremiumAccess.WEEKLY, ends, renews = null, trial = true), trialStart, melbourne))
        assertNull(TrialReminder.fireDate(PremiumAccess.Entitlement(PremiumAccess.YEARLY, ends, renews = false, trial = true), trialStart, melbourne))
        assertNull(TrialReminder.fireDate(PremiumAccess.Entitlement(PremiumAccess.YEARLY, ends, renews = true, trial = false), trialStart, melbourne))
        assertNull(TrialReminder.fireDate(PremiumAccess.Entitlement(PremiumAccess.YEARLY, ends, renews = true, trial = null), trialStart, melbourne))
        assertNull(TrialReminder.fireDate(PremiumAccess.Entitlement(PremiumAccess.LIFETIME, ends, renews = true, trial = true), trialStart, melbourne))
        assertNull(TrialReminder.fireDate(PremiumAccess.Entitlement(PremiumAccess.YEARLY, null, renews = true, trial = true), trialStart, melbourne))
        val fire = TrialReminder.fireDate(trialEntitlement, trialStart, melbourne)!!
        assertNull(TrialReminder.fireDate(trialEntitlement, fire.plusSeconds(60), melbourne))
        assertNull(TrialReminder.fireDate(null, trialStart, melbourne))
    }

    @Test fun trialReminderWording() {
        val withPrice = TrialReminder.body("A$35.00/year", trialEnds, melbourne)
        assertTrue(withPrice, withPrice.contains("A$35.00/year") && withPrice.contains("cancel") && withPrice.contains("10 Dec"))
        val without = TrialReminder.body(null, trialEnds, melbourne)
        assertTrue(!without.contains(" at ") && without.contains("cancel"))
        assertFalse(TrialReminder.ID.startsWith("reminder."))   // MealReminders clears everything under "reminder."
        assertFalse(withPrice.contains("Apple"))
    }

    @Test fun trialEndComesFromTheFreePhase() {
        val started = trialStart.toEpochMilli()
        assertEquals(trialEnds, TrialReminderBooking.trialEnd(started, "P1W", melbourne))
        assertEquals(trialStart.atZone(melbourne).plusDays(3).toInstant(), TrialReminderBooking.trialEnd(started, "P3D", melbourne))
        assertNull(TrialReminderBooking.trialEnd(started, "nonsense", melbourne))
        assertNull(TrialReminderBooking.trialEnd(started, "P0D", melbourne))
    }

    @Test fun trialStatusText() {
        assertTrue(PremiumAccess.statusText(trialEntitlement).startsWith("Free trial ends "))
        assertTrue(PremiumAccess.statusText(trialEntitlement).endsWith(", then renews"))
        assertFalse(PremiumAccess.statusText(trialEntitlement.copy(renews = false)).endsWith("renews"))
    }

    @Test fun adaptiveTargetsWeeklyTowardMaintenancePlusPace() {
        val now = trialStart.epochSecond
        assertTrue(AdaptiveTargets.isDue(null, now))
        assertFalse(AdaptiveTargets.isDue(now - 6 * 86400, now))
        assertTrue(AdaptiveTargets.isDue(now - 7 * 86400, now))
        assertEquals(2050.0, AdaptiveTargets.proposal(2200.0, 2600.0, -550.0))   // goal 2050, one step
        assertEquals(1950.0, AdaptiveTargets.proposal(1800.0, 2600.0, -550.0))   // capped at +150
        assertEquals(2250.0, AdaptiveTargets.proposal(2400.0, 2600.0, -550.0))   // capped at -150
        assertNull(AdaptiveTargets.proposal(2070.0, 2600.0, -550.0))             // within 50
        assertNull(AdaptiveTargets.proposal(1230.0, 1800.0, -1100.0))            // never under 1,200
        assertEquals(1200.0, AdaptiveTargets.proposal(1300.0, 1800.0, -1100.0))
        assertNull(AdaptiveTargets.proposal(2000.0, Double.NaN, 0.0))
    }

    @Test fun adaptiveTargetsPace() {
        // The calculator's Goal wins; otherwise a saved pace; otherwise the gap a hand-set target already has.
        assertEquals(-550.0 to false, AdaptiveTargets.pace(-550.0, -300.0, 1800.0, 2300.0))
        assertEquals(-300.0 to false, AdaptiveTargets.pace(null, -300.0, 1800.0, 2300.0))
        assertEquals(-500.0 to true, AdaptiveTargets.pace(null, null, 1800.0, 2310.0))
        assertEquals(-1100.0 to true, AdaptiveTargets.pace(null, null, 1000.0, 3000.0))   // capped at 1 kg a week
        // A hand-set 1,800 against 2,300 maintenance stays put instead of climbing to maintenance.
        assertNull(AdaptiveTargets.proposal(1800.0, 2300.0, -500.0))
    }

    @Test fun calorieFloor() {
        assertEquals(1200.0, CalorieFloor.target(1584.0, -1100.0), 0.0)
        assertTrue(CalorieFloor.holds(1584.0, -1100.0))
        assertEquals(1500.0, CalorieFloor.target(2600.0, -1100.0), 0.0)
        assertFalse(CalorieFloor.holds(2600.0, -1100.0))
        assertEquals(1100.0, CalorieFloor.target(1100.0, -275.0), 0.0)   // already under: not raised
        assertEquals(1100.0, CalorieFloor.target(1100.0, 0.0), 0.0)
        assertEquals(2050.0, CalorieFloor.target(1500.0, 550.0), 0.0)
    }

    @Test fun adaptiveTargetsMoveCarbs() {
        val adapted = AdaptiveTargets.values(mapOf("cal" to 2200.0, "p" to 150.0, "c" to 250.0, "f" to 60.0), 2000.0)
        assertEquals(mapOf("cal" to 2000.0, "p" to 150.0, "c" to 200.0, "f" to 60.0), adapted)   // carbs take the 200 Cal
        assertEquals(mapOf("cal" to 2000.0, "p" to 150.0), AdaptiveTargets.values(mapOf("cal" to 2200.0, "p" to 150.0), 2000.0))
    }

    @Test fun menuChangeAlerts() {
        val wrap = Food(id = "kfc:wrap", chain = "kfc", name = "Twister", kj = 1500.0, cal = 400.0, p = 20.0)
        val burger = Food(id = "kfc:burger", chain = "kfc", name = "Zinger", kj = 2000.0, cal = 500.0, p = 30.0)
        val chips = Food(id = "kfc:chips", chain = "kfc", name = "Chips", kj = 1200.0, cal = 300.0, p = 4.0)
        val old = MenuCatalog(foods = listOf(wrap, burger, chips))
        val new = MenuCatalog(foods = listOf(wrap.copy(cal = 450.0), chips.copy(cal = 310.0)))   // chips under the threshold
        val own = Food(id = "mine-9", name = "My shake", kj = 800.0, cal = 190.0, p = 30.0)
        val changes = MenuChangeAlerts.changes(listOf(wrap, burger, chips, own, wrap), old, new)
        assertEquals(listOf(MenuChangeAlerts.Change("Twister", MenuChangeAlerts.Kind.Changed(400.0, 450.0)),
            MenuChangeAlerts.Change("Zinger", MenuChangeAlerts.Kind.Removed)), changes)
        assertNull(MenuChangeAlerts.message(emptyList()))
        assertTrue(MenuChangeAlerts.message(listOf(changes[1]))!!.first.contains("Zinger"))
        assertTrue(MenuChangeAlerts.message(listOf(changes[0]))!!.second.contains("450"))
        assertTrue(MenuChangeAlerts.message(changes)!!.first.startsWith("2 "))
    }

    @Test fun travelMode() {
        val none = TravelMode.Action.None
        assertEquals(TravelMode.Action.SwitchTo(MenuRegion.NEW_ZEALAND), TravelMode.action(MenuRegion.AUSTRALIA, "NZ", "AU", null))
        assertEquals(none, TravelMode.action(MenuRegion.NEW_ZEALAND, "NZ", "NZ", MenuRegion.AUSTRALIA))
        assertEquals(TravelMode.Action.ReturnHome(MenuRegion.AUSTRALIA), TravelMode.action(MenuRegion.NEW_ZEALAND, "au", "NZ", MenuRegion.AUSTRALIA))
        assertEquals(none, TravelMode.action(MenuRegion.AUSTRALIA, "FR", "AU", null))            // no French menus
        assertEquals(none, TravelMode.action(MenuRegion.UNITED_STATES, "AU", "AU", null))        // browsing US menus from home
        assertEquals(none, TravelMode.action(MenuRegion.AUSTRALIA, null, null, null))
        // First check after switching travel mode on: in the phone's own country, hand-picked menus stay...
        assertEquals(none, TravelMode.action(MenuRegion.UNITED_STATES, "AU", null, null, deviceCountry = "AU"))
        // ...but switching it on while already overseas does switch.
        assertEquals(TravelMode.Action.SwitchTo(MenuRegion.NEW_ZEALAND), TravelMode.action(MenuRegion.AUSTRALIA, "NZ", null, null, deviceCountry = "AU"))
    }

    @Test fun whoSeesThePaywall() {
        // Existing installs (onboarding done) never see it; new installs get the revamp while subscriptions are on.
        assertNull(FirstRun.flow(onboardingCompleted = true, subscriptionsEnabled = true))
        assertNull(FirstRun.flow(onboardingCompleted = true, subscriptionsEnabled = false))
        assertEquals(FirstRun.Flow.REVAMP, FirstRun.flow(onboardingCompleted = false, subscriptionsEnabled = true))
        assertEquals(FirstRun.Flow.CLASSIC, FirstRun.flow(onboardingCompleted = false, subscriptionsEnabled = false))
        // Trial copy only when the offer Play gives this account starts free.
        assertEquals("P1W", FirstRun.freeTrial(listOf(0L to "P1W", 34_990_000L to "P1Y")))
        assertNull(FirstRun.freeTrial(listOf(34_990_000L to "P1Y")))
    }

    @Test fun firstRunGoalsAndPace() {
        assertEquals(setOf(Goal.MAINTAIN), FirstRun.toggle(setOf(Goal.LOSE, Goal.GAIN), Goal.MAINTAIN))
        assertEquals(setOf(Goal.LOSE), FirstRun.toggle(setOf(Goal.MAINTAIN), Goal.LOSE))
        assertEquals(setOf(Goal.LOSE, Goal.GAIN), FirstRun.toggle(setOf(Goal.LOSE), Goal.GAIN))
        assertEquals(-550.0, FirstRun.adjustment(setOf(Goal.LOSE), 0.5), 0.0)
        assertEquals(1100.0, FirstRun.adjustment(setOf(Goal.GAIN), 1.0), 0.0)
        assertEquals(0.0, FirstRun.adjustment(setOf(Goal.LOSE, Goal.GAIN), 1.0), 0.0)   // recomposition holds weight
    }
}
