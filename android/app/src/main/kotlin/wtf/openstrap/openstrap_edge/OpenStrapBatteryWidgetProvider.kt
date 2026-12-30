package wtf.openstrap.openstrap_edge

import android.content.Context
import android.content.SharedPreferences
import android.util.TypedValue
import android.widget.RemoteViews

/**
 * Band-battery widget — the Android sibling of OpenStrapBatteryWidget.swift.
 *
 * Battery is a live BLE value only the app knows (not part of /today), so this
 * never refreshes over the network: it renders the snapshot the app last wrote
 * (WidgetService.pushBattery → batt_pct / batt_charging / batt_name / batt_at)
 * while the band was connected. It says so in words until we have ever seen the
 * band, and the reading is muted once it's > 24 h old — we genuinely don't know the current
 * level if we haven't talked to the band. updatePeriodMillis re-renders every
 * ~6 h so the staleness flip happens without the app's help (it moves at most
 * once a day; see widget_band_battery_info.xml).
 */
class OpenStrapBatteryWidgetProvider : FaceWidgetProvider() {
    override val needsNight = false

    override fun faces(context: Context, prefs: SharedPreferences, side: Float?) =
        oneRing(context, side) { build(context, prefs, it) }

    private fun build(context: Context, prefs: SharedPreferences, room: Room): RemoteViews {
        val w = StrapWidgets
        val pal = w.pal(prefs)
        val pct = w.readInt(prefs, "batt_pct", -1).coerceAtMost(100)
        val name = (prefs.getString("batt_name", "") ?: "").trim().ifEmpty { "Band" }
        val stale = batteryStale(prefs)
        // "charging" is a fact about the moment the app last wrote, so it goes
        // stale with the level it came with. Mirrors BatteryEntry.chargingNow in
        // OpenStrapBatteryWidget.swift; keep the two in step.
        val b = Battery(pct, prefs.getBoolean("batt_charging", false) && !stale)
        val left = prefs.getString("batt_left", "") ?: ""

        // Red when low, as Today draws it, else the one green.
        val color = when {
            pct < 0 || stale -> pal.inkMuted
            b.low -> pal.bad
            else -> pal.good
        }
        // Dimming alone does not SAY anything: a reading we can no longer
        // vouch for names itself, exactly as it does on iOS.
        val caption = when {
            pct < 0 -> "Not connected yet"
            stale -> "Last known level"
            b.charging -> w.word(prefs, "batt_charging", "Charging")
            b.low -> w.word(prefs, "batt_low", "Low battery")
            else -> left.replaceFirstChar { it.uppercase() }.ifEmpty { name }
        }
        if (room.oneRow) {
            return oneRow(context, prefs, room, emptyList(), caption, "") { size ->
                val level = w.ringBitmap(context, size, size * 0.09f, pal.track, color, if (pct >= 0) pct / 100.0 else -1.0)
                setImageViewBitmap(R.id.dial_main, if (pct >= 0) level else w.withIcon(context, level,
                    R.drawable.ic_widget_band, pal.inkMuted))
                line(R.id.val_main, if (pct >= 0) "$pct%" else "", if (stale) pal.inkMuted else pal.ink)
                setTextViewTextSize(R.id.val_main, TypedValue.COMPLEX_UNIT_DIP, size * 0.27f)
                setTextColor(R.id.word, if (stale) pal.ink2 else pal.ink)
            }
        }
        val ringDp = if (room == Room.SQUARE) 90 else 68
        return face(context, R.layout.widget_band_battery, pal).apply {
            // Never seen the band: the track and its glyph only. A ring at empty
            // reads as "0%".
            setImageViewBitmap(R.id.ring_batt, w.ringBitmap(context, ringDp, ringDp * 0.1f,
                pal.track, color, if (pct >= 0) pct / 100.0 else -1.0))
            setImageViewBitmap(R.id.icon_batt, w.iconBitmap(context,
                if (b.charging) R.drawable.ic_widget_strain else R.drawable.ic_widget_band,
                pal.inkMuted, if (pct >= 0) ringDp / 6 else ringDp / 3))
            line(R.id.val_batt, if (pct >= 0) "$pct%" else "", if (stale) pal.inkMuted else pal.ink)
            setTextViewTextSize(R.id.val_batt, TypedValue.COMPLEX_UNIT_DIP, ringDp * 0.25f)
            line(R.id.name_batt, caption, if (stale) pal.ink2 else pal.ink)
            size(context, R.id.name_batt, if (ringDp > 80) 13f else 11f)
        }
    }
}
