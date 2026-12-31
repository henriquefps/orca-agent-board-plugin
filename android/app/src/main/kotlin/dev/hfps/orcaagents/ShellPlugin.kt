package dev.hfps.orcaagents

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import android.util.Base64
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import com.getcapacitor.JSObject
import com.getcapacitor.PermissionState
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import com.getcapacitor.annotation.Permission
import com.getcapacitor.annotation.PermissionCallback
import com.google.android.gms.tasks.Tasks
import com.google.firebase.FirebaseApp
import com.google.firebase.installations.FirebaseInstallations
import com.google.firebase.messaging.FirebaseMessaging
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** What the pages ask of the app (web/shell.js): notifications, a new version, another computer. */
@CapacitorPlugin(name = "OrcaShell", permissions = [Permission(alias = "notifications", strings = [Manifest.permission.POST_NOTIFICATIONS])])
class ShellPlugin : Plugin() {
    private val work = Executors.newSingleThreadExecutor()
    private val computer by lazy { Computer(context) }

    /** `{on, blocked, lost, reason, pins, version, versionCode, debug}`; `pins` that the home screen takes icons, `reason` says why this build can't have notifications,
     *  `lost` that the computer no longer knows this phone. */
    @PluginMethod
    fun status(call: PluginCall) = call.resolve(state())

    private fun state(): JSObject {
        val allowed = NotificationManagerCompat.from(context).areNotificationsEnabled()
        return JSObject().put("on", computer.registered && allowed).put("lost", computer.lost)
            // Before the first question Android says "not allowed" too: only a refusal is one.
            .put("blocked", !allowed && (Build.VERSION.SDK_INT < 33 || getPermissionState("notifications") in listOf(PermissionState.DENIED, PermissionState.GRANTED)))
            .put("pins", activity !is BubbleActivity && ShortcutManagerCompat.isRequestPinShortcutSupported(context))
            .put("reason", if (hasPush()) "" else context.getString(R.string.push_no_firebase))
            .put("version", BuildConfig.VERSION_NAME).put("versionCode", BuildConfig.VERSION_CODE).put("debug", BuildConfig.DEBUG)
    }

    private fun hasPush() = FirebaseApp.getApps(context).isNotEmpty() || testFid() != null

    /** A debug build's stand-in for Firebase's address, set over adb (`DebugReceiver`). */
    private fun testFid(): String? = if (BuildConfig.DEBUG) context.getSharedPreferences("debug", 0).getString("fid", null) else null

    /** Registers the app with Firebase and gives its address there, or null when it did not answer. */
    private fun fid(): String? = testFid() ?: runCatching {
        Tasks.await(FirebaseMessaging.getInstance().register(), 20, TimeUnit.SECONDS)
        Tasks.await(FirebaseInstallations.getInstance().id, 20, TimeUnit.SECONDS)
    }.getOrNull()

    /** Firebase renews the registration by itself while notifications are on. */
    private fun keepRegistered(on: Boolean) {
        if (testFid() != null || FirebaseApp.getApps(context).isEmpty()) return
        FirebaseMessaging.getInstance().isAutoInitEnabled = on
        if (!on) FirebaseMessaging.getInstance().unregister()
    }

    /** Turns notifications on (`{prefs, live}`): Android's permission, Firebase's address, the computer's registration. */
    @PluginMethod
    fun enable(call: PluginCall) {
        if (Build.VERSION.SDK_INT >= 33 && getPermissionState("notifications") != PermissionState.GRANTED) requestPermissionForAlias("notifications", call, "allowed")
        else allowed(call)
    }

    @PermissionCallback
    private fun allowed(call: PluginCall) {
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return call.resolve(state())
        run(call) {
            val fid = (if (hasPush()) fid() else null) ?: return@run call.reject(context.getString(R.string.push_no_token))
            val a = computer.register(fid, call.getObject("prefs") ?: JSObject(), call.getBoolean("live", false)!!)
            if (a.ok) { keepRegistered(true); call.resolve(state()) } else call.reject(a.error ?: "HTTP ${a.code}")
        }
    }

    @PluginMethod
    fun disable(call: PluginCall) = run(call) {
        computer.unregister()
        keepRegistered(false)
        call.resolve(state())
    }

    /** What to notify (`{prefs, live}`), at each change and when the app opens. */
    @PluginMethod
    fun setPrefs(call: PluginCall) = run(call) {
        val live = call.getBoolean("live", false)!!
        if (live) Live.again(context) else Live.cancel(context)
        if (computer.registered) computer.update(JSONObject().put("prefs", call.getObject("prefs")).put("live", live))
        call.resolve(state())
    }

    @PluginMethod
    fun test(call: PluginCall) = run(call) {
        call.resolve(JSObject().put("ok", computer.post("/android/test", JSONObject()).body.optBoolean("ok")))
    }

    /** Android's own screen for this app's bubbles. */
    @PluginMethod
    fun bubbles(call: PluginCall) {
        activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_BUBBLE_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))
        call.resolve()
    }

    // MARK: Sharing into a chat (web/share.js)

    /** What other apps shared and no draft has yet. The main window takes it, never a bubble or a bot's. */
    @PluginMethod
    fun shares(call: PluginCall) = call.resolve(JSObject().put("shares", JSONArray(if (activity is BubbleActivity || activity is BotWindow) emptyList<JSONObject>() else Shares.all(context))))

    /** Its chat was chosen (`{id, card}`). */
    @PluginMethod
    fun shareTo(call: PluginCall) { Shares.setCard(context, call.getString("id")!!, call.getString("card")!!); call.resolve() }

    /** The draft has it, or the person took it away (`{id, what}`; all of it without `what`). */
    @PluginMethod
    fun shareDone(call: PluginCall) { Shares.done(context, call.getString("id")!!, call.getString("what")); call.resolve() }

    /** A chat the person opened (`{chat}`, as a notification describes it): a direct target in Android's share sheet. */
    @PluginMethod
    fun suggest(call: PluginCall) = run(call) {
        val o = call.getObject("chat")!!
        val id = Notes.tag(o.getString("id")!!)
        Chat.publish(context, o, id, Chat.person(context, o))
        if (Chat.fetch(context, o)) Chat.publish(context, o, id, Chat.person(context, o))
        call.resolve()
    }

    /** An icon on the home screen for a bot's app (`{bot, name}` and its picture); Android asks the person. */
    @PluginMethod
    fun pin(call: PluginCall) = run(call) { Chat.pin(context, call.data); call.resolve() }

    /** Whose window this is (`{name}` and its picture), for its card in Recents. */
    @PluginMethod
    fun window(call: PluginCall) = run(call) {
        val o = JSONObject(call.data.toString()).put("bot", call.getString("name")!!)
        Chat.fetch(context, o)
        val picture = Chat.round(context, o)
        activity.runOnUiThread { (activity as? BotWindow)?.name(call.getString("name")!!, Chat.icon(o), picture) }
        call.resolve()
    }

    /** The page's back arrow in a bot's window (`{steps}`): as the phone's Back. */
    @PluginMethod
    fun back(call: PluginCall) {
        activity.runOnUiThread { (activity as MainActivity).back(call.getInt("steps", 1)!!) }
        call.resolve()
    }

    /** Asks for another computer's address. */
    @PluginMethod
    fun changeComputer(call: PluginCall) {
        activity.startActivity(Intent(context, SetupActivity::class.java))
        call.resolve()
    }

    // MARK: An image of a chat (web/chat.js); its bytes come as base64, since nothing outside the page has the copy it shows

    /** To Downloads (`{name, type, data}`). */
    @PluginMethod
    fun saveImage(call: PluginCall) = run(call) {
        val files = context.contentResolver
        val uri = files.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, call.getString("name"))
            put(MediaStore.Downloads.MIME_TYPE, call.getString("type"))
        })!!
        try { files.openOutputStream(uri)!!.use { it.write(bytes(call)) } } catch (e: Exception) { files.delete(uri, null, null); throw e }
        call.resolve()
    }

    /** To the clipboard (`{data}`, a PNG). Only the last one copied is kept; its name is new each time, as apps keep what an address gave. */
    @PluginMethod
    fun copyImage(call: PluginCall) = run(call) {
        val dir = File(context.cacheDir, "copied").apply { deleteRecursively(); mkdirs() }
        val file = File(dir, "image-${System.currentTimeMillis()}.png").apply { writeBytes(bytes(call)) }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newUri(context.contentResolver, "image", uri))
        call.resolve()
    }

    private fun bytes(call: PluginCall) = Base64.decode(call.getString("data")!!, Base64.DEFAULT)

    /** Downloads the version the computer offers and hands it to Android, which asks before it installs. Android takes only
     *  an update signed with this app's own key; this checks that it is a newer version of this app at all. */
    @PluginMethod
    fun update(call: PluginCall) = run(call) {
        val file = File(context.cacheDir, "update/orca-agents.apk").apply { parentFile!!.mkdirs() }
        val c = URL(computer.server + "/android/orca-agents.apk").openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 10_000
            c.readTimeout = 30_000
            if (c.responseCode != 200) return@run call.reject(context.getString(R.string.update_failed))
            c.inputStream.use { i -> file.outputStream().use { i.copyTo(it) } }
        } finally {
            c.disconnect()
        }
        val info = context.packageManager.getPackageArchiveInfo(file.path, 0)
        if (info?.packageName != context.packageName || PackageInfoCompat.getLongVersionCode(info) <= BuildConfig.VERSION_CODE) {
            file.delete()
            return@run call.reject(context.getString(R.string.update_wrong))
        }
        val uri: Uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        call.resolve()
    }

    private fun run(call: PluginCall, f: () -> Unit) {
        work.execute {
            try { f() } catch (_: Exception) { call.reject(context.getString(R.string.setup_unreachable)) }
        }
    }
}
