package dev.hfps.orcaagents

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.text.StaticLayout
import android.text.TextPaint
import android.util.TypedValue
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.RemoteInput
import androidx.core.content.edit
import org.json.JSONObject

/** The notifications: what the computer sent (docs/phone.md, "The Android app"), one per card. */
object Notes {
    private const val ID = 1
    private const val RESULT = "orca.result"
    private const val READ_MS = 5_000L
    /** The text of an expanded notification with buttons, as Android lays it out: its size, what its sides take and its height. */
    private const val TEXT_SP = 14f
    private const val SIDES_DP = 116
    private const val ROOM_DP = 140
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
        val card = o.optString("clear").ifEmpty { o.optString("id") }
        if (card.isNotEmpty() && !newest(c, card, o.optLong("at"))) return
        if (o.has("clear")) return clear(c, card)
        if (card.isNotEmpty() && MainActivity.shows(card)) return
        post(c, o)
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
        val shown = manager(c).activeNotifications.firstOrNull { it.tag == tag(card) }?.notification ?: return
        if (!shown.extras.getBoolean(RESULT)) return manager(c).cancel(tag(card), ID)
        manager(c).notify(tag(card), ID, Notification.Builder.recoverBuilder(c, shown).setOnlyAlertOnce(true).setTimeoutAfter(READ_MS).build())
    }

    private fun tag(card: String) = if (card.isEmpty()) "orca-agents" else "card:$card"

    /**
     * Shows [o]. [result]: a button's outcome, in the text's place; [again] keeps the buttons (it may be tried again).
     */
    fun post(c: Context, o: JSONObject, result: String? = null, again: Boolean = false, sending: Boolean = false) {
        if (!NotificationManagerCompat.from(c).areNotificationsEnabled()) return
        channels(c)
        // The answer came after a newer message about the card: a new notification stays; after a clear, the result shows shortly.
        val late = result != null && !sending && seen(c).getLong(o.optString("id"), 0) > o.optLong("at")
        if (late && manager(c).activeNotifications.any { it.tag == tag(o.optString("id")) && !it.notification.extras.getBoolean(RESULT) }) return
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
        val b = NotificationCompat.Builder(c, channel)
            .setSmallIcon(R.drawable.ic_note)
            .setContentTitle(o.optString("title"))
            .setContentText(lines.firstOrNull() ?: where)
            .setStyle(NotificationCompat.BigTextStyle().bigText(lines.joinToString("\n").ifEmpty { where }))
            .setSubText(where.takeIf { lines.isNotEmpty() })
            .setContentIntent(open(c, o))
            .setAutoCancel(true)
            .setOnlyAlertOnce(result != null || o.optBoolean("quiet"))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .setCategory(if (kind == "needsYou") Notification.CATEGORY_MESSAGE else Notification.CATEGORY_STATUS)
        if (result != null) b.addExtras(Bundle().apply { putBoolean(RESULT, true) })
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
        manager(c).notify(tag(o.optString("id")), ID, b.build())
    }

    /** [runs], or its start and "…" when an expanded notification with buttons has no room for all of it, under [result]. */
    private fun shown(c: Context, runs: String, result: String?): String {
        val m = c.resources.displayMetrics
        val paint = TextPaint().apply { textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, TEXT_SP, m) }
        val width = minOf(m.widthPixels, m.heightPixels) - (SIDES_DP * m.density).toInt()
        fun height(s: String) = StaticLayout.Builder.obtain(s, 0, s.length, paint, width).build().height
        val room = (ROOM_DP * m.density).toInt() - if (result.isNullOrEmpty()) 0 else height(result)
        if (height(runs) <= room) return runs
        var n = runs.length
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
            else -> Intent(c, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts("orca-open", id.ifEmpty { "app" }, null)).putExtra(MainActivity.HASH, when {
                o.has("inbox") && !o.optBoolean("chat", true) -> "#inbox"
                id.isNotEmpty() -> MainActivity.chatHash(id)
                else -> ""
            })
        }
        return PendingIntent.getActivity(c, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }
}
