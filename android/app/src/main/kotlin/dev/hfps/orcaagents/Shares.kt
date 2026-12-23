package dev.hfps.orcaagents

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import android.webkit.WebResourceResponse
import androidx.core.content.IntentCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.util.UUID

/**
 * What other apps shared (docs/phone.md, "Sharing into a chat"), kept in the app's own storage until the page has it in a
 * chat's draft: `shares/<id>/share.json` (`{id, at, card, text, cut, files: [{n, name, problem}], more, taken}`) and each
 * file under its number. Everything here comes from other apps: names, types and sizes are only claims, and the content
 * is read up to a limit. Nothing of it is logged.
 */
object Shares {
    /** Of one share. The size is the computer's own limit for an upload (`ChatRoutes.maxUpload`). */
    const val MAX_FILES = 20
    const val MAX_BYTES = 20 shl 20
    const val MAX_TEXT = 100_000
    private const val MAX_NAME = 120
    private const val KEPT_MS = 30L * 86_400_000
    private const val JSON = "share.json"
    /** The page reads a file here, on its own origin; the app answers and it never reaches the computer. */
    const val PATH = "/_share/"

    private fun dir(c: Context) = File(c.filesDir, "shares")

    /** Only another app's `content:` address is read: a `file:` path or this app's own provider would have it read its
     *  private files to whoever asks. */
    fun theirs(c: Context, uri: Uri) = uri.scheme == ContentResolver.SCHEME_CONTENT && uri.authority?.substringAfterLast('@')?.startsWith(c.packageName) == false

    /** The files an intent hands over. */
    fun uris(c: Context, i: Intent): List<Uri> {
        val all = runCatching {
            if (i.action == Intent.ACTION_SEND_MULTIPLE) IntentCompat.getParcelableArrayListExtra(i, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
            else listOfNotNull(IntentCompat.getParcelableExtra(i, Intent.EXTRA_STREAM, Uri::class.java))
        }.getOrDefault(emptyList())
        return all.filterNotNull().filter { theirs(c, it) }
    }

    /** The text of an intent, with its subject (a page's title) first when the text lacks it. */
    fun text(i: Intent): String {
        fun extra(k: String) = runCatching { i.getCharSequenceExtra(k)?.toString() }.getOrNull().orEmpty().trim()
        val text = extra(Intent.EXTRA_TEXT).ifEmpty {
            runCatching { i.getCharSequenceArrayListExtra(Intent.EXTRA_TEXT)?.joinToString("\n") }.getOrNull().orEmpty().trim()
        }
        val subject = extra(Intent.EXTRA_SUBJECT)
        return if (subject.isEmpty() || text.isEmpty() || subject in text) text else "$subject\n$text"
    }

    /** Copies what was shared, off the main thread, and gives it as the page reads it; null when there was nothing. */
    fun keep(c: Context, text: String, uris: List<Uri>, card: String?): JSONObject? {
        prune(c)
        if (text.isEmpty() && uris.isEmpty()) return null
        val id = UUID.randomUUID().toString()
        val d = File(dir(c), id).apply { mkdirs() }
        val files = JSONArray()
        uris.take(MAX_FILES).forEachIndexed { n, uri ->
            val problem = try {
                c.contentResolver.openInputStream(uri)!!.use { if (copy(it, File(d, "$n"))) null else "large" }
            } catch (_: Exception) { "unreadable" }
            if (problem != null) File(d, "$n").delete()
            files.put(JSONObject().put("n", n).put("name", name(c, uri)).putOpt("problem", problem))
        }
        val o = JSONObject().put("id", id).put("at", System.currentTimeMillis()).putOpt("card", card).put("text", head(text)).put("cut", text.length > MAX_TEXT)
            .put("files", files).put("more", maxOf(0, uris.size - MAX_FILES)).put("taken", MAX_FILES)
        write(d, o)
        return o
    }

    /** The first [MAX_TEXT] characters, never half of one. */
    private fun head(s: String) = if (s.length <= MAX_TEXT) s else s.take(MAX_TEXT).let { if (it.last().isHighSurrogate()) it.dropLast(1) else it }

    /** False when there is more than [MAX_BYTES]: it stops there. */
    private fun copy(from: InputStream, to: File): Boolean {
        val b = ByteArray(1 shl 16)
        var left = MAX_BYTES
        to.outputStream().use { out ->
            var r = from.read(b)
            while (r >= 0) {
                left -= r
                if (left < 0) return false
                out.write(b, 0, r)
                r = from.read(b)
            }
        }
        return true
    }

    private fun name(c: Context, uri: Uri): String {
        val said = runCatching {
            c.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull()
        return clean(said ?: uri.lastPathSegment.orEmpty(), runCatching { c.contentResolver.getType(uri) }.getOrNull())
    }

    /** A file's name as the chat shows it: one path part, nothing invisible, not too long, with an ending when its type has one. */
    fun clean(said: String, type: String?): String {
        val s = said.substringAfterLast('/').substringAfterLast('\\').filterNot { it.isISOControl() || it.category == CharCategory.FORMAT || it.category == CharCategory.LINE_SEPARATOR || it.category == CharCategory.PARAGRAPH_SEPARATOR }.trim().trim('.')
        val ext = s.substringAfterLast('.', "").takeIf { it.length in 1..10 } ?: type?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }.orEmpty()
        val base = (if (s.endsWith(".$ext")) s.dropLast(ext.length + 1) else s).take(MAX_NAME).trimEnd { it.isHighSurrogate() }.ifEmpty { "file" }
        return if (ext.isEmpty()) base else "$base.$ext"
    }

    // MARK: Until the page has it

    @Synchronized private fun write(d: File, o: JSONObject) {
        val tmp = File(d, "$JSON.tmp").apply { writeText(o.toString()) }
        tmp.renameTo(File(d, JSON))
    }

    private fun read(d: File): JSONObject? = runCatching { JSONObject(File(d, JSON).readText()) }.getOrNull()

    /** The share's folder; an id is a UUID, so it is never a path of its own. */
    private fun folder(c: Context, id: String): File? = runCatching { File(dir(c), UUID.fromString(id).toString()) }.getOrNull()

    /** All that waits, oldest first. */
    @Synchronized fun all(c: Context): List<JSONObject> = dir(c).listFiles().orEmpty().mapNotNull(::read).sortedBy { it.optLong("at") }

    /** The person chose its chat. */
    @Synchronized fun setCard(c: Context, id: String, card: String) {
        val d = folder(c, id) ?: return
        write(d, (read(d) ?: return).put("card", card))
    }

    /** The draft has [what] (`t`, the text, or a file's number), or with null all of it: the share goes with its last part. */
    @Synchronized fun done(c: Context, id: String, what: String?) {
        val d = folder(c, id) ?: return
        val o = read(d) ?: return
        val left = JSONArray()
        o.optJSONArray("files")?.let { a -> for (i in 0 until a.length()) a.getJSONObject(i).let { if (what != null && it.optString("n") != what) left.put(it) } }
        if (what == "t") o.put("text", "")
        if (what == null || left.length() == 0 && o.optString("text").isEmpty()) { d.deleteRecursively(); return }
        write(d, o.put("files", left))
        if (what != "t") what.toIntOrNull()?.let { File(d, "$it").delete() }
    }

    /** Another computer: what waited for the old one's chats goes. */
    fun forgetAll(c: Context) { dir(c).deleteRecursively() }

    /** What waited for a month goes, as drafts do, and what a stopped copy left. */
    private fun prune(c: Context) {
        val now = System.currentTimeMillis()
        for (d in dir(c).listFiles().orEmpty()) if (now - (read(d)?.optLong("at") ?: (d.lastModified() + KEPT_MS - 3_600_000)) > KEPT_MS) d.deleteRecursively()
    }

    /** The answer to the page's request for a file, or null for any other address. */
    fun serve(c: Context, server: String, url: Uri, mainFrame: Boolean): WebResourceResponse? {
        val at = url.toString().takeIf { it.startsWith(server + PATH) }?.removePrefix(server + PATH) ?: return null
        val (id, n) = at.split('/').takeIf { it.size == 2 } ?: listOf("", "")
        val f = n.toIntOrNull()?.let { File(folder(c, id) ?: return@let null, "$it") }?.takeIf { it.isFile && !mainFrame }
        val none = mapOf("Cache-Control" to "no-store")
        return if (f == null) WebResourceResponse("text/plain", "utf-8", 404, "Not Found", none, ByteArrayInputStream(ByteArray(0)))
        else WebResourceResponse("application/octet-stream", null, 200, "OK", none, f.inputStream())
    }
}
