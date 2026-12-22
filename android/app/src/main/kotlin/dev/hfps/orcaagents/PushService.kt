package dev.hfps.orcaagents

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONObject

/** Firebase's deliveries: one encrypted field, and a new address when it gives one. */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        message.data["p"]?.let { Notes.receive(this, it) }
    }

    override fun onRegistered(installationId: String) {
        val computer = Computer(this)
        // A computer that is off hears it when the app opens next (Firebase calls this again).
        if (computer.registered) runCatching { computer.update(JSONObject().put("fid", installationId)) }
    }
}
