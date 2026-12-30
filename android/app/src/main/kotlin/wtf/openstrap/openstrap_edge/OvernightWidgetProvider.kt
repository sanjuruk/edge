package wtf.openstrap.openstrap_edge

import android.content.Context
import android.content.SharedPreferences

/**
 * The two things the band actually MEASURED while you slept — the Android
 * sibling of OpenStrapOvernightWidget.swift. HRV is not one of Home's three
 * rings, so this is where that number lives. Drawn by [overnight], which the
 * Recovery widget uses too in Vitals only.
 */
class OvernightWidgetProvider : FaceWidgetProvider() {
    override fun faces(context: Context, prefs: SharedPreferences, side: Float?) =
        oneRing(context, side) { overnight(context, prefs, it) }
}
