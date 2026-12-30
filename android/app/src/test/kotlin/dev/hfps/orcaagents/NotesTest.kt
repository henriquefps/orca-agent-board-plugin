package dev.hfps.orcaagents

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.createBitmap
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

/** Each notification as Android gets it, from the computer's message. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [31, 36], qualifiers = "w411dp-h914dp-420dpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE) // real pixels, for the pictures
class NotesTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val m: NotificationManager get() = c.getSystemService(NotificationManager::class.java)
    private var at = 1_000L

    @Before fun allowed() = shadowOf(m).setNotificationsEnabled(true)

    private fun note(card: String = "Mac|shop|s1", project: String = "Storefront", vararg more: Pair<String, Any>): JSONObject =
        JSONObject().put("id", card).put("title", "Fix the build").put("kind", "needsYou").put("body", "needs you · Storefront · Mac\nMay I open it?")
            .put("note", "n-$card").put("project", project).put("group", project.lowercase())
            .put("chat", true).put("at", at++).put("actions", org.json.JSONArray(listOf("reply", "goAhead"))).apply { for ((k, v) in more) put(k, v) }

    private fun shown(tag: String): Notification? = m.activeNotifications.firstOrNull { it.tag == tag }?.notification
    private fun Notification.labels() = (actions ?: emptyArray()).map { it.title.toString() }
    private fun Notification.style() = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(this)

    /** Android's share sheet offers a chat only when it takes messages (res/xml/shortcuts.xml names the category). */
    @Test fun onlyAChatThatTakesMessagesIsAShareTarget() {
        Notes.post(c, note(card = "a", more = arrayOf("takes" to true)))
        Notes.post(c, note(card = "b"))
        val by = ShortcutManagerCompat.getDynamicShortcuts(c).associate { it.id to it.categories.orEmpty() }
        assertEquals(mapOf("card:a" to setOf("dev.hfps.orcaagents.SHARE"), "card:b" to emptySet()), by)
    }

    /** The icon of a bot's app on the home screen: its name, and the address the page takes to that app. */
    @Test fun aPinnedAppOpensAtItsBot() {
        shadowOf(c.getSystemService(ShortcutManager::class.java)).setIsRequestPinShortcutSupported(true)
        assertTrue(Chat.pin(c, JSONObject().put("bot", "Local|folder:scout").put("name", "Flat Scout").put("emoji", "🔑")))
        val s = c.getSystemService(ShortcutManager::class.java).pinnedShortcuts.single()
        assertEquals("Flat Scout", s.shortLabel)
        assertEquals("#app=Local%7Cfolder%3Ascout", s.intent!!.getStringExtra(MainActivity.HASH))
        assertEquals(BotActivity::class.java.name, s.intent!!.component!!.className)
    }

    /** A bot's app opens in its window, the one its icon opens; a chat in the app's. */
    @Test fun aBotsNoteOpensItsWindow() {
        Notes.post(c, note(card = "app:Mac|scout", more = arrayOf("chat" to false)))
        Notes.post(c, note(card = "a"))
        val bot = shadowOf(shown("card:app:Mac|scout")!!.contentIntent).savedIntent
        assertEquals(BotActivity::class.java.name, bot.component!!.className)
        assertEquals("#chat=app%3AMac%7Cscout", bot.getStringExtra(MainActivity.HASH))
        assertEquals("the same task", BotActivity.intent(c, "Mac|scout").data, bot.data)
        assertEquals(MainActivity::class.java.name, shadowOf(shown("card:a")!!.contentIntent).savedIntent.component!!.className)
    }

    /** The icon on the home screen starts the window with the bot's picture: as this build has it, else the plain one. */
    @Test fun aBotsWindowStartsWithItsPicture() {
        // As scripts/icons.mjs names it: the bot's SHA-256, its picture.
        val drawn = "dev.hfps.orcaagents.BotWindow_f04e7eeec25d7522_a1_1f2126"
        shadowOf(c.packageManager).addActivityIfNotPresent(ComponentName(c, drawn))
        fun window(bot: String) = Robolectric.buildActivity(BotActivity::class.java, BotActivity.intent(c, bot)).create().get()
            .also { assertTrue(it.isFinishing) }.let { shadowOf(it).nextStartedActivity.component!!.className }
        val face = JSONObject().put("mascot", "A1").put("tile", "#1F2126")
        assertEquals("before the page said anything", drawn, window("Mac|scout"))
        assertEquals("another bot", BotWindow::class.java.name, window("Mac|other"))
        val seen = c.getSharedPreferences("bots", 0).edit()
        seen.putString("Mac|scout", Chat.icon(face)).commit()
        assertEquals(drawn, window("Mac|scout"))
        seen.putString("Mac|scout", Chat.icon(JSONObject().put("img", "0123456789abcdef.png"))).commit()
        assertEquals("a picture newer than the build", BotWindow::class.java.name, window("Mac|scout"))
    }

    @Test fun aNoteIsAConversationWithOnePicture() {
        Notes.post(c, note())
        val n = shown("card:Mac|shop|s1")!!
        val s = n.style()!!
        // Between two: with a title of its own, or as a group, Android draws a second picture beside the words.
        assertFalse(s.isGroupConversation)
        assertNull(s.conversationTitle)
        assertEquals("May I open it?", s.messages.single().text.toString())
        assertEquals("Fix the build", s.messages.single().person!!.name)
        assertNotNull(s.messages.single().person!!.icon)
        assertEquals(listOf("Reply", "Go ahead"), n.labels())
        // The shortcut Android's Conversations section and its per-conversation settings hang on.
        assertEquals("card:Mac|shop|s1", n.shortcutId)
        val shortcut = ShortcutManagerCompat.getDynamicShortcuts(c).single()
        assertEquals(n.shortcutId, shortcut.id)
        assertEquals("Fix the build", shortcut.shortLabel)
        assertEquals("#chat=Mac%7Cshop%7Cs1", shortcut.intent.getStringExtra(MainActivity.HASH))
        // A locked phone: the title and the state, none of the agent's words.
        assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility)
        assertEquals("Fix the build", n.publicVersion.extras.getString(Notification.EXTRA_TITLE))
        assertFalse(n.publicVersion.toString().contains("May I") || n.publicVersion.extras.toString().contains("May I"))
    }

    @Test fun aBubbleOpensTheChatOnlyWhereItOpens() {
        val b = Notes.build(c, note()).bubbleMetadata!!
        val i = shadowOf(b.intent)
        assertEquals(BubbleActivity::class.java.name, i.savedIntent.component!!.className)
        assertEquals("#chat=Mac%7Cshop%7Cs1", i.savedIntent.getStringExtra(MainActivity.HASH))
        assertTrue(i.flags and PendingIntent.FLAG_MUTABLE != 0)
        assertNull(Notes.build(c, note(more = arrayOf("chat" to false))).bubbleMetadata)
    }

    @Test fun aComputersNoticeIsNoConversation() {
        val n = Notes.build(c, JSONObject().put("title", "Orca Agents").put("kind", "notice").put("body", "A new version"))
        assertNull(n.style())
        assertNull(n.shortcutId)
        assertNull(n.bubbleMetadata)
    }

    @Test fun approveNeedsTheWholeCommandOnThisScreen() {
        fun ask(runs: String) = Notes.build(c, note(more = arrayOf("runs" to runs, "asks" to "Allow Bash?", "actions" to org.json.JSONArray(listOf("approve", "deny")))))
        val whole = ask("git push\nmake")
        assertEquals(listOf("Approve", "Deny"), whole.labels())
        assertEquals("git push\nmake\nAllow Bash?", whole.style()!!.messages.single().text.toString())
        // Every button asks to unlock.
        assertTrue(whole.actions.all { it.isAuthenticationRequired })
        for (long in listOf((1..30).joinToString("\n") { "step $it" }, "i".repeat(1100))) {
            val cut = ask(long)
            assertEquals(listOf("Deny"), cut.labels())
            assertTrue(cut.style()!!.messages.single().text!!.lines().dropLast(1).last().endsWith("…"))
        }
    }

    @Test fun aResultTakesTheButtonsPlace() {
        val n = Notes.build(c, note(), c.getString(R.string.result_sent))
        assertEquals(emptyList<String>(), n.labels())
        assertEquals("Sent\nMay I open it?", n.style()!!.messages.single().text.toString())
        val again = Notes.build(c, note(), "No answer", again = true)
        assertEquals(listOf("Reply", "Go ahead"), again.labels())
        assertEquals("No answer\nMay I open it?", again.style()!!.messages.single().text.toString())
    }

    @Test fun aProjectsConversationsShareOneSummary() {
        // A project of its own: what another test just posted still counts for a moment.
        fun says(group: String) = shown("project:$group")?.extras?.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()
        Notes.post(c, note("a", "Books"))
        assertEquals("1 needs you · Books", says("books"))
        Notes.post(c, note("b", "Books"))
        Notes.post(c, note("f", "Books", more = arrayOf("kind" to "failed")))
        Notes.post(c, note("p", "Payments"))
        assertEquals("2 need you · Books", says("books"))
        assertEquals("1 needs you · Payments", says("payments"))
        val s = shown("project:books")!!
        assertTrue(s.flags and Notification.FLAG_GROUP_SUMMARY != 0)
        assertEquals(Notification.GROUP_ALERT_CHILDREN, s.groupAlertBehavior)
        assertEquals(s.group, shown("card:a")!!.group)
        assertFalse("a locked phone does not name the project", s.publicVersion.extras.toString().contains("Books"))
        // One answered here: it no longer needs the person.
        Notes.post(c, note("a", "Books"), "Sent")
        assertEquals("1 needs you · Books", says("books"))
        // Swiped away, one by one: the summary goes with the last.
        val gone = { card: String -> m.cancel("card:$card", 1); Notes.gone(c, "card:$card", "project:books") }
        gone("b")
        assertEquals("2 conversations · Books", says("books"))
        gone("a"); gone("f")
        assertNull(shown("project:books"))
        assertNotNull(shown("project:payments"))
    }

    private fun picture(project: String, vararg more: Pair<String, Any>) = Chat.picture(c, note(project = project, more = more))
    private fun back(b: Bitmap) = b.getPixel(0, 0)
    private fun white(b: Bitmap) = (0 until b.width).sumOf { x -> (0 until b.height).count { b.getPixel(x, it) == Color.WHITE } }

    @Test fun aProjectHasOnePicture() {
        val shop = picture("Storefront")
        assertTrue(shop.sameAs(Chat.picture(c, note("another", "Storefront"))))
        // A new name keeps the colour: it follows the project's key.
        assertEquals(back(shop), back(picture("Shop", "group" to "storefront")))
        assertFalse(shop.sameAs(picture("Payments")))
        assertTrue("its letters", white(shop) > 200)
        // Two projects of one colour, and of one first letter, still differ.
        assertFalse(picture("orca-board", "group" to "k").sameAs(picture("oml-agent", "group" to "k")))
        val colors = c.resources.getIntArray(R.array.picture_colors)
        assertEquals(colors.toSet(), (1..200).map { back(picture("P$it")) }.toSet())
        for (color in colors) assertTrue(ColorUtils.calculateContrast(Color.WHITE, color) >= 4.5)
        // No project, or a name with no letter: the neutral one.
        val none = picture("Floating workspace", "floating" to true)
        assertEquals(c.getColor(R.color.picture_none), back(none))
        assertTrue(none.sameAs(picture("🛒")))
    }

    @Test fun aBotsOwnPictureWins() {
        val png = "0123456789abcdef.png"
        val o = note(more = arrayOf("img" to png, "bot" to "Researcher"))
        val letters = Chat.picture(c, o)
        assertTrue("until its picture comes", letters.sameAs(picture("Bots", "bot" to "Researcher")))
        assertFalse(letters.sameAs(picture("Storefront", "bot" to "Release Watcher")))
        File(c.filesDir, "avatars").mkdirs()
        val red = createBitmap(8, 8).apply { eraseColor(Color.RED) }
        File(c.filesDir, "avatars/$png").outputStream().use { red.compress(Bitmap.CompressFormat.PNG, 100, it) }
        assertFalse("it is here already", Chat.fetch(c, o))
        assertEquals(Color.RED, Chat.picture(c, o).let { it.getPixel(it.width / 2, it.height / 2) })
        // Only a picture's name, never a path.
        assertFalse(Chat.fetch(c, note(more = arrayOf("img" to "../computer.xml"))))
        assertEquals(c.getColor(R.color.picture_back), back(picture("Storefront", "bot" to "Scout", "emoji" to "🔭")))
    }

    @Test fun aMascotSitsOnItsTile() {
        val dark = arrayOf<Pair<String, Any>>("bot" to "Researcher", "mascot" to "A1", "tile" to "#1f2126")
        assertEquals(Color.parseColor("#1f2126"), back(picture("Bots", *dark)))
        assertFalse("the face is on it", picture("Bots", *dark).let { p -> p.sameAs(createBitmap(p.width, p.height).apply { eraseColor(Color.parseColor("#1f2126")) }) })
        assertFalse("with its rim", picture("Bots", *dark).sameAs(picture("Bots", *dark, "rim" to true)))
        // An id newer than this app: the bot's letters.
        assertTrue(picture("Bots", "bot" to "Researcher", "mascot" to "Z9", "tile" to "#1f2126").sameAs(picture("Bots", "bot" to "Researcher")))
    }

    // MARK: The live notification

    private fun live(vararg f: Pair<String, Any>) = JSONObject().apply { for ((k, v) in f) put(k, v) }
    private val top = JSONObject().put("id", "Mac|shop|s1").put("title", "Rotate the keys").put("chat", true)

    @Test fun theLiveNotificationSaysHowManyAndWhichIsNext() {
        val n = Live.build(c, live("working" to 3, "waiting" to 2, "top" to top, "since" to 5_000L, "turn" to "Checkout"))
        val e: Bundle = n.extras
        assertEquals("2 waiting on you · 3 working", e.getString(Notification.EXTRA_TITLE))
        assertEquals("Next: Rotate the keys\nYour last turn: Checkout", e.getCharSequence(Notification.EXTRA_BIG_TEXT).toString())
        assertEquals("2 wait", e.getString("android.shortCriticalText"))
        // The phone counts the turn's time.
        assertTrue(n.`when` == 5_000L && e.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER))
        // What Android asks of a Live Update: ongoing, asked for, a title, a style of its own.
        assertTrue(n.flags and Notification.FLAG_ONGOING_EVENT != 0 && e.getBoolean("android.requestPromotedOngoing"))
        assertEquals("#inbox", shadowOf(n.contentIntent).savedIntent.getStringExtra(MainActivity.HASH))
        assertEquals("#chat=Mac%7Cshop%7Cs1", shadowOf(n.actions.single().actionIntent).savedIntent.getStringExtra(MainActivity.HASH))
        assertFalse("a locked phone shows the numbers alone", n.publicVersion.extras.toString().contains("Rotate"))
        // Only work: the chip has the turn's time, or how many when no turn is the person's.
        assertNull(Live.build(c, live("working" to 1, "since" to 5_000L, "turn" to "Checkout")).extras.getString("android.shortCriticalText"))
        assertEquals("1 work", Live.build(c, live("working" to 1)).extras.getString("android.shortCriticalText"))
        assertNull(Live.build(c, live("working" to 1)).actions)
    }

    @Test fun theLiveNotificationComesAndGoes() {
        Live.show(c, live("waiting" to 1, "top" to top))
        assertNotNull(shown("live"))
        Live.show(c, live())
        assertNull(shown("live"))
        // Swiped away: it stays away for this work, and is back for the next, or when the app opens.
        Live.dismissed(c)
        Live.show(c, live("waiting" to 2, "top" to top))
        assertNull(shown("live"))
        Live.show(c, live())
        Live.show(c, live("working" to 1))
        assertNotNull(shown("live"))
    }
}
