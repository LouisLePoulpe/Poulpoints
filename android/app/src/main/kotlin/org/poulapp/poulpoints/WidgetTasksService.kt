package org.poulapp.poulpoints

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.net.Uri
import android.view.View
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit
import android.os.Build
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONObject

object WidgetTasks {
    fun template(c: Context, widget: Int): PendingIntent {
        val intent = Intent(c, WidgetActionReceiver::class.java)
            .setAction("org.poulapp.poulpoints.WIDGET")
            .setData(Uri.parse("poulpoints-completion://widget/$widget"))
            .putExtra("authorization", Integration.actionKey(c))
        // Collection rows must fill in their task ID and revision. The target
        // receiver is fixed; the receiver still verifies the key.
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(c, widget, intent, flags)
    }
    /** Number of local calendar days overdue; resilient to 23/25-hour DST days. */
    internal fun overdueDays(dueMillis: Long, nowMillis: Long): Int? {
        if (dueMillis >= nowMillis) return null
        fun epochDay(millis: Long): Long {
            val local = Calendar.getInstance().apply { timeInMillis = millis }
            val utc = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
                clear()
                set(local.get(Calendar.YEAR), local.get(Calendar.MONTH), local.get(Calendar.DAY_OF_MONTH))
            }
            return TimeUnit.MILLISECONDS.toDays(utc.timeInMillis)
        }
        return (epochDay(nowMillis) - epochDay(dueMillis)).toInt().coerceAtLeast(0)
    }
    /** « aujourd’hui 16:30 », « demain », « mar. 5 janv. ». */
    internal fun dayText(due: Long, hasTime: Boolean, now: Long = System.currentTimeMillis()): String {
        val day = Calendar.getInstance().apply { timeInMillis = now }
        fun isDay(shift: Int): Boolean {
            val other = (day.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, shift) }
            val wanted = Calendar.getInstance().apply { timeInMillis = due }
            return other.get(Calendar.YEAR) == wanted.get(Calendar.YEAR) &&
                other.get(Calendar.DAY_OF_YEAR) == wanted.get(Calendar.DAY_OF_YEAR)
        }
        val text = when {
            isDay(0) -> "aujourd’hui"
            isDay(1) -> "demain"
            isDay(-1) -> "hier"
            else -> SimpleDateFormat("EEE d MMM", Locale.FRENCH).format(Date(due))
        }
        return if (hasTime) text + " " + SimpleDateFormat("HH:mm", Locale.FRENCH).format(Date(due)) else text
    }
    fun row(c: Context, task: JSONObject): RemoteViews {
        val row = RemoteViews(c.packageName, R.layout.poulpoints_widget_row)
        row.setTextViewText(R.id.task_title, task.getString("title"))
        // Wall-clock deadline read in the current zone: 09:00 stays 09:00 abroad.
        val dueMillis = Integration.dueMillis(task)
        row.setTextViewText(R.id.task_detail, task.getString("list") +
            (dueMillis?.let { ", " + dayText(it, task.optBoolean("hasDueTime", true)) } ?: ""))
        if (Build.VERSION.SDK_INT >= 31 && task.has("color")) {
            // The colour of the project, as in the app.
            row.setColorStateList(R.id.task_box, "setBackgroundTintList",
                ColorStateList.valueOf(task.getLong("color").toInt()),
                ColorStateList.valueOf(task.getLong("colorNight").toInt()))
        }
        val overdue = if (dueMillis == null) null else overdueDays(dueMillis, System.currentTimeMillis())
            // For a day, without a time: late only once that day is over.
            ?.takeIf { it > 0 || task.optBoolean("hasDueTime", true) }
        // Android can reuse the view of a late task: the colour is always set,
        // or a future date would stay red (seen on a Pixel).
        val ink = if (overdue != null) R.color.poul_widget_late else R.color.poul_widget_text
        // By name from Android 12: it follows the light and dark modes, while a
        // colour read here stayed pale on a pale row until the next refresh.
        if (Build.VERSION.SDK_INT >= 31) row.setColor(R.id.task_detail, "setTextColor", ink)
        else row.setTextColor(R.id.task_detail, c.getColor(ink))
        row.setViewVisibility(R.id.task_overdue_label, if (overdue != null) View.VISIBLE else View.GONE)
        row.setTextViewText(R.id.task_overdue_label, when (overdue) { null -> ""; 0 -> "!"; else -> "J+$overdue" })
        row.setContentDescription(R.id.task_overdue_label, when (overdue) {
            null -> ""; 0 -> "En retard"; else -> "En retard de $overdue jour(s)"
        })
        row.setOnClickFillInIntent(R.id.task_done, Intent().putExtra("operation", "complete")
            .putExtra("id", task.getString("id"))
            .putExtra("revision", task.getString("revision")))
        row.setContentDescription(R.id.task_info, "Ouvrir " + task.getString("title"))
        row.setOnClickFillInIntent(R.id.task_info, Intent()
            .putExtra("operation", "open-task")
            .putExtra("id", task.getString("id")))
        return row
    }
}

/** Legacy collection host for Android 7–11; Android 12+ uses inline items. */
class WidgetTasksService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = TaskRows(
        applicationContext, intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1))
}

class TaskRows(private val context: Context, private val widget: Int) : RemoteViewsService.RemoteViewsFactory {
    private var tasks = emptyList<JSONObject>()
    override fun onCreate() { onDataSetChanged() }
    override fun onDataSetChanged() {
        val filter = Integration.prefs(context).getString("widget-list-$widget", "")!!
        val data = Integration.snapshot(context).getJSONArray("tasks")
        tasks = (0 until data.length()).map { data.getJSONObject(it) }
            .filter { filter.isEmpty() || it.getString("list") == filter }
    }
    override fun onDestroy() { tasks = emptyList() }
    override fun getCount() = tasks.size
    override fun getViewAt(position: Int): RemoteViews? = tasks.getOrNull(position)?.let { WidgetTasks.row(context, it) }
    override fun getLoadingView(): RemoteViews? = null
    override fun getViewTypeCount() = 1
    override fun getItemId(position: Int) = position.toLong()
    override fun hasStableIds() = false
}
