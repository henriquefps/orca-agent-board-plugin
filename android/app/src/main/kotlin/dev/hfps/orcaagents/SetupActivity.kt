package dev.hfps.orcaagents

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/** The first run, a computer that does not answer, and Settings › About › Computer: its address, checked before it is kept. */
class SetupActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.setup)
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.setup)) { v, insets ->
            val i = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime())
            v.setPadding(i.left, i.top, i.right, i.bottom)
            insets
        }
        val address = findViewById<EditText>(R.id.address)
        if (savedInstanceState == null) address.setText(Computer(this).server)
        intent.getIntExtra(ERROR, 0).let { if (it != 0) say(it) }
        findViewById<Button>(R.id.connect).setOnClickListener { connect(address.text.toString()) }
        address.setOnEditorActionListener { _, id, _ -> (id == EditorInfo.IME_ACTION_GO).also { if (it) connect(address.text.toString()) } }
    }

    private fun say(text: Int) = findViewById<TextView>(R.id.error).run { setText(text); visibility = View.VISIBLE }

    private fun connect(typed: String) {
        val origin = Computer.origin(typed, localHttp = BuildConfig.DEBUG) ?: return say(R.string.setup_bad)
        val button = findViewById<Button>(R.id.connect)
        button.isEnabled = false
        button.setText(R.string.setup_connecting)
        findViewById<TextView>(R.id.error).visibility = View.GONE
        thread {
            val error = check(origin)
            val was = Computer(this).server
            if (error == null) Computer(this).connect(origin)
            runOnUiThread {
                button.isEnabled = true
                button.setText(R.string.setup_connect)
                if (error != null) return@runOnUiThread say(error)
                val moved = was != null && was != origin
                // A bot's window that did not find the computer comes back as that; none of another computer's bots.
                val bot = BotWindow.botOf(intent).takeIf { !moved }
                startActivity((bot?.let { BotWindow.intent(this, it, MainActivity.appHash(it)) } ?: Intent(this, MainActivity::class.java)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
                if (moved) BotWindow.closeAll(this)
            }
        }
    }

    /** Why the address can't serve the board, or null when it does (every version of the engine has `/strings.json`). */
    private fun check(origin: String): Int? = try {
        val c = URL("$origin/strings.json").openConnection() as HttpURLConnection
        c.connectTimeout = 8000
        c.readTimeout = 8000
        c.instanceFollowRedirects = false
        try {
            when (c.responseCode) {
                200 -> if (runCatching { JSONObject(c.inputStream.use { it.readBytes().decodeToString() }).has("locale") }.getOrDefault(false)) null else R.string.setup_not_board
                403 -> R.string.setup_forbidden
                in 500..599 -> R.string.setup_unreachable
                else -> R.string.setup_not_board
            }
        } finally {
            c.disconnect()
        }
    } catch (_: Exception) {
        R.string.setup_unreachable
    }

    companion object { const val ERROR = "error" }
}
