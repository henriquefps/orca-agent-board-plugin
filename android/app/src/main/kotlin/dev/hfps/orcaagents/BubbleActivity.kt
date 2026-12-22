package dev.hfps.orcaagents

import android.app.ActivityManager
import android.webkit.WebView

/** One conversation in a bubble: the same page over any app, in a task of its own. */
class BubbleActivity : MainActivity() {
    /** The page puts its board under a chat it opens at; here there is nothing under it. */
    override fun canGoBack(web: WebView) = web.canGoBackOrForward(-2)

    override fun onStop() {
        super.onStop()
        // A file picker opened from the chat covers this without closing the bubble.
        val picking = getSystemService(ActivityManager::class.java).appTasks.any { t -> t.taskInfo?.let { it.taskId == taskId && it.numActivities > 1 } == true }
        if (!isChangingConfigurations && !picking) Notes.bubbleClosed(this, card)
    }
}
