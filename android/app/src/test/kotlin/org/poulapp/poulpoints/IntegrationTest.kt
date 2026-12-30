package org.poulapp.poulpoints

import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.widget.ListView
import android.widget.TextView
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class)
class IntegrationTest {
    private lateinit var app: Application
    private fun data(at: Long = System.currentTimeMillis()+60000) = JSONObject("""{"version":1,"tasks":[{"id":"a","title":"Rappel A","list":"Personnel","revision":"42","due":$at,"remindAt":$at}]}""")
    @Before fun setup() { app=RuntimeEnvironment.getApplication(); Integration.prefs(app).edit().clear().commit() }
    @Test @Config(qualifiers = "night") fun widgetUsesReadableDarkPalette() {
        val root = PoulpointsWidget.render(app,99).apply(app,android.appwidget.AppWidgetHostView(app))
        assertEquals(android.graphics.Color.parseColor("#FFFFFF"),root.findViewById<TextView>(R.id.widget_subtitle).currentTextColor)
        assertEquals(android.graphics.Color.parseColor("#101935"),app.getColor(R.color.poul_widget_background))
    }
    @Test @Config(qualifiers = "notnight") fun widgetRetainsLightPalette() {
        val root = PoulpointsWidget.render(app,99).apply(app,android.appwidget.AppWidgetHostView(app))
        assertEquals(android.graphics.Color.parseColor("#0B2559"),root.findViewById<TextView>(R.id.widget_subtitle).currentTextColor)
    }
    @Test fun taskForTodayWithoutTimeIsNotLate() {
        fun label(hasTime: Boolean): Int {
            val midnight = java.util.Calendar.getInstance().apply { set(java.util.Calendar.HOUR_OF_DAY, 0); set(java.util.Calendar.MINUTE, 0); set(java.util.Calendar.SECOND, 0); set(java.util.Calendar.MILLISECOND, 0) }
            val task = JSONObject().put("id", "a").put("revision", "1").put("title", "A").put("list", "Personnel")
                .put("due", midnight.timeInMillis).put("hasDueTime", hasTime)
            return WidgetTasks.row(app, task).apply(app, android.appwidget.AppWidgetHostView(app)).findViewById<TextView>(R.id.task_overdue_label).visibility
        }
        assertEquals(android.view.View.GONE, label(false))
        assertEquals(android.view.View.VISIBLE, label(true))
    }
    @Test fun dayInWords() {
        fun at(day: Int, hour: Int) = java.util.Calendar.getInstance().apply { clear(); set(2026, 11, day, hour, 30) }.timeInMillis
        val now = at(29, 14)
        assertEquals("aujourd’hui 16:30", WidgetTasks.dayText(at(29, 16), true, now))
        assertEquals("aujourd’hui", WidgetTasks.dayText(at(29, 0), false, now))
        assertEquals("demain 09:30", WidgetTasks.dayText(at(30, 9), true, now))
        assertEquals("hier", WidgetTasks.dayText(at(28, 23), false, now))
        assertEquals("jeu. 31 déc.", WidgetTasks.dayText(at(31, 9), false, now))
    }
    @Test fun widgetCountsInWords() {
        fun subtitle() = PoulpointsWidget.render(app,99).apply(app,android.appwidget.AppWidgetHostView(app)).findViewById<TextView>(R.id.widget_subtitle).text.toString()
        assertEquals("Rien à faire", subtitle())
        Integration.publish(app,data())
        assertEquals("1 tâche à faire", subtitle())
        Integration.prefs(app).edit().putString("widget-list-99","Travail").commit()
        assertEquals("Travail, rien à faire", subtitle())
    }
    @Test fun alarmsAreReplacedAndCancelled() {
        val alarms=shadowOf(app.getSystemService(AlarmManager::class.java))
        Integration.publish(app,data())
        assertEquals(1,alarms.scheduledAlarms.size)
        Integration.publish(app,data(System.currentTimeMillis()+120000))
        assertEquals(1,alarms.scheduledAlarms.size)
        Integration.publish(app,JSONObject("""{"version":1,"tasks":[]}"""))
        assertEquals(0,alarms.scheduledAlarms.size)
    }
    @Test fun multipleRemindersAdvanceWithoutDuplicatingAndCancelTogether() {
        val first=System.currentTimeMillis()
        val second=first+60000
        val snapshot=data(first)
        snapshot.getJSONArray("tasks").getJSONObject(0).put("remindAts",org.json.JSONArray().put(first).put(second))
        Integration.publish(app,snapshot)
        val alarms=shadowOf(app.getSystemService(AlarmManager::class.java))
        ReminderReceiver().onReceive(app,Intent("REMIND").putExtra("id","a").putExtra("at",first))
        assertEquals(second,shadowOf(alarms.scheduledAlarms.single().operation!!).savedIntent.getLongExtra("at",-1))
        val manager=app.getSystemService(NotificationManager::class.java)
        manager.cancelAll()
        ReminderReceiver().onReceive(app,Intent("REMIND").putExtra("id","a").putExtra("at",first))
        assertEquals(0,shadowOf(manager).size())
        Integration.publish(app,JSONObject("""{"version":1,"tasks":[]}"""))
        assertEquals(0,alarms.scheduledAlarms.size)
    }
    @Test fun notificationSnoozeQueuesAnAuthenticatedBackgroundCommand() {
        val pending=Integration.open(app,"snooze",data().getJSONArray("tasks").getJSONObject(0))
        assertTrue(pending.isBroadcast)
        Integration.acceptAction(app,shadowOf(pending).savedIntent)
        assertTrue(Integration.hasCompletions(app))
    }
    @Test fun notificationDeliveredOnceAndCancelledWhenTaskCompletes() {
        val at=System.currentTimeMillis()
        val manager=app.getSystemService(NotificationManager::class.java)
        Integration.publish(app,data(at))
        val intent=Intent("REMIND").putExtra("id","a").putExtra("at",at)
        ReminderReceiver().onReceive(app,intent)
        assertEquals(1,shadowOf(manager).size())
        manager.cancelAll()
        ReminderReceiver().onReceive(app,intent)
        assertEquals(0,shadowOf(manager).size())
        Integration.publish(app,JSONObject("""{"version":1,"tasks":[]}"""))
        ReminderReceiver().onReceive(app,intent)
        assertEquals(0,shadowOf(manager).size())
    }
    @Test fun staleAlarmDoesNotNotifyAfterReschedule() {
        Integration.publish(app,data(System.currentTimeMillis()+120000))
        ReminderReceiver().onReceive(app,Intent("REMIND").putExtra("id","a").putExtra("at",1L))
        assertEquals(0,shadowOf(app.getSystemService(NotificationManager::class.java)).size())
    }
    @Test fun rebootRestoresAlarmFromPersistentProjection() {
        Integration.publish(app,data())
        val alarms=shadowOf(app.getSystemService(AlarmManager::class.java))
        val existing=alarms.scheduledAlarms.single()
        app.getSystemService(AlarmManager::class.java).cancel(existing.operation!!)
        assertEquals(0,alarms.scheduledAlarms.size)
        ReminderReceiver().onReceive(app,Intent(Intent.ACTION_BOOT_COMPLETED))
        assertEquals(1,alarms.scheduledAlarms.size)
    }
    @Test fun widgetRendersAndFiltersTasks() {
        Integration.publish(app,data())
        val widgets=shadowOf(AppWidgetManager.getInstance(app))
        val id=widgets.createWidget(PoulpointsWidget::class.java,R.layout.poulpoints_widget)
        PoulpointsWidget.refresh(app)
        val view=PoulpointsWidget.render(app,id).apply(app,android.appwidget.AppWidgetHostView(app))
        val list = view.findViewById<ListView>(R.id.widget_tasks)
        assertEquals("Rappel A",list.adapter.getView(0,null,list).findViewById<TextView>(R.id.task_title).text.toString())
        Integration.prefs(app).edit().putString("widget-list-$id","Travail").commit()
        PoulpointsWidget.refresh(app)
        assertEquals(0,PoulpointsWidget.render(app,id).apply(app,android.appwidget.AppWidgetHostView(app)).findViewById<ListView>(R.id.widget_tasks).adapter.count)
    }
    @Test fun widgetActionCarriesStableRevisionAndPrivateAuthorization() {
        val task=data().getJSONArray("tasks").getJSONObject(0)
        val pending=Integration.open(app,"complete",task)
        assertTrue(pending.isBroadcast)
        assertFalse(pending.isActivity)
        val intent=shadowOf(pending).savedIntent
        assertEquals(WidgetActionReceiver::class.java.name,intent.component!!.className)
        assertEquals("42",intent.getStringExtra("revision"))
        assertEquals("a",intent.getStringExtra("id"))
        assertEquals(Integration.actionKey(app),intent.getStringExtra("authorization"))
    }
    @Test fun widgetOverdueUsesLocalCalendarDays() {
        val calendar = java.util.Calendar.getInstance().apply {
            set(2027, java.util.Calendar.MARCH, 28, 13, 0, 0)
            set(java.util.Calendar.MILLISECOND, 0)
        }
        val now = calendar.timeInMillis
        val today = (calendar.clone() as java.util.Calendar).apply { set(java.util.Calendar.HOUR_OF_DAY, 10) }.timeInMillis
        val yesterday = (calendar.clone() as java.util.Calendar).apply { add(java.util.Calendar.DATE, -1) }.timeInMillis
        assertEquals(0, WidgetTasks.overdueDays(today, now))
        assertEquals(1, WidgetTasks.overdueDays(yesterday, now))
        assertNull(WidgetTasks.overdueDays(now + 1000, now))
    }
    @Test @Config(qualifiers = "night") fun futureTaskResetsColorAfterOverdueRowIsRecycled() {
        val now = System.currentTimeMillis()
        val old = JSONObject().put("id", "late").put("revision", "1")
            .put("title", "En retard").put("list", "Personnel")
            .put("due", now - 3L * 86400000L).put("hasDueTime", false)
        val upcoming = JSONObject().put("id", "future").put("revision", "2")
            .put("title", "À venir").put("list", "Personnel")
            .put("due", now + 3L * 86400000L).put("hasDueTime", true)

        // Android réemploie parfois la même vue entre deux lignes du widget.
        val parent = android.appwidget.AppWidgetHostView(app)
        val root = WidgetTasks.row(app, old).apply(app, parent)
        val detail = root.findViewById<TextView>(R.id.task_detail)
        assertEquals(app.getColor(R.color.poul_widget_late), detail.currentTextColor)

        WidgetTasks.row(app, upcoming).reapply(app, root)
        assertEquals("Personnel", detail.text.toString().substringBefore(", "))
        assertEquals(app.getColor(R.color.poul_widget_text), detail.currentTextColor)
        assertEquals(android.view.View.GONE, root.findViewById<android.view.View>(R.id.task_overdue_label).visibility)
    }

    @Test fun creatingPastReminderDoesNotNotifyImmediately() {
        val past = System.currentTimeMillis() - 60000
        Integration.publish(app, data(past))
        assertEquals(0, shadowOf(app.getSystemService(AlarmManager::class.java)).scheduledAlarms.size)
        // The snapshot still contains this reminder, so it remains visible
        // in task details and keeps its cloud/local state.
        assertEquals(past, Integration.times(Integration.snapshot(app).getJSONArray("tasks").getJSONObject(0)).single())
    }
    @Test fun widgetKeepsAllRowsWhenResized() {
        val data = data()
        val tasks = data.getJSONArray("tasks")
        for (n in 1..12) tasks.put(JSONObject(tasks.getJSONObject(0).toString()).put("id","task$n"))
        Integration.publish(app,data)
        val manager = AppWidgetManager.getInstance(app)
        val widgets = shadowOf(manager)
        val id = widgets.createWidget(PoulpointsWidget::class.java,R.layout.poulpoints_widget)
        fun resize(height: Int): Int {
            val options = android.os.Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,150)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,height)
            }
            manager.updateAppWidgetOptions(id,options)
            PoulpointsWidget().onAppWidgetOptionsChanged(app,manager,id,options)
            return PoulpointsWidget.render(app,id).apply(app,android.appwidget.AppWidgetHostView(app)).findViewById<ListView>(R.id.widget_tasks).adapter.count
        }
        assertEquals(13,resize(110))
        assertEquals(13,resize(400))
        assertEquals(13,resize(110))
    }
    @Test fun modernCollectionCanScrollToLastTask() {
        val source = data()
        val tasks = source.getJSONArray("tasks")
        for (n in 1..80) tasks.put(JSONObject(tasks.getJSONObject(0).toString()).put("id","row$n").put("title","Task $n"))
        Integration.publish(app,source)
        val root = PoulpointsWidget.render(app,99).apply(app,android.appwidget.AppWidgetHostView(app))
        val list = root.findViewById<ListView>(R.id.widget_tasks)
        val exact = android.view.View.MeasureSpec.EXACTLY
        fun layout() {
            root.measure(android.view.View.MeasureSpec.makeMeasureSpec(240,exact),android.view.View.MeasureSpec.makeMeasureSpec(240,exact))
            root.layout(0,0,240,240)
        }
        layout()
        assertEquals(81,list.adapter.count)
        assertTrue(list.canScrollVertically(1))
        list.setSelection(80)
        layout()
        assertEquals(80,list.lastVisiblePosition)
        assertEquals("Task 80",list.adapter.getView(80,null,list).findViewById<TextView>(R.id.task_title).text.toString())
    }
    @Test fun legacyCollectionKeepsAllTasksAndRefreshesFilter() {
        val source = data()
        val tasks = source.getJSONArray("tasks")
        for (n in 1..80) tasks.put(JSONObject(tasks.getJSONObject(0).toString()).put("id","row$n").put("title","Task $n"))
        Integration.publish(app,source)
        val rows = TaskRows(app,99)
        rows.onCreate()
        assertEquals(81,rows.count)
        assertNotNull(rows.getViewAt(80))
        Integration.prefs(app).edit().putString("widget-list-99","Travail").commit()
        rows.onDataSetChanged()
        assertEquals(0,rows.count)
    }
    @Test fun taskTitleOpensExactTaskAndRejectsForgedIntent() {
        val intent = Intent(shadowOf(WidgetTasks.template(app,99)).savedIntent)
            .putExtra("operation","open-task").putExtra("id","task-42")
        WidgetActionReceiver().onReceive(app, Intent(intent).putExtra("authorization","invalid"))
        assertNull(shadowOf(app).nextStartedActivity)
        WidgetActionReceiver().onReceive(app, intent)
        val launched = shadowOf(app).nextStartedActivity
        assertEquals(MainActivity::class.java.name, launched.component!!.className)
        assertEquals("task-42", launched.getStringExtra("id"))
        Integration.acceptAction(app, launched)
        val commands = JSONObject(Integration.prefs(app).getString("commands","{}")!!)
        assertEquals("open-task",commands.getJSONObject(commands.keys().next()).getString("action"))
        assertFalse(Integration.hasCompletions(app))
    }
    @Test fun collectionCompletionUsesBroadcastAndFilledTaskVersion() {
        val pending = WidgetTasks.template(app,99)
        assertTrue(pending.isBroadcast)
        assertFalse(pending.isImmutable)
        val intent = Intent(shadowOf(pending).savedIntent)
        intent.fillIn(Intent().putExtra("operation","complete").putExtra("id","last-row").putExtra("revision","51"),0)
        Integration.acceptAction(app,intent)
        val commands = JSONObject(Integration.prefs(app).getString("commands","{}")!!)
        val command = commands.getJSONObject(commands.keys().next())
        assertEquals("last-row",command.getString("id"))
        assertEquals("51",command.getString("revision"))
    }
    @Test fun onlyAuthorizedWidgetIntentsEnterQueueAndRepeatedClickIsIdempotent() {
        val forged=Intent("org.poulapp.poulpoints.WIDGET").putExtra("operation","complete").putExtra("id","a").putExtra("revision","42")
        Integration.acceptAction(app,forged)
        assertEquals("{}",Integration.prefs(app).getString("commands","{}"))
        val task=data().getJSONArray("tasks").getJSONObject(0)
        val authorized=shadowOf(Integration.open(app,"complete",task)).savedIntent
        Integration.acceptAction(app,Intent(authorized))
        Integration.acceptAction(app,Intent(authorized))
        val commands=JSONObject(Integration.prefs(app).getString("commands","{}")!!)
        assertEquals(1,commands.length())
        assertEquals("42",commands.getJSONObject(commands.keys().next()).getString("revision"))
    }

    // Voyage : les échéances sont des heures murales (sans fuseau).
    private fun wall(millis: Long, zone: String) = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", java.util.Locale.ROOT)
        .apply { timeZone = java.util.TimeZone.getTimeZone(zone) }.format(java.util.Date(millis))
    private fun <T> inZone(zone: String, block: () -> T): T {
        val previous = java.util.TimeZone.getDefault()
        java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone(zone))
        try { return block() } finally { java.util.TimeZone.setDefault(previous) }
    }
    @Test fun wallClockTimeIsReadInTheCurrentZone() {
        val paris = inZone("Europe/Paris") { Integration.wallMillis("2026-11-25T09:00:00.000") }
        val newYork = inZone("America/New_York") { Integration.wallMillis("2026-11-25T09:00:00.000") }
        assertEquals(java.time.Instant.parse("2026-11-25T08:00:00Z").toEpochMilli(), paris)
        assertEquals(java.time.Instant.parse("2026-11-25T14:00:00Z").toEpochMilli(), newYork)
        assertEquals(inZone("Europe/Paris") { Integration.wallMillis("2026-11-25T09:00") }, paris)
        assertNull(Integration.wallMillis("demain"))
    }
    @Test fun remindersFollowTheTravellerAndAreNotRepeated() {
        val now = System.currentTimeMillis()
        val local = wall(now + 2 * 3600000L, "Europe/Paris")
        val task = JSONObject().put("id","a").put("title","Dentiste").put("list","Personnel").put("revision","1")
            .put("due", now + 2 * 3600000L).put("dueLocal", local).put("hasDueTime", true)
            .put("remindAts", org.json.JSONArray().put(now + 2 * 3600000L))
            .put("remindLocals", org.json.JSONArray().put(local))
        val snapshot = JSONObject().put("version",1).put("tasks", org.json.JSONArray().put(task))
        val alarms = shadowOf(app.getSystemService(AlarmManager::class.java))
        inZone("Europe/Paris") { Integration.publish(app, snapshot) }
        val parisAt = alarms.scheduledAlarms.single().triggerAtTime
        // Arrivée à New York : Android envoie TIMEZONE_CHANGED, le rappel suit l'heure locale.
        inZone("America/New_York") { ReminderReceiver().onReceive(app, Intent(Intent.ACTION_TIMEZONE_CHANGED)) }
        val alarm = alarms.scheduledAlarms.single()
        assertEquals(inZone("America/New_York") { Integration.wallMillis(local) }, alarm.triggerAtTime)
        assertNotEquals(parisAt, alarm.triggerAtTime)
        // Le rappel sonne une fois…
        val fired = shadowOf(alarm.operation!!).savedIntent
        app.getSystemService(AlarmManager::class.java).cancel(alarm.operation!!) // il a sonné
        inZone("America/New_York") { ReminderReceiver().onReceive(app, fired) }
        val manager = app.getSystemService(NotificationManager::class.java)
        assertEquals(1, shadowOf(manager).size())
        manager.cancelAll()
        // …et pas une deuxième fois au retour à Paris (même heure murale).
        inZone("Europe/Paris") { ReminderReceiver().onReceive(app, Intent(Intent.ACTION_TIMEZONE_CHANGED)) }
        assertEquals(0, alarms.scheduledAlarms.size)
        // Le widget affiche l'échéance dans le fuseau actuel.
        assertEquals(inZone("America/New_York") { Integration.wallMillis(local) }, inZone("America/New_York") { Integration.dueMillis(task) })
    }
}
