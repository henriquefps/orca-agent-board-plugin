package dev.hfps.orcaagents

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.AttributeSet
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import androidx.core.view.inputmethod.EditorInfoCompat
import androidx.core.view.inputmethod.InputConnectionCompat
import com.getcapacitor.CapacitorWebView

/** Capacitor's WebView (its layout here names this one), whose text fields also take an image from the keyboard: Android's
 *  own WebView tells keyboards that it takes none, so their clipboard would not paste one. */
class ShellWebView(context: Context, attrs: AttributeSet) : CapacitorWebView(context, attrs) {
    /** Takes an image, on the main thread; `done` ends the permission to read it. */
    var onImage: (uri: Uri, done: () -> Unit) -> Unit = { _, done -> done() }

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        val c = super.onCreateInputConnection(outAttrs) ?: return null
        EditorInfoCompat.setContentMimeTypes(outAttrs, arrayOf("image/*"))
        @Suppress("DEPRECATION") // its replacement hands the image to the view, which here is the page
        return InputConnectionCompat.createWrapper(c, outAttrs) { info, flags, _ ->
            if (flags and InputConnectionCompat.INPUT_CONTENT_GRANT_READ_URI_PERMISSION != 0) runCatching { info.requestPermission() }
            // The keyboard calls on a thread of its own, where nothing of a WebView may be touched.
            Handler(Looper.getMainLooper()).post { onImage(info.contentUri) { info.releasePermission() } }
            true
        }
    }
}
