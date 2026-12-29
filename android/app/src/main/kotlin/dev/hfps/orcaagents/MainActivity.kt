package dev.hfps.orcaagents

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.webkit.URLUtil
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import com.getcapacitor.BridgeActivity
import com.getcapacitor.BridgeWebViewClient
import com.getcapacitor.CapConfig
import org.json.JSONObject
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** The pages the computer serves, in Capacitor's WebView. Without a computer yet, the first run's screen. */
open class MainActivity : BridgeActivity() {
    private var hash = ""
    /** The card whose chat it was opened at. */
    protected val card: String get() = Uri.decode(hash).removePrefix(CHAT)
    private var loaded = false
    /** It was started for a bot's window, which opened instead. */
    private var moved = false

    override fun onCreate(savedInstanceState: Bundle?) {
        registerPlugin(ShellPlugin::class.java)
        hash = savedInstanceState?.getString(HASH) ?: hashOf(intent)
        moved = savedInstanceState == null && toBot(intent)
        super.onCreate(savedInstanceState)
    }

    override fun load() {
        if (moved) return finishAndRemoveTask()
        val server = Computer(this).server ?: return setup(null)
        config = CapConfig.Builder(this)
            .setServerUrl(server)
            .setStartPath(path(hash))
            .setAllowMixedContent(false)
            .setLoggingEnabled(false) // Capacitor's log names the address
            .create()
        super.load()
        val web = bridge.webView
        bridge.webViewClient = object : BridgeWebViewClient(bridge) {
            /** A file another app shared: the page reads it here, not from the computer. */
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
                Shares.serve(this@MainActivity, server, request.url, request.isForMainFrame) ?: super.shouldInterceptRequest(view, request)

            override fun onPageFinished(view: WebView, url: String) { super.onPageFinished(view, url); loaded = true }

            // The page itself did not come (once it has, the service worker shows it, also offline).
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) setup(R.string.setup_unreachable)
            }

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame) setup(if (response.statusCode == 403) R.string.setup_forbidden else R.string.setup_unreachable)
            }
        }
        (web as ShellWebView).onImage = ::pasted
        web.setDownloadListener { url, _, disposition, type, _ -> download(url, disposition, type) }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                // The list to share into a chat: Back cancels it, and leaves for the app that shared when nothing was under it.
                if (currentHash() == SHARE) {
                    web.evaluateJavascript("history.back()", null)
                    if (!canGoBack(web)) moveTaskToBack(true)
                    return
                }
                if (canGoBack(web)) return web.goBack()
                if (this@MainActivity !is BubbleActivity) return leave()
                // Android closes the bubble itself.
                isEnabled = false
                onBackPressedDispatcher.onBackPressed()
                isEnabled = true
            }
        })
    }

    /** An image from the keyboard, for the chat on screen (other fields take none): kept as a share is, and the page
     *  attaches it. */
    private fun pasted(uri: Uri, done: () -> Unit) {
        val on = Uri.decode(currentHash()).takeIf { it.startsWith(CHAT) }?.removePrefix(CHAT)
        if (on == null || !Shares.theirs(this, uri)) return done()
        thread {
            val kept = runCatching { Shares.keep(applicationContext, "", listOf(uri), on) }.getOrNull()
            done()
            if (kept != null) runOnUiThread { bridge?.webView?.evaluateJavascript("dispatchEvent(new CustomEvent('orca-paste', { detail: $kept }))", null) }
        }
    }

    protected open fun canGoBack(web: WebView) = web.canGoBack()

    /** Back with no step left in the page. */
    protected open fun leave() { moveTaskToBack(true) }

    /** The page's own back arrow in a window with nothing under its first screen: [steps] back, or out. */
    fun back(steps: Int) {
        val web = bridge?.webView ?: return
        if (web.canGoBackOrForward(-steps)) web.goBackOrForward(-steps) else leave()
    }

    /** What the page is asked for to open at [hash]. */
    protected open fun path(hash: String) = "/$hash"

    /** An icon pinned before bots had windows of their own opens this activity: it goes to the bot's, and so does the icon from now on. */
    private fun toBot(i: Intent): Boolean {
        val bot = BotActivity.botOf(i)?.takeIf { this !is BotActivity } ?: return false
        val open = BotActivity.intent(this, bot)
        getSystemService(ShortcutManager::class.java).updateShortcuts(listOf(ShortcutInfo.Builder(this, "app:$bot").setIntent(open).build()))
        startActivity(open)
        return true
    }

    private fun setup(error: Int?) {
        startActivity(Intent(this, SetupActivity::class.java).setData(intent.data?.takeIf { this is BotActivity }).apply { error?.let { putExtra(SetupActivity.ERROR, it) } })
        finish()
    }

    /** A file the chat cites, to Downloads, with Android's own progress and "open" notification. */
    private fun download(url: String, disposition: String?, type: String?) {
        if (!URLUtil.isNetworkUrl(url)) return
        // `guessFileName` does not know `filename*`, which the engine always sends beside `filename`.
        val name = disposition?.substringAfter("filename*=UTF-8''", "")?.substringBefore(';')?.let(Uri::decode)?.replace('/', '_')?.ifEmpty { null }
            ?: URLUtil.guessFileName(url, disposition, type)
        val r = DownloadManager.Request(Uri.parse(url)).setTitle(name).setMimeType(type)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
        getSystemService(DownloadManager::class.java).enqueue(r)
        Toast.makeText(this, getString(R.string.downloading, name), Toast.LENGTH_SHORT).show()
    }

    /** A tapped notification while the app is open: the page goes there as its own links do. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (toBot(intent)) return
        val to = hashOf(intent)
        if (intent === getIntent() || to.isEmpty()) return // the one that started it: `load` took it
        setIntent(intent)
        // Android made this screen again (the theme changed meanwhile) and its page is not there yet to be told.
        if (!loaded) return bridge?.webView?.loadUrl("${Computer(this).server}${path(to)}") ?: Unit
        val h = JSONObject.quote(to)
        bridge?.webView?.evaluateJavascript("if (location.hash === $h) dispatchEvent(new HashChangeEvent('hashchange')); else location.hash = $h", null)
    }

    /** Where the page should go; the launcher may start this activity, and so may any app: only a place in the page. */
    protected fun hashOf(i: Intent) = i.getStringExtra(HASH)?.takeIf { it.startsWith("#") }.orEmpty()

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(HASH, currentHash())
    }

    private fun currentHash(): String = bridge?.webView?.url?.substringAfter('#', "").orEmpty().let { if (it.isEmpty()) "" else "#$it" }

    override fun onResume() { super.onResume(); front += this }
    override fun onPause() { front -= this; super.onPause() }

    companion object {
        const val HASH = "hash"
        private const val CHAT = "#chat="
        /** The page takes what was shared (web/share.js). */
        const val SHARE = "#share"
        /** The app and the open bubble may both be in front. */
        private val front = CopyOnWriteArraySet<MainActivity>()

        /** `#chat=<card id>`, as the pages write it. */
        fun chatHash(card: String) = CHAT + Uri.encode(card, "!'()*")
        /** `#app=<bot>`, a bot's app, likewise. */
        fun appHash(bot: String) = "#app=" + Uri.encode(bot, "!'()*")

        /** Opens [hash] of the card [id]: a bot's app (`app:<bot>`) in its window, the rest in the app's. */
        fun opens(c: Context, id: String, hash: String): Intent =
            if (id.startsWith("app:")) BotActivity.intent(c, id.removePrefix("app:"), hash)
            else Intent(c, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts("orca-open", id, null)).putExtra(HASH, hash)

        /** What is in front on that card's chat, the app or its bubble, or null. Called off the main thread. */
        fun showing(card: String): MainActivity? {
            if (front.isEmpty()) return null
            var on: MainActivity? = null
            val got = CountDownLatch(1)
            Handler(Looper.getMainLooper()).post { on = front.firstOrNull { Uri.decode(it.currentHash()) == CHAT + card }; got.countDown() }
            return if (got.await(1, TimeUnit.SECONDS)) on else null
        }
    }
}
