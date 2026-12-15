package com.isaiahgraham.leanrrr.meal

import com.isaiahgraham.leanrrr.feature.meal.SharingRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Community foods is off in the EU: the checks from ios/Tests/AppChecks.swift (commit 638b40a). */
class CommunityCountryTest {
    @Test fun offInTheEu() {
        // By store country first, the phone's country only until that's known.
        assertEquals(27, SharingRules.euStorefronts.size)
        assertEquals(27, SharingRules.euRegions.size)
        assertFalse(SharingRules.communityAllowed(storefront = "DEU", region = "AU"))
        assertFalse(SharingRules.communityAllowed(storefront = "fra", region = null))
        assertTrue(SharingRules.communityAllowed(storefront = "AUS", region = "DE"))
        assertTrue(SharingRules.communityAllowed(storefront = "GBR", region = null) && SharingRules.communityAllowed(storefront = "NOR", region = null) &&
            SharingRules.communityAllowed(storefront = "CHE", region = null))
        assertTrue(!SharingRules.communityAllowed(storefront = null, region = "IE") && !SharingRules.communityAllowed(storefront = "", region = "NL"))
        assertTrue(SharingRules.communityAllowed(storefront = null, region = "AU") && SharingRules.communityAllowed(storefront = null, region = null))
        // Android goes by two-letter SIM, network and region codes, in any case.
        assertFalse(SharingRules.communityAllowed(storefront = null, region = "it"))
        assertTrue(SharingRules.communityAllowed(storefront = null, region = "nz"))
    }
}
