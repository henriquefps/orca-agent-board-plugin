package dev.hfps.orcaagents

import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.app.RemoteInput
import org.json.JSONObject
import kotlin.concurrent.thread

/** A notification's button: tells the computer, and the notification shows what came of it. Also one that went away. */
class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == GONE) {
            val tag = intent.data?.schemeSpecificPart ?: return
            return if (tag == Live.TAG) Live.dismissed(context) else Notes.gone(context, tag, intent.getStringExtra("group").orEmpty())
        }
        val o = runCatching { JSONObject(intent.getStringExtra("note")!!) }.getOrNull() ?: return
        val action = intent.action ?: return
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(Notes.REPLY)?.toString()
        Notes.post(context, o, context.getString(R.string.result_sending), sending = true)
        val done = goAsync()
        thread {
            try {
                // Android already asked to unlock (`setAuthenticationRequired`), but may still say "locked" for a moment
                // after. A phone that skipped it goes no further.
                val lock = context.getSystemService(KeyguardManager::class.java)
                for (i in 1..10) if (lock.isDeviceLocked) Thread.sleep(150)
                if (lock.isDeviceLocked) return@thread Notes.post(context, o, context.getString(R.string.result_locked), again = true)
                val a = runCatching {
                    Computer(context).post("/android/action", JSONObject().put("note", o.getString("note")).put("action", action).put("text", text))
                }.getOrNull()
                val ok = context.getString(when (action) {
                    Notes.APPROVE -> R.string.result_approved
                    Notes.DENY -> R.string.result_denied
                    else -> R.string.result_sent
                })
                when {
                    a?.ok == true -> Notes.post(context, o, ok)
                    // Tried again safely: the computer runs an action of this notification once.
                    a?.error == null -> Notes.post(context, o, context.getString(R.string.result_unreachable), again = true)
                    else -> Notes.post(context, o, a.error, again = a.code >= 500)
                }
            } finally {
                done.finish()
            }
        }
    }

    companion object {
        private const val GONE = "gone"

        /** Android tells when the notification tagged [tag] was swiped away or timed out. */
        fun gone(c: Context, tag: String, group: String = ""): PendingIntent = PendingIntent.getBroadcast(c, 0,
            Intent(c, ActionReceiver::class.java).setAction(GONE).setData(Uri.fromParts("orca-gone", tag, null)).putExtra("group", group),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }
}
