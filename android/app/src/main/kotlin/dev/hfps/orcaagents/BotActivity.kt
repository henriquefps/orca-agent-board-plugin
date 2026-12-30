package dev.hfps.orcaagents

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * What a bot's icon on the home screen and its notifications name. Icons pinned once keep that name for ever, and the
 * window's own changes with the bot's picture (`BotWindow`), so this starts the window and ends unseen. A card that 1.0.27,
 * whose windows had this name, left in Recents comes here too.
 */
class BotActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        BotWindow.botOf(intent)?.let { BotWindow.open(this, it, savedInstanceState?.getString(MainActivity.HASH) ?: intent.getStringExtra(MainActivity.HASH)) }
        finishAndRemoveTask()
    }

    companion object {
        fun intent(c: Context, bot: String, hash: String = MainActivity.appHash(bot)): Intent =
            Intent(c, BotActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts(BotWindow.SCHEME, bot, null)).putExtra(MainActivity.HASH, hash)
    }
}
