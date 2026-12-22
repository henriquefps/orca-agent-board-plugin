package dev.hfps.orcaagents

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.security.keystore.KeyProtection
import androidx.core.content.edit
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PublicKey
import java.security.SecureRandom
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * The computer that serves the app: its address, and this phone's registration for notifications there. Two keys live in
 * the Android Keystore and never leave it: the one messages are encrypted for, and the secret the computer gave, which
 * signs every request. Nothing here is logged.
 */
class Computer(context: Context) {
    private val app = context.applicationContext
    private val store: SharedPreferences = app.getSharedPreferences("computer", Context.MODE_PRIVATE)
    private val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    /** Its origin (`https://computer.tailnet.ts.net:8445`), or null before the first run ends. */
    val server: String? get() = store.getString("server", null)

    /** Another computer: the registration stays with the old one, so it goes first. */
    fun connect(origin: String) {
        if (origin != server) {
            unregister()
            Notes.forgetAll(app)
        }
        store.edit { putString("server", origin) }
    }

    // MARK: Requests

    class Answer(val code: Int, val body: JSONObject) {
        val ok get() = code == 200
        val error: String? get() = body.optString("error").ifEmpty { null }
    }

    /** A POST to the computer, signed with this phone's secret (all but the registration). Throws when it is not reached. */
    fun post(path: String, body: JSONObject, signed: Boolean = true): Answer {
        val origin = server ?: throw IOException("no computer")
        val data = body.toString().toByteArray()
        val c = URL(origin + path).openConnection() as HttpURLConnection
        try {
            c.requestMethod = "POST"
            c.connectTimeout = CONNECT_MS
            c.readTimeout = READ_MS
            c.instanceFollowRedirects = false
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json")
            c.setRequestProperty("Origin", origin)
            if (signed) {
                val time = System.currentTimeMillis().toString()
                val mac = Mac.getInstance("HmacSHA256").apply { init(keys.getKey(SECRET, null) ?: throw IOException("not registered")) }
                c.setRequestProperty("X-Orca-Device", store.getString("device", ""))
                c.setRequestProperty("X-Orca-Time", time)
                c.setRequestProperty("X-Orca-Signature", PushCrypto.encode(mac.doFinal(signedOver(path, time, data))))
            }
            c.outputStream.use { it.write(data) }
            val code = c.responseCode
            val text = (if (code < 400) c.inputStream else c.errorStream)?.use { it.readBytes().decodeToString() }.orEmpty()
            val a = Answer(code, runCatching { JSONObject(text) }.getOrDefault(JSONObject()))
            // The computer's own refusal has words (Tailscale's and another account's have none): it no longer knows this phone.
            if (signed && code == 403 && a.error != null) { forget(); store.edit { putBoolean("lost", true) } }
            return a
        } finally {
            c.disconnect()
        }
    }

    /** A small file of the computer's, or null when it has none or it is larger than [max]. */
    fun get(path: String, max: Int): ByteArray? {
        val c = URL((server ?: return null) + path).openConnection() as HttpURLConnection
        try {
            c.connectTimeout = CONNECT_MS
            c.readTimeout = READ_MS
            c.instanceFollowRedirects = false
            return if (c.responseCode == 200 && c.contentLength in 1..max) c.inputStream.use { it.readBytes() } else null
        } finally {
            c.disconnect()
        }
    }

    // MARK: Notifications

    val registered: Boolean get() = store.contains("device")

    /** The computer lost its list of phones while this one had notifications on; until they are on again or turned off. */
    val lost: Boolean get() = store.getBoolean("lost", false)

    /** Registers this phone: Firebase's address for it ([fid], its installation ID) and the key its messages are encrypted for. */
    fun register(fid: String, prefs: JSONObject, live: Boolean): Answer {
        val auth = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val public = newPushKey()
        val a = post("/android/register", JSONObject().put("fid", fid).put("p256dh", PushCrypto.encode(public)).put("auth", PushCrypto.encode(auth)).put("prefs", prefs).put("live", live), signed = false)
        if (!a.ok) return a
        val secret = PushCrypto.decode(a.body.getString("secret"))
        keys.setEntry(SECRET, KeyStore.SecretKeyEntry(SecretKeySpec(secret, "HmacSHA256")), KeyProtection.Builder(KeyProperties.PURPOSE_SIGN).build())
        secret.fill(0)
        store.edit { remove("lost"); putString("device", a.body.getString("device")); putString("auth", PushCrypto.encode(auth)); putString("public", PushCrypto.encode(public)) }
        return a
    }

    /** What changed since: the prefs, the live notification's switch, Firebase's address. */
    fun update(body: JSONObject): Answer = post("/android/update", body)

    fun unregister() {
        if (!registered) return store.edit { remove("lost") }
        runCatching { post("/android/unregister", JSONObject()) } // a computer that is off drops it when Firebase does
        forget()
    }

    private fun forget() {
        store.edit { remove("device"); remove("auth"); remove("public"); remove("lost") }
        Live.cancel(app)
        for (k in listOf(SECRET, PUSH)) runCatching { keys.deleteEntry(k) }
    }

    /** A message from Firebase as the computer wrote it, or null when it is not for this registration. */
    fun open(sealed: String): JSONObject? = runCatching {
        val public = PushCrypto.decode(store.getString("public", null)!!)
        val auth = PushCrypto.decode(store.getString("auth", null)!!)
        JSONObject(PushCrypto.decrypt(PushCrypto.decode(sealed), public, auth, ::agree).decodeToString())
    }.getOrNull()

    private fun agree(sender: PublicKey): ByteArray = KeyAgreement.getInstance("ECDH", "AndroidKeyStore").run {
        init(keys.getKey(PUSH, null))
        doPhase(sender, true)
        generateSecret()
    }

    private fun newPushKey(): ByteArray {
        val g = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
        g.initialize(KeyGenParameterSpec.Builder(PUSH, KeyProperties.PURPOSE_AGREE_KEY).setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1")).build())
        return PushCrypto.raw(g.generateKeyPair().public as ECPublicKey)
    }

    companion object {
        private const val PUSH = "push"
        private const val SECRET = "secret"
        /** Together under the time Android gives a notification's button. */
        const val CONNECT_MS = 3000
        const val READ_MS = 4500

        /** As the engine checks it (`AndroidCenter.signed`). */
        fun signedOver(path: String, time: String, body: ByteArray): ByteArray = "$path\n$time\n".toByteArray() + body

        /** The origin in what the person typed (https added when missing), or null. `localHttp`: a debug build's http://localhost. */
        fun origin(typed: String, localHttp: Boolean): String? {
            val s = typed.trim().let { if (it.contains("://")) it else "https://$it" }
            val u = runCatching { URI(s) }.getOrNull() ?: return null
            val host = u.host?.lowercase() ?: return null
            if (u.userInfo != null || !(u.scheme.equals("https", true) || localHttp && u.scheme.equals("http", true) && host == "localhost")) return null
            return "${u.scheme.lowercase()}://$host" + if (u.port > 0 && u.port != 443) ":${u.port}" else ""
        }
    }
}
