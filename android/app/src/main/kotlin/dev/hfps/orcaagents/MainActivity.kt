package dev.hfps.orcaagents

import android.app.DownloadManager
import android.content.Intent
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
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** The pages the computer serves, in Capacitor's WebView. Without a computer yet, the first run's screen. */
class MainActivity : BridgeActivity() {
    private var hash = ""
    private var loaded = false

    override fun onCreate(savedInstanceState: Bundle?) {
        registerPlugin(ShellPlugin::class.java)
        hash = savedInstanceState?.getString(HASH) ?: hashOf(intent)
        super.onCreate(savedInstanceState)
    }

    override fun load() {
        val server = Computer(this).server ?: return setup(null)
        config = CapConfig.Builder(this)
            .setServerUrl(server)
            .setStartPath(if (hash.isEmpty()) null else "/$hash")
            .setAllowMixedContent(false)
            .setLoggingEnabled(false) // Capacitor's log names the address
            .create()
        super.load()
        val web = bridge.webView
        bridge.webViewClient = object : BridgeWebViewClient(bridge) {
            override fun onPageFinished(view: WebView, url: String) { super.onPageFinished(view, url); loaded = true }

            // The page itself did not come (once it has, the service worker shows it, also offline).
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) setup(R.string.setup_unreachable)
            }

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame) setup(if (response.statusCode == 403) R.string.setup_forbidden else R.string.setup_unreachable)
            }
        }
        web.setDownloadListener { url, _, disposition, type, _ -> download(url, disposition, type) }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() { if (web.canGoBack()) web.goBack() else moveTaskToBack(true) }
        })
    }

    private fun setup(error: Int?) {
        startActivity(Intent(this, SetupActivity::class.java).apply { error?.let { putExtra(SetupActivity.ERROR, it) } })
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
        val to = hashOf(intent)
        if (intent === getIntent() || to.isEmpty()) return // the one that started it: `load` took it
        setIntent(intent)
        // Android made this screen again (the theme changed meanwhile) and its page is not there yet to be told.
        if (!loaded) return bridge?.webView?.loadUrl("${Computer(this).server}/$to") ?: Unit
        val h = JSONObject.quote(to)
        bridge?.webView?.evaluateJavascript("if (location.hash === $h) dispatchEvent(new HashChangeEvent('hashchange')); else location.hash = $h", null)
    }

    /** Where the page should go; the launcher may start this activity, and so may any app: only a place in the page. */
    private fun hashOf(i: Intent) = i.getStringExtra(HASH)?.takeIf { it.startsWith("#") }.orEmpty()

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(HASH, currentHash())
    }

    private fun currentHash(): String = bridge?.webView?.url?.substringAfter('#', "").orEmpty().let { if (it.isEmpty()) "" else "#$it" }

    override fun onResume() { super.onResume(); shown = this }
    override fun onPause() { if (shown === this) shown = null; super.onPause() }

    companion object {
        const val HASH = "hash"
        @Volatile private var shown: MainActivity? = null

        /** `#chat=<card id>`, as the pages write it. */
        fun chatHash(card: String) = "#chat=" + Uri.encode(card, "!'()*")

        /** The app is in front on that card's chat: no notification for it. Called off the main thread. */
        fun shows(card: String): Boolean {
            val a = shown ?: return false
            var hash = ""
            val got = CountDownLatch(1)
            Handler(Looper.getMainLooper()).post { hash = a.currentHash(); got.countDown() }
            return got.await(1, TimeUnit.SECONDS) && Uri.decode(hash) == "#chat=$card"
        }
    }
}
