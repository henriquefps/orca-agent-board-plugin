package dev.hfps.orcaagents

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.Typeface
import androidx.core.app.Person
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.createBitmap
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONObject
import java.io.File

/**
 * A chat as Android's conversation, from its message: its title, its one picture and its shortcut. The picture tells
 * the project: a bot's own (`img`, a file the computer serves; `mascot`, one of the app's own on the colour `tile`; `emoji`), else the first letters of the project (or of a
 * bot without a picture) on a colour of its own; a neutral one for a chat of no project (`floating`).
 */
object Chat {
    /** An adaptive icon's side, and the part of it every mask leaves visible. */
    private const val SIDE = 216
    private const val SEEN = 144
    private const val MAX_PICTURE = 1 shl 20
    private const val KEPT = 50
    /** A chat that takes messages is a direct target in Android's share sheet (res/xml/shortcuts.xml). */
    private const val SHARE = "dev.hfps.orcaagents.SHARE"

    fun person(c: Context, o: JSONObject): Person {
        val name = o.optString("title").ifEmpty { c.getString(R.string.app_name) }
        return Person.Builder().setName(name).setKey("chat:${o.optString("id")}").setIcon(IconCompat.createWithAdaptiveBitmap(picture(c, o))).build()
    }

    /** Publishes [o]'s conversation as a shortcut named [id]. Android keeps the person's choices for it by that name, so it stays. */
    fun publish(c: Context, o: JSONObject, id: String, person: Person) {
        val chat = o.optString("id")
        val s = ShortcutInfoCompat.Builder(c, id)
            .setCategories(if (o.optBoolean("takes")) setOf(SHARE) else emptySet())
            .setShortLabel(person.name!!)
            .setIcon(person.icon).setPerson(person).setLongLived(true).setLocusId(LocusIdCompat(id))
            .setIntent(MainActivity.opens(c, chat, MainActivity.chatHash(chat)))
            .build()
        ShortcutManagerCompat.pushDynamicShortcut(c, s)
    }

    /** Asks Android for an icon on the home screen that opens a bot's app: `{bot, name}` and its picture as a note has it. */
    fun pin(c: Context, o: JSONObject): Boolean {
        fetch(c, o)
        val bot = o.getString("bot")
        val name = o.optString("name").ifEmpty { c.getString(R.string.app_name) }
        val s = ShortcutInfoCompat.Builder(c, "app:$bot").setShortLabel(name)
            .setIcon(IconCompat.createWithAdaptiveBitmap(picture(c, JSONObject(o.toString()).put("bot", name))))
            .setIntent(BotActivity.intent(c, bot))
            .build()
        return ShortcutManagerCompat.requestPinShortcut(c, s, null)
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

    /** One of the pictures in assets/mascots, or null: an id newer than this app. */
    private fun mascot(c: Context, name: String): Bitmap? = name.takeIf { it.matches(Regex("[A-Z0-9]+(-rim)?")) }
        ?.let { runCatching { c.assets.open("mascots/$it.webp").use(BitmapFactory::decodeStream) }.getOrNull() }

    /** Android masks it (a circle, One UI's rounded square) and scales it down to 24 dp in a project's summary. */
    fun picture(c: Context, o: JSONObject): Bitmap {
        val out = createBitmap(SIDE, SIDE)
        val canvas = Canvas(out)
        val edge = (SIDE - SEEN) / 2
        val seen = Rect(edge, edge, SIDE - edge, SIDE - edge)
        file(c, o)?.takeIf { it.exists() }?.let(::load)?.let {
            canvas.drawColor(c.getColor(R.color.picture_back))
            canvas.drawBitmap(it, null, seen, Paint(Paint.FILTER_BITMAP_FLAG))
            return out
        }
        mascot(c, o.optString("mascot"))?.let { face ->
            canvas.drawColor(runCatching { Color.parseColor(o.optString("tile")) }.getOrDefault(c.getColor(R.color.picture_back)))
            val smooth = Paint(Paint.FILTER_BITMAP_FLAG)
            if (o.optBoolean("rim")) mascot(c, "${o.optString("mascot")}-rim")?.let { canvas.drawBitmap(it, null, seen, smooth) }
            canvas.drawBitmap(face, null, seen, smooth)
            return out
        }
        val emoji = o.optString("emoji")
        if (emoji.isNotEmpty()) {
            canvas.drawColor(c.getColor(R.color.picture_back))
            write(canvas, emoji, Paint(Paint.ANTI_ALIAS_FLAG))
            return out
        }
        val bot = o.optString("bot")
        val letters = if (o.optBoolean("floating")) "" else letters(bot.ifEmpty { o.optString("project") })
        if (letters.isEmpty()) {
            canvas.drawColor(c.getColor(R.color.picture_none))
            c.getDrawable(R.drawable.ic_chat)!!.apply { bounds = Rect(seen).apply { inset(SEEN / 5, SEEN / 5) }; draw(canvas) }
            return out
        }
        canvas.drawColor(color(c, bot.ifEmpty { o.optString("group") }))
        write(canvas, letters, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; typeface = Typeface.DEFAULT_BOLD })
        return out
    }

    /** The picture's name among the build's icons (scripts/icons.mjs), "" for an emoji, null when the page has none to say. */
    fun icon(o: JSONObject): String? = when {
        o.optString("img").isNotEmpty() -> o.getString("img").removeSuffix(".png")
        o.optString("mascot").isNotEmpty() -> "${o.getString("mascot")}_${o.optString("tile").drop(1)}".lowercase()
        o.optString("emoji").isNotEmpty() -> ""
        else -> null
    }

    /** The part every mask shows, in a circle: Recents draws a picture as it comes. */
    fun round(c: Context, o: JSONObject): Bitmap {
        val out = createBitmap(SEEN, SEEN)
        val edge = -(SIDE - SEEN) / 2f
        Canvas(out).apply {
            clipPath(Path().apply { addCircle(SEEN / 2f, SEEN / 2f, SEEN / 2f, Path.Direction.CW) })
            drawBitmap(picture(c, o), edge, edge, null)
        }
        return out
    }

    /** [s] in the middle, as large as the part every mask shows allows. */
    private fun write(canvas: Canvas, s: String, p: Paint) {
        p.textAlign = Paint.Align.CENTER
        p.textSize = SEEN * 0.48f
        p.textSize *= minOf(1f, SEEN * 0.68f / p.measureText(s))
        canvas.drawText(s, SIDE / 2f, SIDE / 2f - (p.ascent() + p.descent()) / 2, p)
    }

    /** The first two letters: many names share the first one, or the initials of their words. */
    private fun letters(name: String): String {
        val two = name.codePoints().filter(Character::isLetterOrDigit).limit(2).toArray()
        return String(two, 0, two.size).lowercase().replaceFirstChar { it.titlecase() }
    }

    /** The colour of the project (or bot) [key]: from the key alone, so it is the same on every phone and after a reinstall. */
    private fun color(c: Context, key: String): Int {
        val all = c.resources.getIntArray(R.array.picture_colors)
        return all[key.hashCode().mod(all.size)]
    }
}
