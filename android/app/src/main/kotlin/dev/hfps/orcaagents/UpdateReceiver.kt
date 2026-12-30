package dev.hfps.orcaagents

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** This app was just updated. */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) BotWindow.updated(context)
    }
}
