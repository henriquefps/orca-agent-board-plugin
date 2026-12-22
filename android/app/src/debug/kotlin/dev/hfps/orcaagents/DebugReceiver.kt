package dev.hfps.orcaagents

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.edit
import kotlin.concurrent.thread

/** Debug builds only, and only for adb (its caller needs DUMP): a stand-in for Firebase, so the check on the emulator
 *  (`android/scripts/demo.mjs`) works without a Firebase project. `fid`: this phone's address; `p`: a message. */
class DebugReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        intent.getStringExtra("fid")?.let { f -> context.getSharedPreferences("debug", 0).edit(commit = true) { putString("fid", f) } }
        val p = intent.getStringExtra("p") ?: return
        val done = goAsync()
        thread { try { Notes.receive(context, p) } finally { done.finish() } }
    }
}
