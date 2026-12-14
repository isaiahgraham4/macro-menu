package com.isaiahgraham.leanrrr.feature.settings

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import com.google.android.play.core.review.ReviewManagerFactory

/**
 * Google Play's in-app review sheet (StoreKit's requestReview on iOS, b9f27b9). The rules for when to ask live in
 * Progress's ReviewPrompt; [SettingsInstall] plugs this in as its `request`. Play decides whether the sheet shows and
 * reports nothing back either way.
 */
object PlayReview {
    fun request(context: Context) {
        val activity = context.activity() ?: return
        runCatching {
            val manager = ReviewManagerFactory.create(activity)
            manager.requestReviewFlow().addOnCompleteListener { task ->
                if (task.isSuccessful && !activity.isFinishing) runCatching { manager.launchReviewFlow(activity, task.result) }
            }
        }
    }

    private tailrec fun Context.activity(): Activity? = when (this) {
        is Activity -> this
        is ContextWrapper -> baseContext.activity()
        else -> null
    }
}
