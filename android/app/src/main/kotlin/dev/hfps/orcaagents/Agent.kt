package dev.hfps.orcaagents

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import androidx.core.app.Person
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.createBitmap
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONObject
import java.io.File

/**
 * Who speaks in a conversation, from its message: the agent's name (`who`) and picture, a bot's own (`img`, a file the
 * computer serves; `emoji`) or its kind's mark (`agent`); and the shortcut that makes it a conversation to Android.
 */
object Agent {
    /** An adaptive icon's side, and the part of it every mask leaves visible. */
    private const val SIDE = 216
    private const val SEEN = 144
    private const val MAX_PICTURE = 1 shl 20
    private const val KEPT = 50
    /** A chat that takes messages is a direct target in Android's share sheet (res/xml/shortcuts.xml). */
    private const val SHARE = "dev.hfps.orcaagents.SHARE"

    fun person(c: Context, o: JSONObject): Person {
        val name = o.optString("who").ifEmpty { c.getString(R.string.agent) }
        return Person.Builder().setName(name).setKey("agent:$name").setIcon(IconCompat.createWithAdaptiveBitmap(picture(c, o))).build()
    }

    /** Publishes [o]'s conversation as a shortcut named [id]. Android keeps the person's choices for it by that name, so it stays. */
    fun publish(c: Context, o: JSONObject, id: String, person: Person) {
        val chat = o.optString("id")
        val s = ShortcutInfoCompat.Builder(c, id)
            .setCategories(if (o.optString("takes").isEmpty()) emptySet() else setOf(SHARE))
            .setShortLabel(o.optString("title").ifEmpty { person.name!! })
            .setIcon(person.icon).setPerson(person).setLongLived(true).setLocusId(LocusIdCompat(id))
            .setIntent(Intent(c, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.fromParts("orca-open", chat, null)).putExtra(MainActivity.HASH, MainActivity.chatHash(chat)))
            .build()
        ShortcutManagerCompat.pushDynamicShortcut(c, s)
    }

    /** Another computer: its conversations and pictures go. */
    fun forgetAll(c: Context) {
        ShortcutManagerCompat.removeLongLivedShortcuts(c, ShortcutManagerCompat.getShortcuts(c, ShortcutManagerCompat.FLAG_MATCH_DYNAMIC or ShortcutManagerCompat.FLAG_MATCH_CACHED).map { it.id })
        ShortcutManagerCompat.removeAllDynamicShortcuts(c)
        dir(c).deleteRecursively()
    }

    // MARK: Pictures

    private fun dir(c: Context) = File(c.filesDir, "avatars")

    /** The file of the bot's picture (its name is a hash of the picture's version), or null when it has none. */
    private fun file(c: Context, o: JSONObject): File? =
        o.optString("img").takeIf { it.matches(Regex("[0-9a-f]{16}\\.png")) }?.let { File(dir(c), it) }

    /** Asks the computer for the bot's picture when this phone does not have it yet. True: it has it now. */
    fun fetch(c: Context, o: JSONObject): Boolean {
        val f = file(c, o)?.takeIf { !it.exists() } ?: return false
        val png = runCatching { Computer(c).get("/avatars/${f.name}", MAX_PICTURE) }.getOrNull() ?: return false
        dir(c).mkdirs()
        dir(c).listFiles()?.sortedByDescending { it.lastModified() }?.drop(KEPT - 1)?.forEach { it.delete() }
        val tmp = File(dir(c), "${f.name}.tmp")
        tmp.writeBytes(png)
        return tmp.renameTo(f)
    }

    private fun load(f: File): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, size)
        return BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = maxOf(1, minOf(size.outWidth, size.outHeight) / SEEN) })
    }

    private fun picture(c: Context, o: JSONObject): Bitmap {
        val out = createBitmap(SIDE, SIDE)
        val canvas = Canvas(out)
        val edge = (SIDE - SEEN) / 2
        val seen = Rect(edge, edge, SIDE - edge, SIDE - edge)
        file(c, o)?.takeIf { it.exists() }?.let(::load)?.let {
            canvas.drawColor(c.getColor(R.color.agent_back))
            canvas.drawBitmap(it, null, seen, Paint(Paint.FILTER_BITMAP_FLAG))
            return out
        }
        val emoji = o.optString("emoji")
        if (emoji.isNotEmpty()) {
            canvas.drawColor(c.getColor(R.color.agent_back))
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = SEEN * 0.55f; textAlign = Paint.Align.CENTER }
            canvas.drawText(emoji, RectF(seen).centerX(), RectF(seen).centerY() - (p.ascent() + p.descent()) / 2, p)
            return out
        }
        val (back, mark) = when (o.optString("agent")) {
            "claude" -> R.color.agent_claude to R.drawable.ic_agent_claude
            "codex" -> R.color.agent_codex to R.drawable.ic_agent_codex
            else -> R.color.agent_other to R.drawable.ic_agent
        }
        canvas.drawColor(c.getColor(back))
        c.getDrawable(mark)!!.apply { bounds = Rect(seen).apply { inset(SEEN / 5, SEEN / 5) }; draw(canvas) }
        return out
    }
}
