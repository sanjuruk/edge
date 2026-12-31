package wtf.openstrap.openstrap_edge

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.os.Bundle
import android.text.format.DateUtils
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * What the faces share beyond the rings: the last sync, the band's battery, the
 * target, steps and the alarm. The Kotlin half of WidgetFaces.swift.
 */

/** A battery reading this old is not the band's level any more. 24 h less the
 *  6 h between the battery widget's own renders, so it never shows late. */
private const val BATTERY_STALE_SEC = 86_400L - 21_600L

/** Red under this, as on Today (`lowBattery`, home_screen.dart). */
internal const val BATTERY_LOW = 15

/** The band's level, while it is still the band's own. */
internal class Battery(val pct: Int, val charging: Boolean) {
    val low get() = pct < BATTERY_LOW && !charging
}

internal fun batteryStale(prefs: SharedPreferences): Boolean =
    System.currentTimeMillis() / 1000 - StrapWidgets.readLong(prefs, "batt_at", 0) > BATTERY_STALE_SEC

/** What `WidgetService` publishes beside the rings. Every field has a "nothing
 *  to say" value, and nothing is drawn for it. */
internal class More(prefs: SharedPreferences) {
    private val w = StrapWidgets
    private fun s(prefs: SharedPreferences, k: String) = prefs.getString(k, "") ?: ""

    val battery: Battery? = w.readInt(prefs, "batt_pct", -1).takeIf { it >= 0 && !batteryStale(prefs) }
        ?.let { Battery(it.coerceAtMost(100), prefs.getBoolean("batt_charging", false)) }

    /** "Synced 11:06", with its date once that is no longer today. */
    val synced: String = w.readLong(prefs, "synced_at", 0).let {
        if (it <= 0) "" else s(prefs, if (DateUtils.isToday(it * 1000)) "synced_today" else "synced_dated")
    }

    // The target and the steps are one day's, as strain is.
    private val today = w.readLong(prefs, "updated_at", 0).let { it <= 0 || DateUtils.isToday(it * 1000) }
    val aim = if (today) w.readDouble(prefs, "strain_aim", -1.0) else -1.0
    val aimLabel = if (today) s(prefs, "strain_aim_label") else ""
    val aimValue = if (today) s(prefs, "strain_aim_value") else ""
    val steps = if (today) s(prefs, "steps_value") else ""
    val stepsSub = if (today) s(prefs, "steps_sub") else ""
    val stepsFrac = if (today) w.readDouble(prefs, "steps_frac", -1.0) else -1.0

    private val alarmAt = w.readLong(prefs, "alarm_at", 0) * 1000
    /** An alarm that has passed is not the next one. */
    val alarmSet = alarmAt > System.currentTimeMillis()
    val alarmConfirmed = prefs.getBoolean("alarm_confirmed", false)
    val alarmTime = s(prefs, "alarm_time")
    val alarmDay: String = when {
        DateUtils.isToday(alarmAt) -> w.word(prefs, "today", "Today")
        DateUtils.isToday(alarmAt - DateUtils.DAY_IN_MILLIS) -> w.word(prefs, "tomorrow", "Tomorrow")
        else -> s(prefs, "alarm_date")
    }
}

/** A label over a number. */
internal class Figure(val label: String, val value: String, val unit: String = "")

/** The three home rings, for the faces that draw them without a name. */
internal enum class Trio(val key: String, val label: String, val icon: Int, val dial: Int, val value: Int) {
    RECOVERY("recovery", "Recovery", R.drawable.ic_widget_recovery, R.id.dial_recovery, R.id.val_recovery),
    STRAIN("strain", "Strain", R.drawable.ic_widget_strain, R.id.dial_strain, R.id.val_strain),
    SLEEP("sleep", "Sleep", R.drawable.ic_widget_sleep, R.id.dial_sleep, R.id.val_sleep);

    fun name(prefs: SharedPreferences) = StrapWidgets.word(prefs, key, label)

    fun accent(prefs: SharedPreferences, pal: StrapWidgets.Pal): Int = when (this) {
        RECOVERY -> StrapWidgets.tierColor(StrapWidgets.readInt(prefs, "readiness_tier", -1), pal)
        STRAIN -> pal.move
        SLEEP -> pal.sleep
    }

    /** The line under the name: Recovery's word, the strain to aim for, the
     *  sleep needed, or the word for a ring that has no number. */
    fun fact(r: StrapWidgets.RingData, m: More): String = when {
        !r.measured -> r.word
        this == STRAIN && m.aimLabel.isNotEmpty() -> m.aimLabel
        else -> r.sub
    }

    fun aim(r: StrapWidgets.RingData, m: More) = if (this == STRAIN && r.measured) m.aim else -1.0
}

/** The first ring that is missing and said why, as one line. */
internal fun gapLine(prefs: SharedPreferences): String? = Trio.entries.firstNotNullOfOrNull {
    val why = StrapWidgets.ring(prefs, it.key).why
    if (why.isEmpty()) null else "${it.name(prefs)} · $why"
}

// ── drawing ──────────────────────────────────────────────────────────────────

internal fun face(context: Context, layout: Int, pal: StrapWidgets.Pal): RemoteViews =
    RemoteViews(context.packageName, layout).apply {
        setInt(R.id.widget_root, "setBackgroundResource", pal.bgRes)
        setOnClickPendingIntent(R.id.widget_root, StrapWidgets.openAppIntent(context))
    }

/** [text] in [color], or nothing at all where there is none. */
internal fun RemoteViews.line(id: Int, text: String, color: Int) {
    setViewVisibility(id, if (text.isEmpty()) View.GONE else View.VISIBLE)
    setTextViewText(id, text)
    setTextColor(id, color)
}

internal fun RemoteViews.snug(context: Context, sideDp: Int, endDp: Int) {
    val d = context.resources.displayMetrics.density
    val side = (sideDp * d).toInt()
    val end = (endDp * d).toInt()
    setViewPadding(R.id.widget_root, side, end, side, end)
}

/** The phone's text size, up to the point where a fixed grid breaks. */
internal fun RemoteViews.size(context: Context, id: Int, sp: Float) {
    setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, dp(context, sp))
}

private fun dp(context: Context, sp: Float) =
    sp * context.resources.configuration.fontScale.coerceAtMost(1.15f)

/** [size], or smaller where the longest word of [text] is wider than [widthDp];
 *  with [whole], where the text is. Under 8 the text is cut instead. */
internal fun RemoteViews.fit(context: Context, id: Int, text: String, sp: Float, widthDp: Int, whole: Boolean = false) {
    val parts = if (whole) listOf(text) else text.split(' ')
    val max = dp(context, sp)
    val fits = parts.minOf { StrapWidgets.fitted(it, max, widthDp.toFloat()) }
    setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, fits.coerceIn(minOf(8f, max), max))
}

internal fun RemoteViews.trioRing(
    context: Context, prefs: SharedPreferences, k: Trio, m: More, sizeDp: Int, pal: StrapWidgets.Pal,
) {
    val r = StrapWidgets.ring(prefs, k.key)
    StrapWidgets.numberDial(context, this, StrapWidgets.NumberDial(k.dial, k.value), k.name(prefs), r,
        k.accent(prefs, pal), k.icon, sizeDp, pal, k.aim(r, m))
}

/** The battery glyph and percent, or neither. */
internal fun RemoteViews.battery(context: Context, b: Battery?, pal: StrapWidgets.Pal) {
    val show = if (b == null) View.GONE else View.VISIBLE
    setViewVisibility(R.id.batt_icon, show)
    setViewVisibility(R.id.batt_text, show)
    if (b == null) return
    val color = if (b.low) pal.bad else pal.inkMuted
    setImageViewBitmap(R.id.batt_icon, StrapWidgets.batteryBitmap(context, b, color))
    setTextViewText(R.id.batt_text, "${b.pct}%")
    setTextColor(R.id.batt_text, color)
}

/** The last sync on the left, the battery on the right. */
internal fun RemoteViews.footLine(context: Context, m: More, pal: StrapWidgets.Pal) {
    setViewVisibility(R.id.foot_row, View.VISIBLE)
    setTextViewText(R.id.synced, m.synced)
    setTextColor(R.id.synced, pal.inkMuted)
    size(context, R.id.synced, 12f)
    size(context, R.id.batt_text, 12f)
    battery(context, m.battery, pal)
}

/** Recovery, Strain and Sleep, with the word and the battery in the fourth
 *  corner. */
internal fun smallToday(context: Context, prefs: SharedPreferences, ringDp: Int): RemoteViews {
    val pal = StrapWidgets.pal(prefs)
    val m = More(prefs)
    return face(context, R.layout.widget_today_small, pal).apply {
        for (k in Trio.entries) trioRing(context, prefs, k, m, ringDp, pal)
        val word = Trio.RECOVERY.fact(StrapWidgets.ring(prefs, "recovery"), m)
        line(R.id.word, word, pal.ink)
        fit(context, R.id.word, word, if (ringDp > 50) 14f else 12f, ringDp + 4)
        battery(context, m.battery, pal)
        // "100%" beside its glyph, in half of the smallest card.
        if (ringDp < 50) size(context, R.id.batt_text, 9.5f)
    }
}

/** The large face's tiles: HRV and resting heart rate, unless the rings above
 *  already are those two, then steps and the alarm. */
internal fun RemoteViews.tiles(context: Context, prefs: SharedPreferences, m: More, vitals: Boolean, pal: StrapWidgets.Pal) {
    val w = StrapWidgets
    val none = w.word(prefs, "not_measured", "Not measured")

    class Tile(val icon: Int, val color: Int, val name: String, val value: String,
               val unit: String, val sub: String, val quiet: Boolean)

    fun reading(key: String, ring: String, icon: Int, color: Int, name: String, unit: String): Tile {
        val n = w.readInt(prefs, key, -1)
        val r = w.ring(prefs, ring)
        return if (n >= 0) Tile(icon, color, name, "$n", unit, if (r.measured) r.sub else "", false)
        else Tile(icon, color, name, none, "", "", true)
    }

    fun row(a: Tile, b: Tile) {
        val v = RemoteViews(context.packageName, R.layout.widget_tiles)
        fun put(t: Tile, icon: Int, label: Int, fig: Int, unit: Int, sub: Int) {
            v.setImageViewBitmap(icon, w.iconBitmap(context, t.icon, t.color, 13))
            v.setTextViewText(label, t.name)
            v.setTextColor(label, pal.ink2)
            v.setTextViewText(fig, t.value)
            v.setTextColor(fig, if (t.quiet) pal.ink2 else pal.ink)
            v.size(context, fig, if (t.quiet) 14f else 19f)
            for (id in listOf(label, unit, sub)) v.size(context, id, 12f)
            v.line(unit, t.unit, pal.inkMuted)
            // Kept, empty, so both tiles of a row stay one height.
            v.setTextViewText(sub, t.sub)
            v.setTextColor(sub, pal.inkMuted)
        }
        put(a, R.id.icon_a, R.id.label_a, R.id.fig_a, R.id.unit_a, R.id.sub_a)
        put(b, R.id.icon_b, R.id.label_b, R.id.fig_b, R.id.unit_b, R.id.sub_b)
        addView(R.id.tiles, v)
    }

    setViewVisibility(R.id.tiles, View.VISIBLE)
    removeAllViews(R.id.tiles)
    if (vitals) {
        row(reading("hrv", "hrv", R.drawable.ic_widget_hrv, pal.good, w.word(prefs, "hrv", "HRV"), "ms"),
            reading("rhr", "rhr", R.drawable.ic_widget_heart, pal.bad, w.word(prefs, "rhr", "Resting HR"), "bpm"))
    }
    val alarm = w.word(prefs, "alarm", "Alarm")
    row(Tile(R.drawable.ic_widget_steps, pal.warn, w.word(prefs, "steps", "Steps"),
            m.steps.ifEmpty { none }, "", m.stepsSub, m.steps.isEmpty()),
        if (!m.alarmSet) Tile(R.drawable.ic_widget_alarm, pal.sleep, alarm, w.word(prefs, "alarm_none", "Not set"), "", "", true)
        else Tile(R.drawable.ic_widget_alarm, if (m.alarmConfirmed) pal.sleep else pal.warn, alarm, m.alarmTime, "",
            if (m.alarmConfirmed) m.alarmDay else w.word(prefs, "alarm_unsure", "Not confirmed"), false))
}

/** What one ring has: one row of cells that is low, narrow or neither, or two
 *  rows. */
internal enum class Room(val oneRow: Boolean, val ringDp: Int, val textDp: Int) {
    LOW(true, 40, 52), NARROW(true, 52, 46), ROW(true, 66, 72), SHORT(false, 50, 43), SQUARE(false, 82, 60)
}

/** The faces of a widget with one ring: beside its figures in one row of cells,
 *  over them in two, on a card that stays about square. */
internal fun oneRing(context: Context, side: Float?, make: (Room) -> RemoteViews): List<Pair<SizeF, RemoteViews>> =
    listOf(SizeF(110f, 40f) to make(Room.LOW), SizeF(110f, 84f) to make(Room.NARROW),
        SizeF(160f, 84f) to make(Room.ROW),
        SizeF(110f, 130f) to make(Room.SHORT)) +
        twoRows(context, side, 130f, { make(Room.SHORT) }) { make(Room.SQUARE) }

/** The two faces two rows of cells have: [square] where the card is at least
 *  145dp, else [small]. The card is a square of [side] when that is known. */
internal fun twoRows(
    context: Context, side: Float?, widthDp: Float, small: () -> RemoteViews, square: () -> RemoteViews,
): List<Pair<SizeF, RemoteViews>> = when {
    side == null -> StrapWidgets.growing(context, widthDp, 145f, 172f, square)
    side < 145f -> listOf(SizeF(110f, side) to StrapWidgets.square(context, side, small()))
    else -> listOf(SizeF(widthDp, 145f) to square(),
        SizeF(widthDp, side) to StrapWidgets.square(context, side, square()))
}

/** The ring beside its figures, or beside [word] over [foot]. [draw] puts the
 *  ring in at the size it is given. */
internal fun oneRow(
    context: Context, prefs: SharedPreferences, room: Room, figures: List<Figure>, word: String, foot: String,
    draw: RemoteViews.(Int) -> Unit,
): RemoteViews {
    val pal = StrapWidgets.pal(prefs)
    return face(context, R.layout.widget_row, pal).apply {
        val low = room == Room.LOW
        draw(room.ringDp)
        fun put(f: Figure?, box: Int, label: Int, fig: Int, unit: Int) {
            setViewVisibility(box, if (f == null) View.GONE else View.VISIBLE)
            if (f == null) return
            line(label, f.label, pal.inkMuted)
            line(fig, f.value, pal.ink)
            line(unit, f.unit, pal.inkMuted)
            fit(context, label, f.label, 11f, room.textDp, whole = true)
            fit(context, fig, f.value, 16f, if (f.unit.isEmpty()) room.textDp else room.textDp - 24, whole = true)
            size(context, unit, if (room == Room.NARROW) 9.5f else 11f)
        }
        put(figures.getOrNull(0), R.id.figure_a, R.id.label_a, R.id.fig_a, R.id.unit_a)
        put(figures.getOrNull(1).takeIf { !low }, R.id.figure_b, R.id.label_b, R.id.fig_b, R.id.unit_b)
        line(R.id.word, if (figures.isEmpty()) word else "", pal.ink)
        line(R.id.foot, if (figures.isEmpty() && !low) foot else "", pal.inkMuted)
        fit(context, R.id.word, word, 13f, room.textDp)
        size(context, R.id.foot, if (room == Room.NARROW) 9.5f else 11f)
    }
}

/**
 * One ring over the figures behind it. A ring with no reading gives its room to
 * the reason; with no figures the name and [note] stand there.
 */
internal fun single(
    context: Context, prefs: SharedPreferences, name: String, r: StrapWidgets.RingData, accent: Int,
    iconRes: Int, figures: List<Figure>, note: String, room: Room, aim: Double = -1.0,
): RemoteViews {
    val pal = StrapWidgets.pal(prefs)
    val why = if (r.measured) "" else r.why
    if (room.oneRow) {
        return oneRow(context, prefs, room, if (r.measured) figures else emptyList(),
            if (r.measured) name else r.word.ifEmpty { name }, if (r.measured) note else why) { size ->
            // The reason needs the room more than an empty ring does.
            StrapWidgets.numberDial(context, this, StrapWidgets.NumberDial(R.id.dial_main, R.id.val_main), name, r,
                accent, iconRes, if (why.isEmpty()) size else 40, pal, aim)
        }
    }
    val tall = room == Room.SQUARE
    val ringDp = if (why.isEmpty()) (if (tall) 82 else 50) else (if (tall) 52 else 30)
    return face(context, R.layout.widget_single, pal).apply {
        StrapWidgets.numberDial(context, this, StrapWidgets.NumberDial(R.id.dial_main, R.id.val_main), name, r,
            accent, iconRes, ringDp, pal, aim)
        val show = r.measured && figures.isNotEmpty()
        setViewVisibility(R.id.figures, if (show) View.VISIBLE else View.GONE)
        fun put(f: Figure?, box: Int, label: Int, fig: Int, unit: Int) {
            setViewVisibility(box, if (f == null) View.GONE else View.VISIBLE)
            if (f == null) return
            line(label, f.label, pal.inkMuted)
            line(fig, f.value, pal.ink)
            // Two columns of half the card each; the short face has no room
            // for a unit.
            line(unit, if (tall) f.unit else "", pal.inkMuted)
            val room = if (tall) 60 else 43
            fit(context, label, f.label, if (tall) 11f else 10f, room, whole = true)
            fit(context, fig, f.value, if (tall) 15f else 13f, if (f.unit.isEmpty() || !tall) room else 34, whole = true)
        }
        put(figures.getOrNull(0), R.id.figure_a, R.id.label_a, R.id.fig_a, R.id.unit_a)
        put(figures.getOrNull(1), R.id.figure_b, R.id.label_b, R.id.fig_b, R.id.unit_b)
        line(R.id.word, if (show) "" else if (r.measured) name else r.word.ifEmpty { name }, pal.ink)
        // A score still settling already has its word above.
        line(R.id.foot, if (show) "" else if (r.measured) note else why, pal.inkMuted)
        size(context, R.id.word, 13f)
        size(context, R.id.foot, 11f)
    }
}

/**
 * The two things the band measured while you slept, drawn as the other rings
 * are. HRV is read against your own baseline and nothing else: a full ring at or
 * above it, no arc without one, and no colour judgement.
 */
internal fun overnight(context: Context, prefs: SharedPreferences, room: Room): RemoteViews {
    val w = StrapWidgets
    val pal = w.pal(prefs)
    val hrv = w.readInt(prefs, "hrv", -1)
    val base = w.readInt(prefs, "hrv_baseline", -1)
    val rhr = w.readInt(prefs, "rhr", -1)
    // The absence is a WORD. Never a dash, and never a zero: a zero RMSSD is a
    // claim about a heart.
    val none = w.word(prefs, "not_measured", "Not measured")
    val hrvName = w.word(prefs, "hrv", "HRV")
    val figures = if (hrv < 0 && rhr < 0) emptyList() else listOf(
        Figure(hrvName, if (hrv >= 0) "$hrv" else none, if (hrv >= 0) "ms" else ""),
        Figure(w.word(prefs, "rhr", "Resting HR"), if (rhr >= 0) "$rhr" else none, if (rhr >= 0) "bpm" else ""),
    )
    // Why, when there is a why: the held-over night's reason first, then the
    // night's own. A reason is never written here.
    val why = if (figures.isNotEmpty()) "" else
        (prefs.getString("overnight_why", "") ?: "").ifEmpty { w.ring(prefs, "sleep").why }
    val frac = if (hrv >= 0 && base > 0) (hrv.toDouble() / base).coerceAtMost(1.0) else -1.0
    fun RemoteViews.dial(size: Int) {
        setImageViewBitmap(R.id.dial_main, w.dialBitmap(context, size, size * 0.09f, pal.track,
            if (hrv >= 0) pal.good else pal.inkMuted, frac, R.drawable.ic_widget_hrv))
        setContentDescription(R.id.dial_main, if (base > 0) "$hrvName, base $base ms" else hrvName)
        setViewVisibility(R.id.val_main, View.GONE)
    }
    if (room.oneRow) {
        return oneRow(context, prefs, room, figures, none, why) { dial(if (why.isEmpty()) it else 40) }
    }
    val reading = StrapWidgets.RingData(if (figures.isEmpty()) 2 else 0, if (figures.isEmpty()) none else " ", "", why, frac)
    return single(context, prefs, hrvName, reading, pal.good, R.drawable.ic_widget_hrv, figures, "", room).apply {
        val tall = room == Room.SQUARE
        dial(if (why.isEmpty()) (if (tall) 76 else 50) else (if (tall) 52 else 30))
    }
}

/** A widget that redraws whole on every update and every resize. */
abstract class FaceWidgetProvider : HomeWidgetProvider() {
    /** False for the battery, which has its own age and its own words for it. */
    internal open val needsNight = true

    /** The faces, smallest first, with the side of a square card where there is
     *  one (StrapWidgets.side); only asked for while the snapshot is fresh. */
    internal abstract fun faces(context: Context, prefs: SharedPreferences, side: Float?): List<Pair<SizeF, RemoteViews>>

    override fun onUpdate(
        context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) render(context, appWidgetManager, id, widgetData)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle,
    ) = render(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))

    private fun render(context: Context, manager: AppWidgetManager, id: Int, data: SharedPreferences) {
        val w = StrapWidgets
        val prefs = w.today(data)
        val side = w.side(manager, id)
        fun draw(dark: Boolean) = StrapWidgets.Themed(prefs, dark).let {
            if (!needsNight || w.fresh(it)) faces(context, it, side) else w.noData(context, w.pal(it), side)
        }
        if (!w.followsPhone(prefs)) return manager.updateAppWidget(id, w.bySize(manager, id, draw(w.fixedDark(prefs))))
        val day = draw(false)
        val night = draw(true)
        try {
            manager.updateAppWidget(id, w.bySize(manager, id,
                day.zip(night) { d, n -> d.first to w.dayNight(context, d.second, n.second) }))
        } catch (_: IllegalArgumentException) {
            // Android limits a widget's pictures by the screen's size, and both
            // themes can pass it on a very small one. Show the phone's theme of now.
            manager.updateAppWidget(id, w.bySize(manager, id, if (w.phoneDark(context)) night else day))
        }
    }

    /** Settings › Vitals only: no face may show a score. */
    protected fun vitalsOnly(prefs: SharedPreferences) = prefs.getBoolean("vitals_only", false)

    internal fun vitalsFaces(context: Context, prefs: SharedPreferences, side: Float?) = VitalsWidgetProvider().let {
        oneRing(context, side) { room -> overnight(context, prefs, room) } +
            (SizeF(250f, 96f) to it.build(context, prefs, OpenStrapWidgetProvider.Face.WIDE)) +
            StrapWidgets.growing(context, 320f, 145f, 172f) { it.build(context, prefs, OpenStrapWidgetProvider.Face.TALL) }
    }
}

/** The rings with HRV, resting heart rate, steps and the band's battery. */
class DetailWidgetProvider : FaceWidgetProvider() {
    override fun faces(context: Context, prefs: SharedPreferences, side: Float?) =
        if (vitalsOnly(prefs)) vitalsFaces(context, prefs, side)
        // With no number to put beside them, the rings have the card.
        else if (bare(prefs)) OpenStrapWidgetProvider().let {
            listOf(SizeF(250f, 40f) to it.build(context, prefs, OpenStrapWidgetProvider.Face.STRIP),
                SizeF(250f, 96f) to it.build(context, prefs, OpenStrapWidgetProvider.Face.WIDE)) +
                StrapWidgets.growing(context, 320f, 145f, 172f) { it.build(context, prefs, OpenStrapWidgetProvider.Face.TALL) }
        }
        // Too low for two lines under the rings, it is the rings.
        else listOf(SizeF(250f, 40f) to OpenStrapWidgetProvider().build(context, prefs, OpenStrapWidgetProvider.Face.STRIP),
            SizeF(250f, 96f) to build(context, prefs, 42),
            SizeF(320f, 96f) to build(context, prefs, 48, row = true)) +
            StrapWidgets.growing(context, 320f, 145f, 172f) { build(context, prefs, 60) }

    private fun bare(prefs: SharedPreferences) = More(prefs).steps.isEmpty() &&
        StrapWidgets.readInt(prefs, "hrv", -1) < 0 && StrapWidgets.readInt(prefs, "rhr", -1) < 0

    private fun build(context: Context, prefs: SharedPreferences, ringDp: Int, row: Boolean = false): RemoteViews {
        val w = StrapWidgets
        val pal = w.pal(prefs)
        val m = More(prefs)
        val gap = gapLine(prefs)
        return face(context, if (row) R.layout.widget_detail_row else R.layout.widget_detail, pal).apply {
            if (!row && ringDp < 50) snug(context, 14, 6)
            for (k in Trio.entries) trioRing(context, prefs, k, m, ringDp, pal)
            // The word and the last sync keep their lines, or give both to the
            // reason a ring is empty.
            setViewVisibility(R.id.word, if (gap == null) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.sync_row, if (gap == null) View.VISIBLE else View.GONE)
            setTextViewText(R.id.word, Trio.RECOVERY.fact(w.ring(prefs, "recovery"), m))
            setTextColor(R.id.word, pal.ink)
            setTextViewText(R.id.synced, m.synced)
            setTextColor(R.id.synced, pal.inkMuted)
            line(R.id.gap_row, gap ?: "", pal.inkMuted)
            // The left side is as wide as its rings, whatever stands under them.
            val wide = ((3 * ringDp + 14) * context.resources.displayMetrics.density).toInt()
            for (id in listOf(R.id.word, R.id.synced, R.id.gap_row)) setInt(id, "setMaxWidth", wide)
            fit(context, R.id.word, Trio.RECOVERY.fact(w.ring(prefs, "recovery"), m),
                if (ringDp > 50) 16f else 14f, 3 * ringDp + 14, whole = true)
            val short = ringDp < 50
            size(context, R.id.synced, 12f)
            size(context, R.id.sync_line, 15f)
            size(context, R.id.gap_row, 11f)

            class Fig(val icon: Bitmap, val name: String, val value: String, val unit: String = "")

            fun fig(res: Int, color: Int, name: String, value: String, unit: String = "") =
                Fig(w.iconBitmap(context, res, color, 15), name, value, unit)

            fun n(key: String) = w.readInt(prefs, key, -1).let { if (it >= 0) "$it" else "" }
            // Two by two there is no room to say that one is missing: the next
            // one takes its place.
            val figs = listOf(
                fig(R.drawable.ic_widget_hrv, pal.good, w.word(prefs, "hrv", "HRV"), n("hrv"), "ms"),
                fig(R.drawable.ic_widget_heart, pal.bad, w.word(prefs, "rhr", "Resting HR"), n("rhr"), "bpm"),
                fig(R.drawable.ic_widget_steps, pal.warn, w.word(prefs, "steps", "Steps"), m.steps),
                // A level that is unknown or too old leaves its line empty.
                m.battery?.let {
                    Fig(w.batteryBitmap(context, it, if (it.low) pal.bad else pal.inkMuted), "", "${it.pct}%")
                },
            ).filter { !row || it != null && it.value.isNotEmpty() }

            fun put(f: Fig?, icon: Int, fig: Int, unit: Int) {
                val show = if (f == null) View.INVISIBLE else View.VISIBLE
                setViewVisibility(icon, show)
                setViewVisibility(fig, show)
                line(unit, if (f == null || f.value.isEmpty()) "" else f.unit, pal.inkMuted)
                size(context, unit, 11f)
                if (f == null) return
                val none = f.value.isEmpty()
                val said = f.value.ifEmpty { w.word(prefs, "not_measured", "Not measured") }
                setImageViewBitmap(icon, f.icon)
                setContentDescription(icon, f.name)
                setTextViewText(fig, said)
                setTextColor(fig, if (none) pal.inkMuted else pal.ink)
                fit(context, fig, said, if (none) 11f else 15f, when {
                    !row && !short -> 72
                    f.unit.isEmpty() || none -> if (row) 56 else 52
                    else -> if (row) 30 else 28
                }, whole = true)
            }
            put(figs.getOrNull(0), R.id.icon_hrv, R.id.fig_hrv, R.id.unit_hrv)
            put(figs.getOrNull(1), R.id.icon_rhr, R.id.fig_rhr, R.id.unit_rhr)
            put(figs.getOrNull(2), R.id.icon_steps, R.id.fig_steps, R.id.unit_steps)
            put(figs.getOrNull(3), R.id.icon_batt, R.id.fig_batt, R.id.unit_batt)
        }
    }
}

/** Recovery with strain and sleep as bars; at 2x2, one ring and two figures. */
class RecoveryWidgetProvider : FaceWidgetProvider() {
    override fun faces(context: Context, prefs: SharedPreferences, side: Float?): List<Pair<SizeF, RemoteViews>> {
        if (vitalsOnly(prefs)) return vitalsFaces(context, prefs, side)
        return oneRing(context, side) { small(context, prefs, it) } +
            (SizeF(250f, 96f) to lead(context, prefs, 62, 130)) +
            StrapWidgets.growing(context, 320f, 145f, 172f) { lead(context, prefs, 98, 190) }
    }

    private fun small(context: Context, prefs: SharedPreferences, room: Room): RemoteViews {
        val w = StrapWidgets
        val r = w.ring(prefs, "recovery")
        fun n(key: String) = w.readInt(prefs, key, -1)
        return single(context, prefs, Trio.RECOVERY.name(prefs), r, Trio.RECOVERY.accent(prefs, w.pal(prefs)),
            Trio.RECOVERY.icon, listOfNotNull(
                Figure(w.word(prefs, "hrv", "HRV"), "${n("hrv")}", "ms").takeIf { n("hrv") >= 0 },
                Figure(w.word(prefs, "rhr", "Resting HR"), "${n("rhr")}", "bpm").takeIf { n("rhr") >= 0 },
            ), r.sub, room)
    }

    private fun lead(context: Context, prefs: SharedPreferences, ringDp: Int, barDp: Int): RemoteViews {
        val w = StrapWidgets
        val pal = w.pal(prefs)
        val m = More(prefs)
        val tall = ringDp > 80
        val why = Trio.entries.map { w.ring(prefs, it.key).why }.firstOrNull { it.isNotEmpty() } ?: ""
        return face(context, R.layout.widget_lead, pal).apply {
            val word = Trio.RECOVERY.fact(w.ring(prefs, "recovery"), m)
            // The ring gives way to a word that needs two lines.
            trioRing(context, prefs, Trio.RECOVERY, m, if (tall && word.length > 13) 88 else ringDp, pal)
            line(R.id.word, word, pal.ink)
            setInt(R.id.word, "setMaxWidth", ((ringDp + 10) * context.resources.displayMetrics.density).toInt())
            fit(context, R.id.word, word, if (tall) 14f else 12f, ringDp + 8, whole = !tall)
            setInt(R.id.word, "setMaxLines", if (tall) 2 else 1)
            if (!tall) snug(context, 14, 6)
            else setViewPadding(R.id.second_bar, 0, (8 * context.resources.displayMetrics.density).toInt(), 0, 0)
            fun bar(k: Trio, name: Int, num: Int, fact: Int, bar: Int) {
                val r = w.ring(prefs, k.key)
                val label = k.name(prefs)
                val said = if (r.numeral) r.value else ""
                // The name and the number come first: a fact that would push
                // them out is left to the app.
                val more = k.fact(r, m).takeIf { (label + said + it).length <= if (tall) 24 else 21 } ?: ""
                line(name, label, pal.ink2)
                line(num, said, if (r.measured) pal.ink else pal.inkMuted)
                line(fact, more, pal.inkMuted)
                size(context, name, if (tall) 13f else 12f)
                size(context, num, if (tall) 16f else 14f)
                size(context, fact, if (tall) 12f else 11f)
                setImageViewBitmap(bar, w.barBitmap(context, barDp, r, k.accent(prefs, pal), k.aim(r, m), pal))
            }
            bar(Trio.STRAIN, R.id.name_strain, R.id.num_strain, R.id.fact_strain, R.id.bar_strain)
            bar(Trio.SLEEP, R.id.name_sleep, R.id.num_sleep, R.id.fact_sleep, R.id.bar_sleep)
            if (why.isEmpty()) footLine(context, m, pal) else setViewVisibility(R.id.foot_row, View.GONE)
            line(R.id.gap_row, why, pal.inkMuted)
            setInt(R.id.gap_row, "setMaxLines", if (tall) 2 else 1)
            size(context, R.id.gap_row, 11f)
        }
    }
}

/** Strain against the day's target. In Vitals only it is the steps. */
class StrainWidgetProvider : FaceWidgetProvider() {
    override fun faces(context: Context, prefs: SharedPreferences, side: Float?) =
        oneRing(context, side) { build(context, prefs, it) }

    private fun build(context: Context, prefs: SharedPreferences, room: Room): RemoteViews {
        val w = StrapWidgets
        val pal = w.pal(prefs)
        val m = More(prefs)
        val steps = w.word(prefs, "steps", "Steps")
        if (vitalsOnly(prefs)) {
            val has = m.steps.isNotEmpty()
            return single(context, prefs, steps, StrapWidgets.RingData(if (has) 0 else 2,
                m.steps.ifEmpty { w.word(prefs, "not_measured", "Not measured") }, m.stepsSub, "", m.stepsFrac),
                pal.warn, R.drawable.ic_widget_steps, emptyList(), m.stepsSub, room)
        }
        val r = w.ring(prefs, "strain")
        return single(context, prefs, Trio.STRAIN.name(prefs), r, pal.move, Trio.STRAIN.icon, listOfNotNull(
            Figure(w.word(prefs, "target", "Target"), m.aimValue).takeIf { m.aimValue.isNotEmpty() },
            Figure(steps, m.steps).takeIf { m.steps.isNotEmpty() },
        ), r.sub, room, Trio.STRAIN.aim(r, m))
    }
}

/**
 * Last night, on its own: how long, against the sleep needed, and how much of
 * it was sleep. Vitals only says "94% of 7h 45m avg" as one line, never a need.
 */
class SleepWidgetProvider : FaceWidgetProvider() {
    override fun faces(context: Context, prefs: SharedPreferences, side: Float?) =
        oneRing(context, side) { build(context, prefs, it) }

    private fun build(context: Context, prefs: SharedPreferences, room: Room): RemoteViews {
        val w = StrapWidgets
        val r = w.ring(prefs, "sleep")
        val need = prefs.getString("sleep_need_text", "") ?: ""
        val eff = w.readInt(prefs, "sleep_efficiency", -1)
        val both = !vitalsOnly(prefs) && need.isNotEmpty() && eff >= 0
        return single(context, prefs, Trio.SLEEP.name(prefs), r, w.pal(prefs).sleep, Trio.SLEEP.icon,
            if (both) listOf(Figure(w.word(prefs, "need", "Need"), need),
                Figure(w.word(prefs, "efficiency", "Efficiency"), "$eff%"))
            else emptyList(), r.sub, room)
    }
}
