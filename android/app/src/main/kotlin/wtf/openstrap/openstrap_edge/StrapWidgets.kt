package wtf.openstrap.openstrap_edge

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.SweepGradient
import android.graphics.Typeface
import android.os.Build
import android.util.SizeF
import android.text.format.DateUtils
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat

/**
 * Shared bits for the home-screen widgets — the palette, readers for the
 * home_widget snapshot, the freshness rule, and the dial renderer. The Kotlin
 * half of ios/OpenStrapWidget/StrapWidgetKit.swift, so the two platforms read
 * as the same product.
 *
 * WHAT THIS SIDE DECIDES: layout, and nothing else. Whether a ring is a
 * reading, calibration progress or an absence — and what any of them SAY —
 * arrives already resolved from `WidgetService.push`, which mirrors `RingTrio`
 * on Home. The rule used to live in Dart AND Swift AND here, and the three
 * copies disagreed about the same day.
 *
 * Dials are pre-rendered as bitmaps because RemoteViews cannot draw arcs.
 */
internal object StrapWidgets {

    // ── lib/ui2/theme.dart (mirrors SW.Pal in StrapWidgetKit.swift) ────────
    // A widget is a card, so surfaces are `P.card` over a `P.track` ring track,
    // `P.ink` numerals and `P.ink3` captions.
    class Pal(
        val bgRes: Int,
        val ink: Int,
        val ink2: Int,
        val inkMuted: Int,
        val track: Int,
        val good: Int,
        val warn: Int,
        val bad: Int,
        val sleep: Int,
        val move: Int,
        /** The card itself (widget_bg_*): the gauge dot's centre and halo. */
        val card: Int,
    )

    // Accents are `P.mark(accent)`: the dark theme's `P.on(accent)` in both
    // themes, for arcs and dials only. Numbers are set in ink. Recomputing these
    // means running P.on's binary search, not eyeballing a hex.
    private val LIGHT = Pal(
        R.drawable.widget_bg_paper,
        0xFF0F172A.toInt(), 0xFF475569.toInt(), 0xFF627188.toInt(), 0xFFE2E8F0.toInt(),
        0xFF22C55E.toInt(), 0xFFF87E28.toInt(), 0xFFF07374.toInt(),
        0xFF689EF7.toInt(), 0xFFA988F7.toInt(),
        0xFFFFFFFF.toInt(),
    )
    private val DARK = Pal(
        R.drawable.widget_bg_char,
        0xFFF1F5F9.toInt(), 0xFF94A3B8.toInt(), 0xFF7F8DA0.toInt(), 0xFF232D3B.toInt(),
        0xFF22C55E.toInt(), 0xFFF87E28.toInt(), 0xFFF07374.toInt(),
        0xFF689EF7.toInt(), 0xFFA988F7.toInt(),
        0xFF151C26.toInt(),
    )

    // Raw pigment — `C` in lib/ui2/theme.dart. Arcs and fills only.
    const val GREEN = 0xFF22C55E.toInt()
    const val ORANGE = 0xFFF97316.toInt()
    const val RED = 0xFFEF4444.toInt()
    const val BLUE = 0xFF3B82F6.toInt()      // sleep

    /**
     * How old the snapshot may be before the widget stops presenting it as
     * today's answer. `has_data` is a bool frozen when Dart pushed it, so on a
     * phone that stops syncing it stays true forever and a week-old readiness
     * sits on the home screen looking like this morning's; the age of
     * `updated_at` is what actually answers the question, and RemoteViews are
     * rebuilt on every broadcast so this is genuinely a render-time check.
     *
     * 26 h = one whole missed wake cycle plus grace. The numbers themselves end
     * at local midnight ([today]). Same value and reasoning as
     * `kStaleAfter` in ios/OpenStrapWidget/OpenStrapWidget.swift.
     */
    private const val STALE_AFTER_SEC = 26L * 3600

    /** The three home rings, in Home's order. */
    val RING_KEYS = listOf("recovery", "strain", "sleep")

    /** Is the published snapshot still today's answer? */
    fun fresh(prefs: SharedPreferences): Boolean {
        if (!prefs.getBoolean("has_data", false)) return false
        // A snapshot written by an app version older than the rings has every
        // ring value empty, which draws circles with nothing in them. It heals
        // on the first push (the app publishes on every foreground); until then
        // the no-data state is the honest picture.
        if (RING_KEYS.all { prefs.getString("ring_${it}_value", "").isNullOrEmpty() }) return false
        val at = readLong(prefs, "updated_at", 0)
        // An unknown timestamp is not a claim of staleness (matching
        // WidgetService.isStale); a snapshot never pushed has has_data false.
        if (at <= 0L) return true
        return System.currentTimeMillis() / 1000 - at < STALE_AFTER_SEC
    }

    /**
     * Readiness tier -> its accent, for the arc. The THRESHOLDS are
     * not here: Dart publishes `readiness_tier` (see `readinessBand` in
     * lib/ui2/screens/home_screen.dart) so the phone, the widget, the watch and
     * Siri cannot disagree about what a score of 65 means. Never re-derive a
     * band from the raw number.
     */
    fun tierColor(tier: Int, pal: Pal): Int = when (tier) {
        3, 2 -> pal.good
        1 -> pal.warn
        0 -> pal.bad
        else -> pal.inkMuted
    }

    /** The widgets' own choice in the app's settings is to follow the phone. An
     *  app that has not written one yet left its own mode in `theme_dark`. */
    fun followsPhone(prefs: SharedPreferences) = prefs.getString("theme_widgets", "") == "system"

    /** [prefs] with the widgets' theme in place of the app's. */
    class Themed(private val base: SharedPreferences, private val dark: Boolean) : SharedPreferences by base {
        override fun getBoolean(key: String?, defValue: Boolean) =
            if (key == "theme_dark") dark else base.getBoolean(key, defValue)
    }

    /**
     * The snapshot as today sees it. Past local midnight its night, its strain
     * and its advice are yesterday's, so each ring says what the app says before
     * a new night has arrived (`next_*`, WidgetService.push). One written by an
     * app too old to publish those words has no ring left, and reads as no data.
     */
    fun today(prefs: SharedPreferences): SharedPreferences {
        val at = readLong(prefs, "updated_at", 0)
        return if (at <= 0L || DateUtils.isToday(at * 1000)) prefs else NextDay(prefs)
    }

    private class NextDay(private val base: SharedPreferences) : SharedPreferences by base {
        private val said = buildMap<String, Any> {
            val why = base.getString("next_why", "") ?: ""
            for (key in listOf("recovery", "strain", "sleep", "rhr", "hrv")) {
                val value = base.getString(if (key == "rhr" || key == "hrv") "word_not_measured" else "next_$key", "") ?: ""
                put("ring_${key}_state", 2)
                put("ring_${key}_value", value)
                put("ring_${key}_sub", "")
                // A ring that Vitals only hides stays without a word.
                put("ring_${key}_why", if (key == "strain" || value.isEmpty()) "" else why)
                put("ring_${key}_frac", -1f)
            }
            for (key in listOf("ring_rhr_gauge", "ring_hrv_gauge", "ring_rhr_dashes", "ring_hrv_dashes",
                "ring_sleep_tile_dashes")) put(key, 0)
            for (key in listOf("hrv", "hrv_baseline", "rhr", "sleep_efficiency", "readiness_tier")) put(key, -1)
            for (key in listOf("ring_sleep_stages", "ring_sleep_arcs", "ring_sleep_tile_sub")) put(key, "")
            put("overnight_why", why)
        }

        override fun getAll(): MutableMap<String, *> = (base.all + said).toMutableMap()

        override fun getString(key: String?, defValue: String?): String? =
            said[key] as? String ?: base.getString(key, defValue)
    }

    /** Whether the widgets are dark where they do not follow the phone. */
    fun fixedDark(prefs: SharedPreferences) = when (prefs.getString("theme_widgets", "")) {
        "light" -> false
        "dark" -> true
        else -> prefs.getBoolean("theme_dark", false)
    }

    fun phoneDark(context: Context) = context.resources.configuration.uiMode and
        Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    /** [day] on a light phone and [night] on a dark one. */
    fun dayNight(context: Context, day: RemoteViews, night: RemoteViews) =
        RemoteViews(context.packageName, R.layout.widget_system).apply {
            removeAllViews(R.id.day_box)
            addView(R.id.day_box, day)
            removeAllViews(R.id.night_box)
            addView(R.id.night_box, night)
        }

    /// Through [Themed], so this is the widgets' theme and not the app's.
    fun pal(prefs: SharedPreferences): Pal =
        if (prefs.getBoolean("theme_dark", false)) DARK else LIGHT

    // ── home_widget snapshot readers ─────────────────────────────────────────
    // home_widget's Android store isn't type-stable across Dart types: Dart ints
    // arrive as Int, but Dart doubles are stored as RAW LONG BITS
    // (putLong(doubleToRawLongBits)) — see HomeWidgetPlugin.saveWidgetData. Read
    // through `all[key]` and coerce, so a type drift never crashes a widget.

    fun readInt(prefs: SharedPreferences, key: String, def: Int): Int =
        when (val v = prefs.all[key]) {
            is Int -> v
            is Long -> v.toInt()
            is Float -> v.toInt()
            else -> def
        }

    /** Epoch seconds. Read as Long: coerced through Int these overflow negative
     *  in 2038, and a negative timestamp reads as infinitely stale. */
    fun readLong(prefs: SharedPreferences, key: String, def: Long): Long =
        when (val v = prefs.all[key]) {
            is Long -> v
            is Int -> v.toLong()
            is Float -> v.toLong()
            else -> def
        }

    fun readDouble(prefs: SharedPreferences, key: String, def: Double): Double =
        when (val v = prefs.all[key]) {
            is Long -> Double.fromBits(v) // Dart double → raw bits (see above)
            is Float -> v.toDouble()
            is Int -> v.toDouble()
            else -> def
        }

    // ── the resolved rings ───────────────────────────────────────────────────
    /** One home ring exactly as Dart published it. */
    class RingData(
        /** 0 measured · 1 calibrating · 2 absent. */
        val state: Int,
        /** The number, or the absence IN WORDS — never a dash. */
        val value: String,
        /** What it is out of, the readiness band, or the nights banked. */
        val sub: String,
        /** The pipeline's own reason. Absent rings only. */
        val why: String,
        /** What to sweep, 0..1 — negative when there is nothing honest to sweep. */
        val frac: Double,
        /** The sweep split by sleep stage. Empty: one colour. */
        val arcs: List<StageArc> = emptyList(),
    ) {
        val measured: Boolean get() = state == 0

        /** A score still settling is a number too, drawn grey over its word. */
        val numeral: Boolean get() = value.firstOrNull()?.isDigit() == true

        /** What stands under the name of a ring that is not a reading. */
        val word: String get() = when {
            measured -> ""
            state == 1 && sub.isNotEmpty() -> sub
            else -> value
        }

        /** Arc and numeral share one colour, and the colour IS the signal that
         *  this is not a reading. */
        fun color(accent: Int, pal: Pal): Int = if (measured) accent else pal.inkMuted
    }

    fun ring(prefs: SharedPreferences, key: String): RingData = RingData(
        readInt(prefs, "ring_${key}_state", 2),
        prefs.getString("ring_${key}_value", "") ?: "",
        prefs.getString("ring_${key}_sub", "") ?: "",
        prefs.getString("ring_${key}_why", "") ?: "",
        readDouble(prefs, "ring_${key}_frac", -1.0),
        stageArcs(prefs, "ring_${key}_stages"),
    )

    /** A name in the app's language (`word_*`), or [fallback] until the app has
     *  published one. */
    fun word(prefs: SharedPreferences, key: String, fallback: String): String =
        (prefs.getString("word_$key", "") ?: "").ifEmpty { fallback }

    /** Shown instead of a face whose snapshot is missing or too old. */
    fun noData(context: Context, pal: Pal, side: Float?): List<Pair<SizeF, RemoteViews>> =
        (growing(context, 110f, 40f, 172f) { noDataCard(context, pal) } +
            listOfNotNull(side?.let { SizeF(110f, it) to square(context, it, noDataCard(context, pal)) }))

    private fun noDataCard(context: Context, pal: Pal): RemoteViews =
        RemoteViews(context.packageName, R.layout.widget_openstrap_nodata).apply {
            setInt(R.id.widget_root, "setBackgroundResource", pal.bgRes)
            setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
            setTextColor(R.id.nodata_title, pal.ink)
            setTextColor(R.id.nodata_body, pal.inkMuted)
        }

    // ── ring renderer ────────────────────────────────────────────────────────
    /** The hue a run starts at, in degrees: `_startHue` in ring_bar.dart. */
    private fun startHue(h: Float): Float = when {
        h < 12 || h >= 330 -> (h + 345) % 360
        h < 70 -> h + 14
        h < 160 -> maxOf(70f, h - 70)
        h < 190 -> h - 28
        h < 245 -> h - 18
        else -> h + 24
    }

    /** `ringShade` (lib/ui2/ring_bar.dart): [color] at [x] of the way along
     *  an arc. It starts at a neighbouring hue and ends deeper; with [run]
     *  false only the shade moves. */
    private fun ringShade(color: Int, x: Float, depth: Float, run: Boolean): Int {
        val to = x.coerceIn(0f, 1f)
        val at = (if (to < .6f) to / .6f - 1 else (to - .6f) / .4f) * depth
        val hsv = FloatArray(3)
        Color.colorToHSV(color, hsv)
        val (h, s, v) = hsv
        if (at > 0) {
            hsv[1] = (s * (1 + .25f * at)).coerceAtMost(1f)
            hsv[2] = v * (1 - .16f * at)
            return Color.HSVToColor(Color.alpha(color), hsv)
        }
        val turn = run && s >= .35f
        val start = if (turn) {
            Color.HSVToColor(floatArrayOf(startHue(h), maxOf(.45f, s * .8f), v + (1 - v) * .7f))
        } else Color.WHITE
        val part = if (turn) -at else -.25f * at
        fun mix(a: Int, b: Int) = Math.round(a + (b - a) * part)
        return Color.argb(Color.alpha(color), mix(Color.red(color), Color.red(start)),
            mix(Color.green(color), Color.green(start)), mix(Color.blue(color), Color.blue(start)))
    }

    /** A round-ended arc whose colour runs by [ringShade] along it. The ends
     *  are discs of their own, so a full ring shows where it stops. */
    private fun shadedArc(canvas: Canvas, rect: RectF, stroke: Float, start: Float,
                          sweep: Float, color: Int, depth: Float,
                          run: Boolean, startCap: Boolean = true) {
        val pen = Paint(Paint.ANTI_ALIAS_FLAG)
        val r = rect.width() / 2
        fun end(x: Float) {
            val a = Math.toRadians((start + sweep * x).toDouble())
            pen.shader = null
            pen.style = Paint.Style.FILL
            pen.color = ringShade(color, x, depth, run)
            canvas.drawCircle(rect.centerX() + (kotlin.math.cos(a) * r).toFloat(),
                rect.centerY() + (kotlin.math.sin(a) * r).toFloat(), stroke / 2, pen)
        }
        // False where another arc's end lies over this one's start.
        if (startCap) end(0f)
        pen.shader = SweepGradient(rect.centerX(), rect.centerY(),
            IntArray(9) { ringShade(color, it / 8f, depth, run) },
            FloatArray(9) { sweep / 360 * it / 8 }).apply {
            setLocalMatrix(Matrix().apply { setRotate(start, rect.centerX(), rect.centerY()) })
        }
        pen.style = Paint.Style.STROKE
        pen.strokeWidth = stroke
        val band = Paint(pen)
        canvas.drawArc(rect, start, sweep, false, band)
        end(1f)
        // The band again over the inner half of the end, which would show as a
        // dot. Never the first half: a full ring's end lies over its start.
        val last = sweep.coerceAtMost(180f)
        canvas.drawArc(rect, start + sweep - last, last, false, band)
    }

    /** Track circle + progress arc from 12 o'clock, round caps — the iOS Ring. */
    fun ringBitmap(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        trackColor: Int,
        color: Int,
        t: Double,
    ): Bitmap {
        val density = context.resources.displayMetrics.density
        val px = (sizeDp * density).toInt().coerceAtLeast(1)
        val stroke = strokeDp * density
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        val inset = stroke / 2f
        val rect = RectF(inset, inset, px - inset, px - inset)
        paint.color = trackColor
        canvas.drawArc(rect, 0f, 360f, false, paint)
        val frac = t.coerceIn(0.0, 1.0).toFloat()
        if (frac > 0) {
            shadedArc(canvas, rect, stroke, -90f, 360 * frac, color,
                (frac / .2f).coerceAtMost(1f), run = true)
        }
        return bmp
    }

    /**
     * One RemoteViews per size a face is drawn at, smallest first. Android 12+
     * lets the launcher pick by live size; below that the widget's own size
     * picks the largest that fits.
     */
    fun bySize(
        manager: AppWidgetManager,
        id: Int,
        faces: List<Pair<SizeF, RemoteViews>>,
    ): RemoteViews {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return RemoteViews(faces.toMap())
        val o = manager.getAppWidgetOptions(id)
        val w = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val h = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        return (faces.lastOrNull { it.first.width <= w && it.first.height <= h } ?: faces.first()).second
    }

    /**
     * [view] on a card at most [heightDp] tall. A cell is about twice as tall as
     * it is wide on most phones, so a face that fills two rows is mostly empty.
     * Before Android 12 the height cannot be set, and the card fills its cells.
     */
    fun capped(context: Context, heightDp: Float, view: RemoteViews): RemoteViews {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return view
        return RemoteViews(context.packageName, R.layout.widget_frame).apply {
            removeAllViews(R.id.card_box)
            addView(R.id.card_box, view)
            setViewLayoutHeight(R.id.card_box, heightDp, TypedValue.COMPLEX_UNIT_DIP)
        }
    }

    /** [view] on a card [side] wide and tall, in the middle of its cells. */
    fun square(context: Context, side: Float, view: RemoteViews): RemoteViews =
        capped(context, side, view).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                setViewLayoutWidth(R.id.card_box, side, TypedValue.COMPLEX_UNIT_DIP)
        }

    /**
     * The side of the square that fits a widget two cells wide with the phone
     * upright, as an iPhone's small widget is. Cells differ by launcher, so it
     * is read from the widget. Null when it is wider or lower than that, or the
     * launcher has not said.
     */
    fun side(manager: AppWidgetManager, id: Int): Float? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        @Suppress("DEPRECATION") // the typed getter needs Android 13
        val upright = manager.getAppWidgetOptions(id)
            .getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
            ?.maxByOrNull { it.height } ?: return null
        return minOf(upright.width, upright.height).takeIf { it >= 130f && upright.width <= 220f }
    }

    /** One face from [widthDp] by [fromDp] up, on a card that stops growing at
     *  [toDp]. [make] draws it once for each. */
    fun growing(
        context: Context, widthDp: Float, fromDp: Float, toDp: Float, make: () -> RemoteViews,
    ): List<Pair<SizeF, RemoteViews>> = listOf(
        SizeF(widthDp, fromDp) to make(),
        SizeF(widthDp, toDp) to capped(context, toDp, make()),
    )

    /** The views of one ring with its number inside. */
    class NumberDial(val dial: Int, val value: Int, val cap: Int = 0, val word: Int = 0)

    /**
     * One ring as Today draws it: the number inside, its name under it. With no
     * number the ring holds its icon, and the word for it goes under the name.
     * The number's size follows the ring, not the phone's text size, so
     * "10h 45m" never runs over the arc.
     */
    fun numberDial(
        context: Context,
        views: RemoteViews,
        at: NumberDial,
        label: String,
        r: RingData,
        accent: Int,
        iconRes: Int,
        sizeDp: Int,
        pal: Pal,
        aim: Double = -1.0,
    ) {
        val strokeDp = sizeDp * 0.09f
        val arc = arcBitmap(context, sizeDp, strokeDp, pal.track, r.color(accent, pal), r.frac, r.arcs)
        if (aim >= 0) aimMark(context, arc, strokeDp, aim, pal.ink)
        views.setImageViewBitmap(at.dial,
            if (r.numeral) arc else withIcon(context, arc, iconRes, pal.inkMuted))
        views.setViewVisibility(at.value, if (r.numeral) View.VISIBLE else View.GONE)
        if (r.numeral) {
            val lines = ringLines(r.value)
            val max = sizeDp * if (lines.size > 1) 0.18f else 0.27f
            views.setTextViewText(at.value, lines.joinToString("\n"))
            views.setTextColor(at.value, if (r.measured) pal.ink else pal.inkMuted)
            views.setTextViewTextSize(at.value, TypedValue.COMPLEX_UNIT_DIP,
                lines.minOf { fitted(it, max, sizeDp - 2 * strokeDp - 12) })
        }
        // A face that names its ring elsewhere, or not at all, has no caption.
        views.setContentDescription(at.dial, "$label ${r.value}")
        if (at.cap == 0) return
        views.setTextViewText(at.cap, label)
        views.setTextColor(at.cap, pal.ink2)
        views.setViewVisibility(at.word, if (r.word.isEmpty()) View.GONE else View.VISIBLE)
        views.setTextViewText(at.word, r.word)
        views.setTextColor(at.word, pal.inkMuted)
    }

    /** The target's mark across the ring, [aim] of the way round. */
    private fun aimMark(context: Context, ring: Bitmap, strokeDp: Float, aim: Double, color: Int) {
        val d = context.resources.displayMetrics.density
        val c = ring.width / 2f
        val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            strokeWidth = 2.5f * d
            strokeCap = Paint.Cap.ROUND
        }
        Canvas(ring).apply {
            rotate((aim.coerceAtMost(1.0) * 360).toFloat(), c, c)
            drawLine(c, 1.25f * d, c, strokeDp * d, pen)
        }
    }

    /** [value] as a ring holds it: "7 Std. 17 Min." is too wide for one line,
     *  so the minutes go under the hours. "7h 17m" stays as it is. */
    internal fun ringLines(value: String): List<String> {
        val words = value.split(' ')
        val i = words.indexOfLast { it.firstOrNull()?.isDigit() == true }
        if (value.length <= 7 || i <= 0 || words.take(i).none { w -> w.any { it.isLetter() } }) return listOf(value)
        return listOf(words.take(i).joinToString(" "), words.drop(i).joinToString(" "))
    }

    /** [max], or the size at which [text] is [width] wide. */
    fun fitted(text: String, max: Float, width: Float): Float {
        val paint = Paint().apply {
            typeface = Typeface.DEFAULT_BOLD
            textSize = max
        }
        val w = paint.measureText(text)
        return if (w <= width) max else max * width / w
    }

    /**
     * The dial with the ring's ICON at its centre, for a face that sets the
     * number beside it or under it.
     *
     * The icon is drawn into the same bitmap rather than stacked as a second
     * RemoteViews child: one view per dial, and the tint cannot drift from the
     * arc it sits in.
     */
    fun dialBitmap(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        trackColor: Int,
        color: Int,
        t: Double,
        iconRes: Int,
        arcs: List<StageArc> = emptyList(),
    ): Bitmap {
        return withIcon(context, arcBitmap(context, sizeDp, strokeDp, trackColor, color, t, arcs),
            iconRes, color)
    }

    /** One ring as a bar [widthDp] long, with the target's mark. */
    fun barBitmap(context: Context, widthDp: Int, r: RingData, accent: Int, aim: Double, pal: Pal): Bitmap {
        val d = context.resources.displayMetrics.density
        val w = widthDp * d
        val bmp = Bitmap.createBitmap(w.toInt(), (12 * d).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val pen = Paint(Paint.ANTI_ALIAS_FLAG)
        val round = 4 * d
        fun bar(to: Float) = RectF(0f, 2 * d, to, 10 * d)
        pen.color = pal.track
        canvas.drawRoundRect(bar(w), round, round, pen)
        val end = (w * r.frac.coerceAtMost(1.0)).toFloat()
        if (r.frac > 0) {
            val fill = bar(end.coerceAtLeast(2 * round))
            canvas.save()
            canvas.clipPath(android.graphics.Path().apply {
                addRoundRect(fill, round, round, android.graphics.Path.Direction.CW)
            })
            if (r.arcs.isEmpty()) {
                val c = r.color(accent, pal)
                pen.shader = LinearGradient(0f, 0f, fill.right, 0f,
                    IntArray(9) { ringShade(c, it / 8f, 1f, true) }, null, Shader.TileMode.CLAMP)
                canvas.drawRect(fill, pen)
                pen.shader = null
            } else {
                var x = 0f
                for (a in r.arcs) {
                    pen.color = a.color
                    val next = x + (w * a.fraction).toFloat()
                    canvas.drawRect(x, fill.top, next, fill.bottom, pen)
                    x = next
                }
            }
            canvas.restore()
        }
        if (aim >= 0) {
            pen.color = pal.ink
            val x = (w * aim.coerceAtMost(1.0)).toFloat().coerceIn(1.25f * d, w - 1.25f * d)
            canvas.drawRoundRect(RectF(x - 1.25f * d, 0f, x + 1.25f * d, 12 * d), d, d, pen)
        }
        return bmp
    }

    /** [iconRes] in [color], [sizeDp] square. */
    fun iconBitmap(context: Context, iconRes: Int, color: Int, sizeDp: Int): Bitmap {
        val px = (sizeDp * context.resources.displayMetrics.density).toInt().coerceAtLeast(1)
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        ContextCompat.getDrawable(context, iconRes)?.mutate()?.apply {
            setBounds(0, 0, px, px)
            setTint(color)
            draw(Canvas(bmp))
        }
        return bmp
    }

    /** Today's battery glyph, filled to the level, with a bolt while charging. */
    fun batteryBitmap(context: Context, b: Battery, color: Int): Bitmap {
        val d = context.resources.displayMetrics.density
        val bmp = Bitmap.createBitmap((20 * d).toInt(), (11 * d).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = 1.2f * d
        }
        canvas.drawRoundRect(RectF(.6f * d, .6f * d, 16.9f * d, 10.4f * d), 3 * d, 3 * d, pen)
        pen.style = Paint.Style.FILL
        canvas.drawRoundRect(RectF(17.9f * d, 3.7f * d, 19.4f * d, 7.3f * d), .8f * d, .8f * d, pen)
        if (b.charging) {
            canvas.drawPath(android.graphics.Path().apply {
                moveTo(9.8f * d, 1.8f * d); lineTo(5.6f * d, 6.1f * d); lineTo(8.4f * d, 6.1f * d)
                lineTo(7.7f * d, 9.2f * d); lineTo(11.9f * d, 4.9f * d); lineTo(9.1f * d, 4.9f * d)
                close()
            }, pen)
        } else {
            canvas.drawRoundRect(RectF(2.2f * d, 2.2f * d, (2.2f + 13.1f * b.pct / 100f) * d, 8.8f * d),
                1.4f * d, 1.4f * d, pen)
        }
        return bmp
    }

    /** The arc split by stage where Dart published [arcs], else one colour to [t]. */
    private fun arcBitmap(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        trackColor: Int,
        color: Int,
        t: Double,
        arcs: List<StageArc>,
    ): Bitmap =
        if (arcs.isNotEmpty()) stageRing(context, sizeDp, strokeDp, trackColor, arcs)
        else ringBitmap(context, sizeDp, strokeDp, trackColor, color, t)

    /** [iconRes] tinted [color], centred in [bmp] at a third of its width. */
    fun withIcon(context: Context, bmp: Bitmap, iconRes: Int, color: Int): Bitmap {
        val icon = ContextCompat.getDrawable(context, iconRes) ?: return bmp
        val px = bmp.width
        val side = (px * 0.34f).toInt().coerceAtLeast(1)
        val left = (px - side) / 2
        icon.setBounds(left, left, left + side, left + side)
        icon.setTint(color)
        icon.draw(Canvas(bmp))
        return bmp
    }

    // ── the baseline gauge (Home's Vitals only rings) ───────────────────────
    // A port of BaselineGauge (lib/ui2/baseline_gauge.dart): a 300 degree
    // band of zones with the gap at the bottom, z = ±3 at the ends, and a dot at
    // today's z. The range numbers it writes inside the arc are left out:
    // the Home painter only draws them from a 30 pt radius up, and a widget
    // dial is far smaller.
    private const val GAUGE_HALF_SWEEP = 150.0
    private const val GAUGE_MAX_Z = 3.0

    /** Canvas angle (degrees, 0 = 3 o'clock) for [z]; the top centre is z = 0. */
    private fun gaugeAngle(z: Double): Double =
        -90.0 + z.coerceIn(-GAUGE_MAX_Z, GAUGE_MAX_Z) / GAUGE_MAX_Z * GAUGE_HALF_SWEEP

    /** `gaugeColor`: good within usual, warn to |z| = 2, bad beyond. One-sided:
     *  below usual is always good. */
    private fun gaugeColor(z: Double, twoSided: Boolean, pal: Pal): Int {
        if (!twoSided && z < 0) return pal.good
        val a = kotlin.math.abs(z)
        return if (a <= 1) pal.good else if (a <= 2) pal.warn else pal.bad
    }

    fun gaugeBitmap(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        z: Double,
        twoSided: Boolean,
        pal: Pal,
        iconRes: Int,
        iconColor: Int,
    ): Bitmap {
        val density = context.resources.displayMetrics.density
        val px = (sizeDp * density).toInt().coerceAtLeast(1)
        val stroke = strokeDp * density
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val r = px / 2f - stroke / 2f
        val rect = RectF(px / 2f - r, px / 2f - r, px / 2f + r, px / 2f + r)
        val bar = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        // Outermost zone first, usual last: each piece's round end overlaps
        // the next piece out, so the rounds point to the gap and the band
        // never breaks — the sleep ring's overlap, mirrored about the top.
        val zones = listOf(Triple(-3.0, -2.0, pal.bad), Triple(2.0, 3.0, pal.bad),
            Triple(-2.0, -1.0, pal.warn), Triple(1.0, 2.0, pal.warn)).filter {
            twoSided || it.first > 0
        } + listOf(if (twoSided) Triple(-1.0, 1.0, pal.good) else Triple(-3.0, 1.0, pal.good))
        for ((from, to, color) in zones) {
            val a0 = gaugeAngle(from)
            // A gauge has no start or end: its colours deepen from top to bottom.
            bar.shader = LinearGradient(0f, rect.top, 0f, rect.bottom,
                ringShade(color, 0f, .5f, false), ringShade(color, 1f, .5f, false),
                Shader.TileMode.CLAMP)
            canvas.drawArc(rect, a0.toFloat(), (gaugeAngle(to) - a0).toFloat(), false, bar)
        }
        val a = Math.toRadians(gaugeAngle(z))
        val cx = px / 2f + (kotlin.math.cos(a) * r).toFloat()
        val cy = px / 2f + (kotlin.math.sin(a) * r).toFloat()
        val dot = Paint(Paint.ANTI_ALIAS_FLAG)
        dot.color = pal.card
        canvas.drawCircle(cx, cy, stroke * 1.05f, dot)
        dot.color = gaugeColor(z, twoSided, pal)
        canvas.drawCircle(cx, cy, stroke * .8f, dot)
        dot.color = pal.card
        canvas.drawCircle(cx, cy, stroke * .4f, dot)
        return withIcon(context, bmp, iconRes, iconColor)
    }

    /** DashedRing (lib/ui2/charts.dart): [segments] beads from 12 o'clock,
     *  the first [t] of them in [color] — "6 of 14 nights" is 14 beads, 6 lit. */
    fun dashedBitmap(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        trackColor: Int,
        color: Int,
        t: Double,
        segments: Int,
        iconRes: Int,
    ): Bitmap {
        val density = context.resources.displayMetrics.density
        val px = (sizeDp * density).toInt().coerceAtLeast(1)
        val stroke = strokeDp * density
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val inset = stroke / 2f
        val rect = RectF(inset, inset, px - inset, px - inset)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        val filled = Math.round(segments * t.coerceIn(0.0, 1.0)).toInt()
        val gap = 360f / segments
        for (i in 0 until segments) {
            paint.color = if (i >= filled) trackColor
                else ringShade(color, if (filled < 2) .5f else i / (filled - 1f), .5f, false)
            canvas.drawArc(rect, -90f + gap * i, gap * 0.3f, false, paint)
        }
        return withIcon(context, bmp, iconRes, color)
    }

    /** One stage of the sleep ring: its colour and its share of a lap. */
    class StageArc(val color: Int, val fraction: Double)

    /** [key] ("lightARGB,darkARGB,fraction;…") for this theme,
     *  or empty when it is missing or malformed. */
    fun stageArcs(prefs: SharedPreferences, key: String): List<StageArc> {
        val raw = prefs.getString(key, "") ?: ""
        if (raw.isEmpty()) return emptyList()
        val dark = prefs.getBoolean("theme_dark", false)
        return raw.split(';').mapNotNull { part ->
            val f = part.split(',')
            if (f.size != 3) return@mapNotNull null
            val color = (if (dark) f[1] else f[0]).toLongOrNull()?.toInt() ?: return@mapNotNull null
            val frac = f[2].toDoubleOrNull() ?: return@mapNotNull null
            StageArc(color, frac)
        }
    }

    /**
     * StageRing (lib/ui2/charts.dart) on one lap: the track, then each stage's
     * share of the sweep from 12 o'clock with round caps, each stage's end
     * laid over the next one's start as Home draws it. Against your average
     * the arcs arrive already scaled to one lap (SleepRingModel.oneLap), every
     * stage in proportion; the clamp below is a guard, not the cap (the
     * number under it still says 112%).
     */
    fun stageBitmap(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        trackColor: Int,
        arcs: List<StageArc>,
        iconRes: Int,
        iconColor: Int,
    ): Bitmap = withIcon(context, stageRing(context, sizeDp, strokeDp, trackColor, arcs),
        iconRes, iconColor)

    private fun stageRing(
        context: Context,
        sizeDp: Int,
        strokeDp: Float,
        trackColor: Int,
        arcs: List<StageArc>,
    ): Bitmap {
        val density = context.resources.displayMetrics.density
        val px = (sizeDp * density).toInt().coerceAtLeast(1)
        val stroke = strokeDp * density
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val inset = stroke / 2f
        val rect = RectF(inset, inset, px - inset, px - inset)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        paint.color = trackColor
        canvas.drawArc(rect, 0f, 360f, false, paint)
        // Where each stage starts and ends, clamped to one lap.
        val spans = mutableListOf<Triple<Int, Float, Float>>()
        var at = 0.0
        for (a in arcs) {
            if (at >= 1.0) break
            val end = (at + a.fraction.coerceAtLeast(0.0)).coerceAtMost(1.0)
            if (end > at) spans.add(Triple(a.color, (at * 360).toFloat(), ((end - at) * 360).toFloat()))
            at = end
        }
        // Last stage first, so each earlier stage's end cap sits on top.
        // Half the run of a one-colour ring: here the colour is the stage.
        val depth = (if (spans.size == 1) 1f else .5f) * (at / .2).coerceAtMost(1.0).toFloat()
        val closed = spans.size > 1 && at > .999
        for ((color, start, sweep) in spans.asReversed()) {
            shadedArc(canvas, rect, stroke, -90f + start, sweep, color, depth, spans.size == 1,
                startCap = !(closed && start == 0f))
        }
        // A full lap ends over its own start, as Home's does: the half of the
        // round end that is past 12 o'clock.
        if (closed) {
            canvas.clipRect(rect.centerX(), 0f, px.toFloat(), px.toFloat())
            shadedArc(canvas, rect, stroke, -90.04f, .04f, spans.last().first, depth, false)
        }
        return bmp
    }

    /** Tap anywhere on a widget → open the app. */
    fun openAppIntent(context: Context): PendingIntent =
        PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
}
