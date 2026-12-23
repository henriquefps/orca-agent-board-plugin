package dev.hfps.orcaagents

import android.content.Context
import android.content.Intent
import android.net.Uri
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.ByteArrayInputStream
import java.io.File

/** What another app hands over, as the page gets it. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SharesTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()

    private fun file(name: String, bytes: ByteArray): Uri = Uri.parse("content://com.example.photos/1/$name").also {
        shadowOf(c.contentResolver).registerInputStreamSupplier(it) { ByteArrayInputStream(bytes) }
    }
    private fun send(vararg uris: Uri) = if (uris.size == 1) Intent(Intent.ACTION_SEND).setType("image/*").putExtra(Intent.EXTRA_STREAM, uris[0])
        else Intent(Intent.ACTION_SEND_MULTIPLE).setType("image/*").putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(*uris))
    private fun keep(i: Intent, card: String? = null) = Shares.keep(c, Shares.text(i), Shares.uris(c, i), card)
    private fun JSONObject.files() = getJSONArray("files").let { a -> List(a.length()) { a.getJSONObject(it) } }
    private fun served(id: String, n: Any, frame: Boolean = false) = Shares.serve(c, "https://pc:8445", Uri.parse("https://pc:8445/_share/$id/$n"), frame)!!

    @Test fun severalImagesWaitUntilTheDraftHasEach() {
        val s = keep(send(file("a.jpg", byteArrayOf(1)), file("b.jpg", byteArrayOf(2, 3))), "Mac|shop|s1")!!
        val id = s.getString("id")
        assertEquals(listOf("a.jpg", "b.jpg"), s.files().map { it.getString("name") })
        assertEquals("Mac|shop|s1", Shares.all(c).single().getString("card"))
        assertArrayEquals(byteArrayOf(2, 3), served(id, 1).data.readBytes())
        Shares.done(c, id, "0")
        assertEquals(404, served(id, 0).statusCode)
        assertEquals(listOf("b.jpg"), Shares.all(c).single().files().map { it.getString("name") })
        Shares.done(c, id, "1")
        assertTrue(Shares.all(c).isEmpty())
    }

    @Test fun aPagesTitleComesWithItsLink() {
        val i = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "https://example.com/a").putExtra(Intent.EXTRA_SUBJECT, "An article")
        assertEquals("An article\nhttps://example.com/a", Shares.text(i))
        assertEquals("An article https://example.com/a", Shares.text(i.putExtra(Intent.EXTRA_TEXT, "An article https://example.com/a")))
        val s = keep(i)!!
        assertTrue(s.isNull("card") && s.files().isEmpty())
        Shares.setCard(c, s.getString("id"), "Mac|shop|s1")
        assertEquals("Mac|shop|s1", Shares.all(c).single().getString("card"))
        Shares.done(c, s.getString("id"), "t")
        assertTrue(Shares.all(c).isEmpty())
        assertNull(keep(Intent(Intent.ACTION_SEND)))
    }

    @Test fun theLimitsAreSaid() {
        val big = file("big.mp4", ByteArray(Shares.MAX_BYTES + 1))
        val gone = Uri.parse("content://com.example.photos/gone")
        shadowOf(c.contentResolver).registerInputStreamSupplier(gone) { throw java.io.FileNotFoundException() }
        val s = keep(send(file("ok.png", ByteArray(Shares.MAX_BYTES)), big, gone))!!
        assertEquals(listOf("", "large", "unreadable"), s.files().map { it.optString("problem") })
        assertEquals(404, served(s.getString("id"), 1).statusCode)
        val many = keep(send(*Array(Shares.MAX_FILES + 3) { file("$it.png", byteArrayOf(0)) }))!!
        assertEquals(Shares.MAX_FILES to 3, many.files().size to many.getInt("more"))
        val long = keep(Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, "x".repeat(Shares.MAX_TEXT - 1) + "🔭"))!!
        assertTrue(long.getBoolean("cut"))
        assertEquals(Shares.MAX_TEXT - 1, long.getString("text").length)
    }

    /** An app may hand over any address: one that would make this app read its own files is dropped. */
    @Test fun onlyAnotherAppsContentIsRead() {
        val own = c.packageName
        for (bad in listOf("file:///data/data/$own/shared_prefs/computer.xml", "content://$own.fileprovider/update/x", "content://0@$own.fileprovider/update/x", "https://example.com/x", "content:"))
            assertTrue(bad, Shares.uris(c, send(Uri.parse(bad))).isEmpty())
        assertTrue(Shares.uris(c, Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, "text")).isEmpty())
    }

    @Test fun aNameIsOnlyAName() {
        assertEquals("passwd", Shares.clean("../../etc/passwd", null))
        assertEquals("photogpj.exe", Shares.clean("photo\u202Egpj.exe", null))
        assertEquals("file.png", Shares.clean(" \u0000 ", "image/png").replace("bin", "png"))
        assertEquals("a".repeat(120) + ".jpeg", Shares.clean("a".repeat(500) + ".jpeg", null))
        assertEquals("Notes 2.txt", Shares.clean("Notes 2.txt", "image/png"))
    }

    @Test fun onlyThePageReadsAFileAndOnlyThere() {
        val id = keep(send(file("a.jpg", byteArrayOf(1))))!!.getString("id")
        assertNull(Shares.serve(c, "https://pc:8445", Uri.parse("https://other/_share/$id/0"), false))
        assertNull(Shares.serve(c, "https://pc:8445", Uri.parse("https://pc:8445/app.js"), false))
        assertEquals(404, served(id, 0, frame = true).statusCode)
        for (n in listOf("share.json", "-1", "..", "../$id/0", "7")) assertEquals(n, 404, served(id, n).statusCode)
        assertEquals(404, served("..", 0).statusCode)
        Shares.done(c, "../..", null)
        assertTrue(File(c.filesDir, "shares/$id/0").exists())
        assertFalse(File(c.filesDir, "shares/$id/share.json.tmp").exists())
        Shares.forgetAll(c)
        assertTrue(Shares.all(c).isEmpty())
    }
}
