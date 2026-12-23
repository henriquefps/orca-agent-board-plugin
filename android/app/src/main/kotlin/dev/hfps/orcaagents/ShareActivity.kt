package dev.hfps.orcaagents

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.pm.ShortcutManagerCompat
import kotlin.concurrent.thread

/**
 * Where Android's share sheet lands: copies what was shared while the other app's permission to read it lasts (as long as
 * this is open), then opens the page, which puts it in a chat's draft. Seen only when the copy takes a while (a photo that
 * comes from the cloud); Back leaves it, and nothing is shared.
 */
class ShareActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Computer(this).server == null) {
            startActivity(Intent(this, SetupActivity::class.java).putExtra(SetupActivity.ERROR, R.string.share_no_computer).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return finish()
        }
        val i = intent
        val uris = Shares.uris(this, i)
        val card = i.getStringExtra(ShortcutManagerCompat.EXTRA_SHORTCUT_ID)?.let(Notes::cardOf)
        setContentView(R.layout.share)
        val late = Runnable { findViewById<View>(R.id.share).visibility = View.VISIBLE }
        Handler(Looper.getMainLooper()).postDelayed(late, SEEN_MS)
        val app = applicationContext
        thread {
            val kept = runCatching { Shares.keep(app, Shares.text(i), uris, card) }.getOrNull()
            runOnUiThread {
                if (isFinishing || isDestroyed) { kept?.let { Shares.done(app, it.getString("id"), null) }; return@runOnUiThread }
                if (kept != null) startActivity(Intent(this, MainActivity::class.java).putExtra(MainActivity.HASH, MainActivity.SHARE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                else Toast.makeText(app, R.string.share_nothing, Toast.LENGTH_LONG).show()
                finish()
            }
        }
    }

    private companion object { const val SEEN_MS = 400L }
}
