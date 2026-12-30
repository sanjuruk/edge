package wtf.openstrap.openstrap_edge

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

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
 * Three layouts, like the iOS families: the rings with the day's word and the
 * battery (2x2), three columns (4x2) drawn larger where the launcher's cells are
 * taller, and those columns over four tiles (4x4). On Android 12+
 * the launcher picks by live size; below that we choose from the widget's own.
 */
open class OpenStrapWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) render(context, appWidgetManager, id, widgetData)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        render(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))
    }

    private fun render(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        prefs: SharedPreferences,
    ) {
        val f = face(prefs)
        manager.updateAppWidget(id, StrapWidgets.bySize(manager, id, listOf(
            SizeF(110f, 110f) to f.build(context, prefs, Face.SMALL),
            SizeF(150f, 145f) to f.build(context, prefs, Face.SQUARE),
            SizeF(250f, 110f) to f.build(context, prefs, Face.WIDE),
            SizeF(320f, 145f) to f.build(context, prefs, Face.TALL),
            SizeF(250f, 340f) to f.build(context, prefs, Face.LARGE),
        )))
    }

    /** The room there is: 2x2 at two sizes, three columns at two sizes, and the
     *  columns over the day's other numbers. */
    internal enum class Face { SMALL, SQUARE, WIDE, TALL, LARGE }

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

        // `has_data` alone was never enough: it is frozen when the app pushes,
        // so a phone that stops syncing keeps a week-old readiness on the home
        // screen looking exactly like this morning's. StrapWidgets.fresh() ages
        // `updated_at` here, on every render.
        if (!w.fresh(prefs)) return w.noData(context, pal)

        val small = face == Face.SMALL || face == Face.SQUARE
        if (numbersInside) {
            return if (small) smallToday(context, prefs, if (face == Face.SMALL) 40 else 60)
            else buildRings(context, prefs, pal, face)
        }

        val layout = if (small) R.layout.widget_vitals_small else R.layout.widget_openstrap
        val dialDp = if (small) 30 else 44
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
                views.setTextViewText(slot.sub, sub(prefs, slot, r))
                views.setTextColor(slot.sub, pal.inkMuted)
            }
            if (gap == null && r.why.isNotEmpty()) gap = name(prefs, slot) to r.why
        }
        if (!small) {
            // Dial, name, reading and range need all of a short card.
            if (face == Face.WIDE) snug(context, views)
            gapRow(views, gap, pal)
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

    /** Less padding above and below, where the lines need the height. */
    private fun snug(context: Context, views: RemoteViews) {
        val d = context.resources.displayMetrics.density
        val side = (10 * d).toInt()
        val end = (4 * d).toInt()
        views.setViewPadding(R.id.widget_root, side, end, side, end)
    }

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
        val tall = face != Face.WIDE
        val large = face == Face.LARGE
        val m = More(prefs)
        val size = when {
            large -> if (roomy(context)) 74 else 60
            gap != null -> if (tall) 62 else 36
            words -> if (tall) 78 else 50
            else -> if (tall) 96 else 66
        }
        val views = RemoteViews(context.packageName, R.layout.widget_rings)
        views.setInt(R.id.widget_root, "setBackgroundResource", pal.bgRes)
        views.setOnClickPendingIntent(R.id.widget_root, StrapWidgets.openAppIntent(context))
        if (large && !roomy(context)) snug(context, views)
        for ((slot, r) in rings) {
            StrapWidgets.numberDial(
                context, views,
                StrapWidgets.NumberDial(slot.dial, slot.value, slot.cap, slot.sub),
                name(prefs, slot), r, accent(slot.key, prefs, pal), slot.iconRes, size, pal,
                if (large && slot.key == "strain" && r.measured) m.aim else -1.0,
            )
            // The large face has room for one fact under each name.
            if (large) {
                val k = Trio.entries.first { it.key == slot.key }
                views.line(slot.sub, k.fact(r, m), pal.inkMuted)
                views.size(context, slot.cap, 13f)
                views.size(context, slot.sub, 12f)
            }
        }
        gapRow(views, gap?.let { name(prefs, it.first) to it.second.why }, pal)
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
