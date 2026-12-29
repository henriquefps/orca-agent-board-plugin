package dev.hfps.orcaagents

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri

/** A bot's app in a window of its own: the same page in a task per bot, which the bot in the intent's data tells apart. */
class BotActivity : MainActivity() {
    private val bot: String get() = botOf(intent).orEmpty()

    /** The page puts the bot's app under whatever it opens at (web/app.js), so Back ends there and not at the list of agents. */
    override fun path(hash: String) = "/?bot=${Uri.encode(bot)}$hash"

    /** Its icon on an open window only brings it back, as it was left. */
    override fun onNewIntent(intent: Intent) { if (hashOf(intent) != appHash(bot)) super.onNewIntent(intent) }

    /** To the home screen, whatever window was under this one. */
    override fun leave() = startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    /** Its card in Recents. */
    @Suppress("DEPRECATION") // the builder that replaced it takes no picture made at run time
    fun name(name: String, picture: Bitmap) = setTaskDescription(ActivityManager.TaskDescription(name, picture))

    companion object {
        private const val SCHEME = "orca-app"

        fun intent(c: Context, bot: String, hash: String = appHash(bot)): Intent =
            Intent(c, BotActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts(SCHEME, bot, null)).putExtra(HASH, hash)

        /** The bot an intent opens, or null. */
        fun botOf(i: Intent): String? = i.data?.takeIf { it.scheme == SCHEME }?.schemeSpecificPart

        /** Another computer: the windows of the old one's bots go. */
        fun closeAll(c: Context) = c.getSystemService(ActivityManager::class.java).appTasks
            .filter { it.taskInfo?.baseIntent?.let(::botOf) != null }.forEach { it.finishAndRemoveTask() }
    }
}
