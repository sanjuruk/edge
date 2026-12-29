package wtf.openstrap.openstrap_edge

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Last night, on its own — the Android sibling of OpenStrapSleepWidget.swift.
 *
 * The one number people look for before they open anything. It is the trio's
 * sleep ring at full size plus the figure that does not fit in a third of a
 * card: efficiency.
 *
 * Everything it renders is resolved by WidgetService.push, including whether
 * there is a need to measure the night against at all — a night with no LEARNED
 * need draws an open track and says so rather than filling against a hardcoded
 * 8 h that is not this user's.
 */
class SleepWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, StrapWidgets.bySize(appWidgetManager, id, listOf(
                SizeF(110f, 110f) to build(context, widgetData, tall = false),
                SizeF(130f, 145f) to build(context, widgetData, tall = true),
            )))
        }
    }

    private fun build(context: Context, widgetData: SharedPreferences, tall: Boolean): RemoteViews {
        val w = StrapWidgets
        val pal = w.pal(widgetData)
        val views = if (!w.fresh(widgetData)) {
            RemoteViews(context.packageName, R.layout.widget_openstrap_nodata).apply {
                setTextColor(R.id.nodata_title, pal.ink)
                setTextColor(R.id.nodata_body, pal.inkMuted)
            }
        } else {
            val r = w.ring(widgetData, "sleep")
            val eff = w.readInt(widgetData, "sleep_efficiency", -1)
            RemoteViews(context.packageName, R.layout.widget_sleep).apply {
                w.numberDial(
                    context, this,
                    StrapWidgets.NumberDial(
                        R.id.dial_sleep, R.id.val_sleep, R.id.cap_sleep, R.id.sub_sleep),
                    context.getString(R.string.widget_sleep_label), r, pal.sleep,
                    R.drawable.ic_widget_sleep, if (tall) (if (r.why.isEmpty()) 92 else 56) else (if (r.why.isEmpty()) 54 else 32),
                    pal,
                )
                // Efficiency when the night has one, the reason when it does
                // not, and nothing at all when there is neither — never a dash.
                val foot = when {
                    r.measured && eff >= 0 -> "$eff% efficient"
                    !r.measured -> r.why
                    else -> ""
                }
                setViewVisibility(R.id.foot, if (foot.isEmpty()) View.GONE else View.VISIBLE)
                setTextViewText(R.id.foot, foot)
                setTextColor(R.id.foot, pal.inkMuted)
            }
        }
        views.setInt(R.id.widget_root, "setBackgroundResource", pal.bgRes)
        views.setOnClickPendingIntent(R.id.widget_root, w.openAppIntent(context))
        return views
    }
}
