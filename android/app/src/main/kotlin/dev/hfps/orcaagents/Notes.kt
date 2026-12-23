package dev.hfps.orcaagents

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.text.StaticLayout
import android.text.TextPaint
import android.util.TypedValue
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import androidx.core.content.LocusIdCompat
import androidx.core.content.edit
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONObject

/** The notifications: what the computer sent (docs/phone.md, "The Android app"), one per card, each a conversation with
 *  its agent, those of a project under one summary. */
object Notes {
    private const val ID = 1
    private const val RESULT = "orca.result"
    /** It waits on the person (a summary counts these); its turn moved on while its bubble was open. */
    private const val WAITS = "orca.waits"
    private const val MOVED = "orca.moved"
    private const val NOTE = "orca.note"
    private const val PROJECT = "orca.project"
    private const val READ_MS = 5_000L
    /** The text of an expanded notification with buttons, as Android lays it out: its size, what its sides take and its height. */
    private const val TEXT_SP = 14f
    private const val SIDES_DP = 132
    private const val ROOM_DP = 140
    /** Android keeps this many characters of a message, and drops the rest without a sign. */
    private const val MAX_TEXT = 1000
    private const val BUBBLE_DP = 640
    /** The four buttons, as the engine names them. */
    const val REPLY = "reply"
    const val GO_AHEAD = "goAhead"
    const val APPROVE = "approve"
    const val DENY = "deny"

    fun manager(c: Context): NotificationManager = c.getSystemService(NotificationManager::class.java)

    private fun channels(c: Context) = manager(c).createNotificationChannels(listOf(
        NotificationChannel("needsYou", c.getString(R.string.channel_needs_you), NotificationManager.IMPORTANCE_HIGH),
        NotificationChannel("finished", c.getString(R.string.channel_finished), NotificationManager.IMPORTANCE_DEFAULT),
        NotificationChannel("failed", c.getString(R.string.channel_failed), NotificationManager.IMPORTANCE_DEFAULT),
        NotificationChannel("notice", c.getString(R.string.channel_notice), NotificationManager.IMPORTANCE_DEFAULT),
    ))

    /** One message from Firebase: a card's notification, or that its turn moved on. */
    fun receive(c: Context, sealed: String) {
        val o = Computer(c).open(sealed) ?: return
        o.optJSONObject("live")?.let { return if (newest(c, Live.TAG, o.optLong("at"))) Live.show(c, it) else Unit }
        val card = o.optString("clear").ifEmpty { o.optString("id") }
        if (card.isNotEmpty() && !newest(c, card, o.optLong("at"))) return
        if (o.has("clear")) return clear(c, card)
        val front = if (card.isEmpty()) null else MainActivity.showing(card)
        // The app shows the chat itself. A bubble that does lives on its notification, which follows without a sound.
        if (front != null && front !is BubbleActivity) return
        if (front != null) o.put("quiet", true)
        post(c, o)
        // A bot's picture this phone does not have yet: the same notification again, with it.
        if (Agent.fetch(c, o) && shown(c, tag(card))?.extras?.let { it.getString(NOTE) == o.optString("note") && !it.getBoolean(RESULT) } == true) post(c, o.put("quiet", true))
    }

    private fun seen(c: Context) = c.getSharedPreferences("notes", Context.MODE_PRIVATE)

    /** Firebase may deliver a card's messages out of order: an older one never replaces or revives a newer one's work. */
    private fun newest(c: Context, card: String, at: Long): Boolean {
        val p = seen(c)
        if (at < p.getLong(card, 0)) return false
        val old = at - 86_400_000
        p.edit { for ((k, v) in p.all) if ((v as? Long ?: 0) < old) remove(k); putLong(card, at) }
        return true
    }

    /** The turn moved on. A button's result just shown stays long enough to be read. */
    private fun clear(c: Context, card: String) {
        val shown = shown(c, tag(card)) ?: return
        // Without its notification an open bubble would close on the person: it stays, with nothing to answer, until they close it.
        val open = MainActivity.showing(card) is BubbleActivity
        if (!open && !shown.extras.getBoolean(RESULT)) return remove(c, tag(card), shown)
        val b = Notification.Builder.recoverBuilder(c, shown).setOnlyAlertOnce(true)
        if (open) b.setActions().addExtras(Bundle().apply { putBoolean(MOVED, true); putBoolean(WAITS, false) }) else b.setTimeoutAfter(READ_MS)
        place(c, tag(card), b.build())
    }

    /** The bubble of [card] was closed: its notification goes too when its turn had moved on. */
    fun bubbleClosed(c: Context, card: String) {
        shown(c, tag(card))?.takeIf { it.extras.getBoolean(MOVED) }?.let { remove(c, tag(card), it) }
    }

    /** Another computer: nothing of the old one stays. */
    fun forgetAll(c: Context) {
        manager(c).cancelAll()
        Agent.forgetAll(c)
        Shares.forgetAll(c)
    }

    // MARK: One project's notifications

    /** What was just posted or taken away, by tag: Android lists it only a moment later. */
    private val recent = mutableMapOf<String, Pair<Long, Notification?>>()

    private fun all(c: Context): Map<String, Notification> = synchronized(recent) {
        val now = SystemClock.elapsedRealtime()
        recent.values.removeAll { now - it.first > 2_000 }
        val out = manager(c).activeNotifications.filter { it.tag != null }.associate { it.tag to it.notification }.toMutableMap()
        for ((tag, r) in recent) r.second?.let { out[tag] = it } ?: out.remove(tag)
        out
    }

    private fun shown(c: Context, tag: String): Notification? = all(c)[tag]

    private fun place(c: Context, tag: String, n: Notification) {
        synchronized(recent) { recent[tag] = SystemClock.elapsedRealtime() to n }
        manager(c).notify(tag, ID, n)
        summarize(c, n.group.orEmpty())
    }

    private fun remove(c: Context, tag: String, n: Notification) {
        synchronized(recent) { recent[tag] = SystemClock.elapsedRealtime() to null }
        manager(c).cancel(tag, ID)
        summarize(c, n.group.orEmpty())
    }

    /** Android took the notification [tag] of [group] away (a swipe, a timeout). */
    fun gone(c: Context, tag: String, group: String) {
        synchronized(recent) { recent[tag] = SystemClock.elapsedRealtime() to null }
        summarize(c, group)
    }

    /** The summary of [group], a project's: how many of its conversations need the person. It goes with the last of them. */
    @Synchronized private fun summarize(c: Context, group: String) {
        if (group.isEmpty()) return
        val all = all(c)
        val mine = all.filter { it.value.group == group && it.key != group }.values
        val last = mine.maxByOrNull { it.`when` } ?: return manager(c).cancel(group, ID)
        val waits = mine.count { it.extras.getBoolean(WAITS) }
        val says = if (waits > 0) c.resources.getQuantityString(R.plurals.group_waits, waits, waits) else c.resources.getQuantityString(R.plurals.group_all, mine.size, mine.size)
        val name = last.extras.getString(PROJECT).orEmpty()
        val line = "$says · $name" // Android cuts the end when it is long
        if (all[group]?.extras?.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString() == line) return
        fun builder() = NotificationCompat.Builder(c, last.channelId).setSmallIcon(R.drawable.ic_note).setContentText(says)
        val n = builder().setContentTitle(name).setSubText(line).setGroup(group).setGroupSummary(true)
            // Only the conversations make a sound.
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_CHILDREN).setOnlyAlertOnce(true)
            .setContentIntent(go(c, "inbox", "#inbox")).setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE).setPublicVersion(builder().setContentTitle(c.getString(R.string.app_name)).build())
            .build()
        synchronized(recent) { recent[group] = SystemClock.elapsedRealtime() to n }
        manager(c).notify(group, ID, n)
    }

    /** What Android knows a card's notification and its conversation by, and the card of it. */
    fun tag(card: String) = if (card.isEmpty()) "orca-agents" else "card:$card"
    fun cardOf(tag: String): String? = tag.takeIf { it.startsWith("card:") }?.removePrefix("card:")

    /**
     * Shows [o]. [result]: a button's outcome, in the text's place; [again] keeps the buttons (it may be tried again).
     */
    fun post(c: Context, o: JSONObject, result: String? = null, again: Boolean = false, sending: Boolean = false) {
        if (!NotificationManagerCompat.from(c).areNotificationsEnabled()) return
        // The answer came after a newer message about the card: a new notification stays; after a clear, the result shows shortly.
        val late = result != null && !sending && seen(c).getLong(o.optString("id"), 0) > o.optLong("at")
        val tag = tag(o.optString("id"))
        if (late && shown(c, tag)?.extras?.getBoolean(RESULT) == false) return
        place(c, tag, build(c, o, result, again, late, sending))
    }

    fun build(c: Context, o: JSONObject, result: String? = null, again: Boolean = false, late: Boolean = false, sending: Boolean = false): Notification {
        channels(c)
        val kind = o.optString("kind")
        // The body's first line says what happened and where; then the ask or the last message.
        val where = o.optString("body").substringBefore('\n')
        val says = o.optString("body").substringAfter('\n', "")
        val asks = o.optString("asks")
        // What an approval would run, as much as the notification can show: Android clips the rest without a sign.
        val runs = o.optString("runs").let { if (it.isEmpty()) it else shown(c, it, result) }
        val lines = (if (runs.isEmpty()) listOf(result.orEmpty(), asks, says) else listOf(result.orEmpty(), runs, asks)).filter { it.isNotEmpty() }
        val channel = if (manager(c).getNotificationChannel(kind) != null) kind else "notice"
        // On a locked phone: the chat and its state, nothing of the agent's words or of what would run.
        val hidden = NotificationCompat.Builder(c, channel).setSmallIcon(R.drawable.ic_note)
            .setContentTitle(if (channel == "notice") c.getString(R.string.app_name) else o.optString("title"))
            .setContentText(manager(c).getNotificationChannel(channel).name).build()
        val text = lines.joinToString("\n").ifEmpty { where }
        val b = NotificationCompat.Builder(c, channel)
            .setSmallIcon(R.drawable.ic_note)
            .setContentTitle(o.optString("title"))
            .setContentText(lines.firstOrNull() ?: where)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setSubText(where.takeIf { lines.isNotEmpty() })
            .setContentIntent(open(c, o))
            .setAutoCancel(true)
            .setOnlyAlertOnce(result != null || o.optBoolean("quiet"))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .setCategory(if (kind == "needsYou") Notification.CATEGORY_MESSAGE else Notification.CATEGORY_STATUS)
        // The app says what came of a button; with its buttons kept, one text, as measured for Approve.
        val done = result?.takeIf { !again }
        if (o.optString("id").isNotEmpty()) conversation(c, o, b, if (done == null) text else lines.drop(1).joinToString("\n").ifEmpty { where }, done)
        val waits = kind == "needsYou" && (result == null || again)
        b.addExtras(Bundle().apply { putBoolean(RESULT, result != null); putBoolean(WAITS, waits); putString(NOTE, o.optString("note")) })
        if (result == null || again && !late) {
            val actions = o.optJSONArray("actions")
            for (i in 0 until (actions?.length() ?: 0)) {
                val a = actions!!.optString(i)
                // The engine offers it only with the whole command; nobody approves one this screen can't show whole either.
                if (a != APPROVE || runs == o.optString("runs")) button(c, o, a)?.let(b::addAction)
            }
        } else if (!sending) {
            // The computer clears it when the turn moves on; the long wait is for when it can't.
            b.setTimeoutAfter(if (late) READ_MS else 10 * 60_000)
        }
        return b.build()
    }

    /** Makes [b] a conversation: the agent says [text] in the chat, then the app [done]; under its project, and a bubble may open it. */
    private fun conversation(c: Context, o: JSONObject, b: NotificationCompat.Builder, text: String, done: String?) {
        val id = tag(o.optString("id"))
        val person = Agent.person(c, o)
        Agent.publish(c, o, id, person)
        val at = o.optLong("at")
        // A chat with a title of its own: Android then names who speaks above the words.
        val talk = NotificationCompat.MessagingStyle(Person.Builder().setName(c.getString(R.string.you)).build())
            .setConversationTitle(o.optString("title")).setGroupConversation(true)
        talk.addMessage(text, at, person)
        if (done != null) talk.addMessage(done, at, Person.Builder().setName(c.getString(R.string.app_name)).setIcon(IconCompat.createWithResource(c, R.mipmap.ic_launcher)).build())
        b.setStyle(talk)
            .setShortcutId(id).setLocusId(LocusIdCompat(id)).setWhen(at).setShowWhen(at > 0)
        val group = o.optString("group").let { if (it.isEmpty()) "" else "project:$it" }
        if (group.isNotEmpty()) b.setGroup(group).addExtras(Bundle().apply { putString(PROJECT, o.optString("project")) })
        b.setDeleteIntent(ActionReceiver.gone(c, id, group))
        if (!o.optBoolean("chat", true)) return
        val open = Intent(c, BubbleActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts("orca-bubble", o.optString("id"), null))
            .putExtra(MainActivity.HASH, MainActivity.chatHash(o.optString("id")))
        // Android fills in how the bubble's window opens, so it has to be mutable; it names our own activity.
        val intent = PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
        b.setBubbleMetadata(NotificationCompat.BubbleMetadata.Builder(intent, person.icon!!).setDesiredHeight(BUBBLE_DP).build())
    }

    /** [runs], or its start and "…" when an expanded notification with buttons has no room for all of it, under [result]. */
    private fun shown(c: Context, runs: String, result: String?): String {
        val m = c.resources.displayMetrics
        val paint = TextPaint().apply { textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, TEXT_SP, m) }
        val width = minOf(m.widthPixels, m.heightPixels) - (SIDES_DP * m.density).toInt()
        fun height(s: String) = StaticLayout.Builder.obtain(s, 0, s.length, paint, width).build().height
        val room = (ROOM_DP * m.density).toInt() - if (result.isNullOrEmpty()) 0 else height(result)
        if (runs.length <= MAX_TEXT && height(runs) <= room) return runs
        var n = minOf(runs.length, MAX_TEXT)
        while (n > 0 && height(runs.take(n) + "…") > room) n -= maxOf(1, n / 20)
        return runs.take(n).removeSuffix("…") + "…"
    }

    /** One button. Every one needs the phone unlocked. */
    private fun button(c: Context, o: JSONObject, action: String): NotificationCompat.Action? {
        val label = when (action) {
            REPLY -> R.string.action_reply
            GO_AHEAD -> R.string.action_go_ahead
            APPROVE -> R.string.action_approve
            DENY -> R.string.action_deny
            else -> return null
        }
        val i = Intent(c, ActionReceiver::class.java).setAction(action).putExtra("note", o.toString())
            // Tells one notification's intents from another's.
            .setData(Uri.fromParts("orca-note", o.optString("note"), action))
        // Android writes the reply's words into the intent, so that one has to be mutable.
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (action == REPLY) PendingIntent.FLAG_MUTABLE else PendingIntent.FLAG_IMMUTABLE
        val b = NotificationCompat.Action.Builder(R.drawable.ic_note, c.getString(label), PendingIntent.getBroadcast(c, 0, i, flags))
            .setAuthenticationRequired(true)
        if (action == REPLY) {
            b.addRemoteInput(RemoteInput.Builder(REPLY).setLabel(c.getString(R.string.reply_hint)).build())
                .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY).setAllowGeneratedReplies(false)
        }
        return b.build()
    }

    /** A tap: the card's chat, the Inbox tab when that chat does not open on the phone, a notice's https link, else the app. */
    private fun open(c: Context, o: JSONObject): PendingIntent {
        val id = o.optString("id")
        val url = o.optString("url")
        val i = when {
            url.startsWith("https://") -> Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            else -> return go(c, id.ifEmpty { "app" }, when {
                o.has("inbox") && !o.optBoolean("chat", true) -> "#inbox"
                id.isNotEmpty() -> MainActivity.chatHash(id)
                else -> ""
            })
        }
        return PendingIntent.getActivity(c, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /** Opens the app at [hash]; [name] tells one such intent from another. */
    fun go(c: Context, name: String, hash: String): PendingIntent = PendingIntent.getActivity(c, 0,
        Intent(c, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts("orca-open", name, null)).putExtra(MainActivity.HASH, hash),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
}
