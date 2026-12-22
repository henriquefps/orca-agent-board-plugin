package dev.hfps.orcaagents

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.net.Uri
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.edit
import org.json.JSONObject

/**
 * The live notification (docs/phone.md, "The Android app"): how many agents work and wait, the conversation to open first
 * and the running turn's time, which the phone counts. Android 16 shows it as a Live Update, older ones as an ongoing one.
 */
object Live {
    const val TAG = "live"
    private const val ID = 2
    /** With no news for this long (a computer that went off) it goes; opening the app brings it back. */
    private const val STALE_MS = 12 * 3_600_000L

    private fun store(c: Context) = c.getSharedPreferences("live", Context.MODE_PRIVATE)

    /** The computer's `live` message; empty: nothing runs or waits. */
    fun show(c: Context, s: JSONObject) {
        if (s.length() == 0) { again(c); return cancel(c) }
        if (store(c).getBoolean("dismissed", false) || !NotificationManagerCompat.from(c).areNotificationsEnabled()) return
        Notes.manager(c).createNotificationChannel(NotificationChannel(TAG, c.getString(R.string.channel_live), NotificationManager.IMPORTANCE_LOW).apply { setShowBadge(false) })
        Notes.manager(c).notify(TAG, ID, build(c, s))
    }

    fun cancel(c: Context) = Notes.manager(c).cancel(TAG, ID)

    /** Swiped away: it stays away until the work it was about is over or the app opens. */
    fun dismissed(c: Context) = store(c).edit { putBoolean("dismissed", true) }
    fun again(c: Context) = store(c).edit { remove("dismissed") }

    fun build(c: Context, s: JSONObject): Notification {
        val working = s.optInt("working")
        val waiting = s.optInt("waiting")
        val top = s.optJSONObject("top")
        val since = s.optLong("since")
        val counts = listOfNotNull(
            waiting.takeIf { it > 0 }?.let { c.resources.getQuantityString(R.plurals.live_waiting, it, it) },
            working.takeIf { it > 0 }?.let { c.resources.getQuantityString(R.plurals.live_working, it, it) },
        ).joinToString(" · ")
        val lines = listOfNotNull(
            top?.let { c.getString(R.string.live_next, it.optString("title")) },
            since.takeIf { it > 0 }?.let { c.getString(R.string.live_turn, s.optString("turn")) },
        )
        // On a locked phone: the numbers alone.
        val hidden = NotificationCompat.Builder(c, TAG).setSmallIcon(R.drawable.ic_note).setContentTitle(counts).setOngoing(true).build()
        val b = NotificationCompat.Builder(c, TAG)
            .setSmallIcon(R.drawable.ic_note)
            .setContentTitle(counts)
            .setContentText(lines.firstOrNull())
            .setStyle(NotificationCompat.BigTextStyle().bigText(lines.joinToString("\n")))
            .setContentIntent(Notes.go(c, "live", "#inbox"))
            .setDeleteIntent(ActionReceiver.gone(c, TAG))
            .setOngoing(true)
            .setRequestPromotedOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .setTimeoutAfter(STALE_MS)
            .setShowWhen(since > 0)
        if (since > 0) b.setWhen(since).setUsesChronometer(true)
        // The status bar's chip: who waits, else the turn's time, else who works.
        if (waiting > 0) b.setShortCriticalText(c.getString(R.string.live_chip_waiting, waiting))
        else if (since == 0L) b.setShortCriticalText(c.getString(R.string.live_chip_working, working))
        if (top != null) {
            val chat = if (top.optBoolean("chat")) MainActivity.chatHash(top.optString("id")) else "#inbox"
            b.addAction(NotificationCompat.Action.Builder(R.drawable.ic_note, c.getString(R.string.live_open), Notes.go(c, "live-top", chat)).build())
        }
        return b.build()
    }
}
