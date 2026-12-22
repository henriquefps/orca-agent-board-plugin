package dev.hfps.orcaagents

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.math.BigInteger
import java.security.AlgorithmParameters
import java.security.KeyFactory
import java.security.PublicKey
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec
import java.security.spec.ECPrivateKeySpec
import javax.crypto.KeyAgreement

class PhoneTest {
    // RFC 8291, appendix A: the engine's encryption (mac/Tests, WebPushTests) is tested on the same example.
    private val private = PushCrypto.decode("q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94")
    private val public = PushCrypto.decode("BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4")
    private val auth = PushCrypto.decode("BTBZMqHH6r4Tts7J_aSIgg")
    private val body = PushCrypto.decode(
        "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN")

    private fun agree(sender: PublicKey): ByteArray {
        val p256 = AlgorithmParameters.getInstance("EC").run { init(ECGenParameterSpec("secp256r1")); getParameterSpec(ECParameterSpec::class.java) }
        return KeyAgreement.getInstance("ECDH").run {
            init(KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(BigInteger(1, private), p256)))
            doPhase(sender, true)
            generateSecret()
        }
    }

    @Test fun opensWhatTheEngineSeals() {
        assertEquals("When I grow up, I want to be a watermelon", PushCrypto.decrypt(body, public, auth, ::agree).decodeToString())
        assertThrows(Exception::class.java) { PushCrypto.decrypt(body.copyOf().also { it[it.size - 1] = (it.last() + 1).toByte() }, public, auth, ::agree) }
        assertThrows(Exception::class.java) { PushCrypto.decrypt(body, public, ByteArray(16), ::agree) }
        assertThrows(Exception::class.java) { PushCrypto.decrypt(ByteArray(10), public, auth, ::agree) }
    }

    @Test fun aPublicKeyRoundTrips() = assertArrayEquals(public, PushCrypto.raw(PushCrypto.point(public) as ECPublicKey))

    @Test fun signsPathTimeAndBody() = assertEquals("/android/test\n12\n{}", Computer.signedOver("/android/test", "12", "{}".toByteArray()).decodeToString())

    @Test fun theAddressAsTyped() {
        fun o(s: String) = Computer.origin(s, localHttp = false)
        assertEquals("https://box.tail.ts.net:8445", o(" box.tail.ts.net:8445 "))
        assertEquals("https://box.tail.ts.net:8445", o("https://Box.tail.ts.net:8445/#settings"))
        assertEquals("https://box.tail.ts.net", o("https://box.tail.ts.net:443/"))
        for (bad in listOf("", "http://box.tail.ts.net:8445", "http://localhost:8445", "ftp://box", "https://me@box.ts.net", "not an address")) assertNull(bad, o(bad))
        assertEquals("http://localhost:8445", Computer.origin("http://localhost:8445", localHttp = true))
        assertNull(Computer.origin("http://localhost.evil.example", localHttp = true))
    }
}
