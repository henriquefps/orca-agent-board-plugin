package dev.hfps.orcaagents

import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import androidx.core.content.edit
import java.security.MessageDigest

/**
 * A bot's app in a window of its own: the same page in a task per bot, which the bot in the intent's data tells apart.
 * One UI's Recents draws only the icon of the component a task was started with, so the build gives this one more names
 * (scripts/icons.mjs), `BotWindow_<bot>_<picture>`, each with that bot's picture. A bot without one opens as `BotWindow`.
 */
class BotWindow : MainActivity() {
    private val bot: String get() = botOf(intent).orEmpty()

    /** The page puts the bot's app under whatever it opens at (web/app.js), so Back ends there and not at the list of agents. */
    override fun path(hash: String) = "/?bot=${Uri.encode(bot)}$hash"

    /** Its icon on an open window only brings it back, as it was left. */
    override fun onNewIntent(intent: Intent) { if (hashOf(intent) != appHash(bot)) super.onNewIntent(intent) }

    /** To the home screen, whatever window was under this one. */
    override fun leave() = startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    /** Its card in Recents. [icon] is the picture's (`Chat.icon`): the window's own icon, when it is that one, is better than
     *  [picture], which Pixel's launcher draws smaller, on a disc. */
    @Suppress("DEPRECATION") // the builder that replaced it takes no picture made at run time
    fun name(name: String, icon: String?, picture: Bitmap) {
        // The page may not know the picture yet: then the next tap must not take the window for a wrong one.
        if (icon != null) pictures(this).edit { putString(bot, icon) }
        val own = componentName.className
        val shows = if (icon == null) own != BotWindow::class.java.name else own == named(bot) + icon
        setTaskDescription(if (shows) ActivityManager.TaskDescription(name) else ActivityManager.TaskDescription(name, picture))
    }

    companion object {
        const val SCHEME = "orca-app"

        /** The picture each bot had when its window last opened (`Chat.icon`): this build's may be an older one. */
        private fun pictures(c: Context) = c.getSharedPreferences("bots", Context.MODE_PRIVATE)

        private fun named(bot: String) = BotWindow::class.java.name + "_" +
            MessageDigest.getInstance("SHA-256").digest(bot.toByteArray()).take(8).joinToString("") { "%02x".format(it) } + "_"

        /** The window's name with [bot]'s icon, or the plain one. */
        private fun component(c: Context, bot: String): ComponentName {
            val name = named(bot)
            val now = pictures(c).getString(bot, null)
            return ComponentName(c, names(c).firstOrNull { if (now == null) it.startsWith(name) else it == name + now } ?: BotWindow::class.java.name)
        }

        private fun names(c: Context) = c.packageManager.getPackageInfo(c.packageName, PackageManager.GET_ACTIVITIES).activities.orEmpty().map { it.name }

        fun intent(c: Context, bot: String, hash: String?): Intent =
            BotActivity.intent(c, bot).setComponent(component(c, bot)).putExtra(HASH, hash)

        /** Opens [bot]'s window or brings it back. One with another icon (an older version's, an older picture) goes first:
         *  Android would bring it back for any of the names. */
        fun open(from: Activity, bot: String, hash: String?) {
            val i = intent(from, bot, hash)
            tasks(from).filter { t ->
                t.taskInfo!!.let { it.taskId != from.taskId && botOf(it.baseIntent) == bot && it.startedAs != i.component }
            }.forEach { it.finishAndRemoveTask() }
            from.startActivity(i)
        }

        /** The bot an intent opens, or null. */
        fun botOf(i: Intent): String? = i.data?.takeIf { it.scheme == SCHEME }?.schemeSpecificPart

        private fun tasks(c: Context) = c.getSystemService(ActivityManager::class.java).appTasks
            .filter { it.taskInfo?.baseIntent?.let(::botOf) != null }

        private val ActivityManager.RecentTaskInfo.startedAs get() = origActivity ?: baseIntent.component

        /** After an update this build's pictures are the news. Android keeps the card of a window whose name is gone, and a tap on
         *  it does nothing: it goes. */
        fun updated(c: Context) {
            pictures(c).edit { clear() }
            val names = names(c)
            tasks(c).filter { it.taskInfo!!.startedAs?.className !in names }.forEach { it.finishAndRemoveTask() }
        }

        /** Another computer: the windows of the old one's bots go. */
        fun closeAll(c: Context) {
            tasks(c).forEach { it.finishAndRemoveTask() }
            pictures(c).edit { clear() }
        }
    }
}
