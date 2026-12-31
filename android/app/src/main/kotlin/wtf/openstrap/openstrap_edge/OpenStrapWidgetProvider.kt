package wtf.openstrap.openstrap_edge

import android.content.Context
import android.content.SharedPreferences
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews

/**
 * Home-screen metrics widget — the Android sibling of OpenStrapWidget.swift.
 *
 * IT IS THE SAME THREE RINGS AS HOME: Recovery · Strain · Sleep, in that order,
 * the number inside the ring and its name under it. It used to be four rings
 * (Ready · Strain · Sleep · HRV) with the number inside, which was the previous
 * design system's home screen; HRV stopped being one of Home's rings in the
 * rebuild and lives on OvernightWidgetProvider instead.
 *
 * Renders the snapshot WidgetService.push() writes through home_widget; the app
 * broadcasts an update after every derive and every foreground. There is no
 * network on this side — updatePeriodMillis only re-renders the cached snapshot
 * so the theme and the staleness rule stay honest when the app hasn't run.
 *
 * Layouts like the iOS families: bare rings (one narrow or low row),
 * three columns (4x1), the rings with the day's
 * word and the battery (2x2), and the columns over four tiles (4x3). The card
 * does not grow past what its face needs. On Android 12+
 * the launcher picks by live size; below that we choose from the widget's own.
 */
open class OpenStrapWidgetProvider : FaceWidgetProvider() {

    override fun faces(context: Context, prefs: SharedPreferences, side: Float?): List<Pair<SizeF, RemoteViews>> {
        val f = face(prefs)
        fun up(w: Float, from: Float, to: Float, face: Face) =
            StrapWidgets.growing(context, w, from, to) { f.build(context, prefs, face) }
        val one = if (f.numbersInside) listOf(
            SizeF(110f, 40f) to f.build(context, prefs, Face.MINI),
            SizeF(160f, 40f) to f.build(context, prefs, Face.STRIP),
        ) else listOf(
            SizeF(110f, 40f) to overnight(context, prefs, Room.LOW),
            SizeF(110f, 84f) to overnight(context, prefs, Room.NARROW),
            SizeF(160f, 84f) to overnight(context, prefs, Room.ROW),
        )
        return one + (SizeF(110f, 110f) to f.build(context, prefs, Face.SMALL)) +
            twoRows(context, side, 150f, { f.build(context, prefs, Face.SMALL) }) { f.build(context, prefs, Face.SQUARE) } +
            (SizeF(250f, 96f) to f.build(context, prefs, Face.WIDE)) +
            up(320f, 145f, 172f, Face.TALL) +
            up(250f, 340f, if (f.numbersInside) 400f else 345f, Face.LARGE)
    }

    /** The room there is: bare rings in one narrow or low row, 2x2 at two sizes,
     *  three columns at two sizes, and the columns over the day's other numbers. */
    internal enum class Face { MINI, STRIP, SMALL, SQUARE, WIDE, TALL, LARGE }

    /** One ring's three views and the icon that goes in its dial. The views
     *  are positions (left, middle, right), whichever ring fills them. */
    internal class Slot(
        val key: String,
        val label: String,
        val iconRes: Int,
        val dial: Int,
        val cap: Int,
        val value: Int,
        val sub: Int,
    )

    internal open val slots = listOf(
        Slot("recovery", "Recovery", R.drawable.ic_widget_recovery,
            R.id.dial_recovery, R.id.cap_recovery, R.id.val_recovery, R.id.sub_recovery),
        Slot("strain", "Strain", R.drawable.ic_widget_strain,
            R.id.dial_strain, R.id.cap_strain, R.id.val_strain, R.id.sub_strain),
        Slot("sleep", "Sleep", R.drawable.ic_widget_sleep,
            R.id.dial_sleep, R.id.cap_sleep, R.id.val_sleep, R.id.sub_sleep),
    )

    /**
     * Who draws this widget. Settings › Vitals only publishes no recovery or
     * strain ring (`vitals_only`, with both slots empty), so the main widget
     * draws the Vitals widget's face — Resting HR · HRV · Sleep — as Today's
     * tile does in the app.
     */
    internal open fun face(prefs: SharedPreferences): OpenStrapWidgetProvider =
        if (prefs.getBoolean("vitals_only", false)) VitalsWidgetProvider() else this

    internal fun build(context: Context, prefs: SharedPreferences, face: Face): RemoteViews {
        val w = StrapWidgets
        val pal = w.pal(prefs)

        val small = face == Face.SMALL || face == Face.SQUARE
        if (numbersInside) {
            return if (small) smallToday(context, prefs, if (face == Face.SMALL) 40 else 60)
            else buildRings(context, prefs, pal, face)
        }

        val layout = if (small) R.layout.widget_vitals_small else R.layout.widget_openstrap
        val dialDp = if (small) 30 else if (face == Face.WIDE) 36 else 44
        val strokeDp = if (small) 4.5f else 6f
        val views = RemoteViews(context.packageName, layout)
        views.setInt(R.id.widget_root, "setBackgroundResource", pal.bgRes)
        views.setOnClickPendingIntent(R.id.widget_root, w.openAppIntent(context))

        var gap: Pair<String, String>? = null

        for (slot in slots) {
            val r = ring(prefs, slot.key)
            val accent = accent(slot.key, prefs, pal)
            val tint = r.color(accent, pal)
            views.setImageViewBitmap(slot.dial, dial(context, prefs, slot, r, dialDp, strokeDp, pal, tint))
            views.setTextViewText(slot.cap, name(prefs, slot))
            views.setTextColor(slot.cap, pal.ink2)
            // The absence takes the SENTENCE colour rather than the numeral
            // one, because it is a sentence: "No sleep" in full-weight ink
            // would read as a score.
            views.setTextViewText(slot.value, r.value)
            views.setTextColor(slot.value, if (r.measured) pal.ink else pal.ink2)
            if (!small) {
                // A word is no reading, and is set smaller than one.
                views.fit(context, slot.value, r.value, if (r.numeral) 17f else 13f,
                    if (face == Face.WIDE) 70 else 90, whole = true)
                // One row of cells has no line for the range: the gauge shows it.
                if (face == Face.WIDE) views.size(context, slot.cap, 12f)
                views.line(slot.sub, if (face == Face.WIDE) "" else sub(prefs, slot, r), pal.inkMuted)
            }
            if (gap == null && r.why.isNotEmpty()) gap = name(prefs, slot) to r.why
        }
        if (!small) {
            // Dial, name, reading and range need all of a short card.
            if (face == Face.WIDE) views.snug(context, 10, 4)
            // One row of cells has no line for the reason either: the word
            // under the ring already says it is missing.
            gapRow(views, gap.takeIf { face != Face.WIDE }, pal)
            more(context, prefs, views, face, vitals = false, foot = gap == null, pal = pal)
        }
        return views
    }

    /** The first ring that is missing and said why. One line is what a
     *  widget can afford; the rest is one tap away in the app. */
    private fun gapRow(views: RemoteViews, gap: Pair<String, String>?, pal: StrapWidgets.Pal) {
        views.setViewVisibility(R.id.gap_row, if (gap == null) View.GONE else View.VISIBLE)
        if (gap == null) return
        views.setTextViewText(R.id.gap_row, "${gap.first} · ${gap.second}")
        views.setTextColor(R.id.gap_row, pal.inkMuted)
    }

    /** The ring's name, in the app's language. */
    private fun name(prefs: SharedPreferences, slot: Slot) = StrapWidgets.word(prefs, slot.key, slot.label)

    /** The large face's tiles, and the last sync with the battery where there
     *  is a line for them. */
    private fun more(context: Context, prefs: SharedPreferences, views: RemoteViews, face: Face,
                     vitals: Boolean, foot: Boolean, pal: StrapWidgets.Pal) {
        val m = More(prefs)
        if (face == Face.LARGE) views.tiles(context, prefs, m, vitals, pal)
        else views.setViewVisibility(R.id.tiles, View.GONE)
        // Under Vitals' four lines there is room only at the usual text size.
        if (foot && (face == Face.LARGE || face == Face.TALL && !numbersInside && roomy(context))) views.footLine(context, m, pal)
        else views.setViewVisibility(R.id.foot_row, View.GONE)
    }

    /** At the usual text size, as against one turned up in Settings. */
    private fun roomy(context: Context) = context.resources.configuration.fontScale <= 1.15f

    /** False for the Vitals widget: its gauges keep the icon inside. */
    internal open val numbersInside = true

    /** Three columns, each as Today draws it. */
    private fun buildRings(
        context: Context,
        prefs: SharedPreferences,
        pal: StrapWidgets.Pal,
        face: Face,
    ): RemoteViews {
        val rings = slots.map { it to ring(prefs, it.key) }
        val gap = rings.firstOrNull { it.second.why.isNotEmpty() }
        // The rings give way to the words under them.
        val words = rings.any { it.second.word.isNotEmpty() }
        val tall = face == Face.TALL || face == Face.LARGE
        val large = face == Face.LARGE
        val m = More(prefs)
        val bare = face == Face.MINI || face == Face.STRIP
        val size = when {
            face == Face.MINI -> 32
            face == Face.STRIP -> 42
            large -> if (roomy(context)) 74 else 60
            gap != null -> if (tall) 62 else 34
            words -> if (tall) 78 else 50
            else -> if (tall) 96 else 66
        }
        val views = RemoteViews(context.packageName, R.layout.widget_rings)
        views.setInt(R.id.widget_root, "setBackgroundResource", pal.bgRes)
        views.setOnClickPendingIntent(R.id.widget_root, StrapWidgets.openAppIntent(context))
        if (large && !roomy(context) || face == Face.WIDE) views.snug(context, 10, 4)
        if (bare) views.snug(context, 6, 4)
        for ((slot, r) in rings) {
            StrapWidgets.numberDial(
                context, views,
                StrapWidgets.NumberDial(slot.dial, slot.value, slot.cap, slot.sub),
                name(prefs, slot), r, accent(slot.key, prefs, pal), slot.iconRes, size, pal,
                if (large && slot.key == "strain" && r.measured) m.aim else -1.0,
            )
            if (face == Face.WIDE) {
                views.size(context, slot.cap, 12f)
                views.size(context, slot.sub, 11f)
            }
            if (bare) {
                views.setViewVisibility(slot.cap, View.GONE)
                views.setViewVisibility(slot.sub, View.GONE)
            }
            // The large face has room for one fact under each name.
            if (large) {
                val k = Trio.entries.first { it.key == slot.key }
                views.line(slot.sub, k.fact(r, m), pal.inkMuted)
                views.size(context, slot.cap, 13f)
                views.size(context, slot.sub, 12f)
            }
        }
        gapRow(views, gap?.takeIf { !bare }?.let { name(prefs, it.first) to it.second.why }, pal)
        more(context, prefs, views, face, vitals = true, foot = gap == null, pal = pal)
        return views
    }

    /** The ring [key] as published; the Vitals widget reads its sleep ring
     *  against your average instead. */
    internal open fun ring(prefs: SharedPreferences, key: String): StrapWidgets.RingData =
        StrapWidgets.ring(prefs, key)

    /** The dial bitmap for [slot]: the plain arc here; the Vitals widget
     *  draws its two gauges instead. */
    internal open fun dial(
        context: Context,
        prefs: SharedPreferences,
        slot: Slot,
        r: StrapWidgets.RingData,
        sizeDp: Int,
        strokeDp: Float,
        pal: StrapWidgets.Pal,
        tint: Int,
    ): android.graphics.Bitmap =
        StrapWidgets.dialBitmap(context, sizeDp, strokeDp, pal.track, tint, r.frac, slot.iconRes, r.arcs)

    /** The line under the number: what Dart published for the ring. */
    internal open fun sub(prefs: SharedPreferences, slot: Slot, r: StrapWidgets.RingData): String = r.sub

    /** Recovery wears its band's colour (from the published tier — the
     *  cut-offs are never re-derived here), the other two their domain accent. */
    internal open fun accent(key: String, prefs: SharedPreferences, pal: StrapWidgets.Pal): Int =
        when (key) {
            "recovery" -> StrapWidgets.tierColor(StrapWidgets.readInt(prefs, "readiness_tier", -1), pal)
            "strain" -> pal.move
            else -> pal.sleep
        }
}
