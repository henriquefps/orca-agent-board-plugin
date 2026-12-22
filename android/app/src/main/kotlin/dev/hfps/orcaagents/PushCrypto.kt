package dev.hfps.orcaagents

import java.math.BigInteger
import java.nio.ByteBuffer
import java.security.AlgorithmParameters
import java.security.KeyFactory
import java.security.PublicKey
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * What the engine encrypts for this phone (RFC 8291 over RFC 8188, one `aes128gcm` record, as its Web Push): Firebase
 * carries only this. The private key stays in the Keystore, so the key agreement is the caller's ([agree]).
 */
object PushCrypto {
    fun decrypt(body: ByteArray, publicKey: ByteArray, auth: ByteArray, agree: (PublicKey) -> ByteArray): ByteArray {
        val b = ByteBuffer.wrap(body)
        val salt = b.take(16)
        b.getInt() // the record size: there is one record
        val sender = b.take(b.get().toInt() and 0xff)
        val sealed = b.take(b.remaining())
        val ikm = hkdf(auth, agree(point(sender)), "WebPush: info\u0000".toByteArray() + publicKey + sender, 32)
        val key = hkdf(salt, ikm, "Content-Encoding: aes128gcm\u0000".toByteArray(), 16)
        val nonce = hkdf(salt, ikm, "Content-Encoding: nonce\u0000".toByteArray(), 12)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
        val plain = c.doFinal(sealed)
        val end = plain.indexOfLast { it.toInt() != 0 }
        require(end >= 0 && plain[end].toInt() == 2) { "not the last record" }
        return plain.copyOf(end)
    }

    private fun ByteBuffer.take(n: Int) = ByteArray(n).also { get(it) }

    /** HKDF-SHA256 for one block (`n` up to 32). */
    private fun hkdf(salt: ByteArray, ikm: ByteArray, info: ByteArray, n: Int): ByteArray =
        hmac(hmac(salt, ikm), info + 1).copyOf(n)

    private fun hmac(key: ByteArray, data: ByteArray): ByteArray =
        Mac.getInstance("HmacSHA256").run { init(SecretKeySpec(key, "HmacSHA256")); doFinal(data) }

    /** A P-256 public key from its 65-byte uncompressed point. */
    fun point(raw: ByteArray): PublicKey {
        require(raw.size == 65 && raw[0].toInt() == 4) { "not an uncompressed P-256 point" }
        val p256 = AlgorithmParameters.getInstance("EC").run { init(ECGenParameterSpec("secp256r1")); getParameterSpec(ECParameterSpec::class.java) }
        val at = ECPoint(BigInteger(1, raw.copyOfRange(1, 33)), BigInteger(1, raw.copyOfRange(33, 65)))
        return KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(at, p256))
    }

    fun raw(key: ECPublicKey): ByteArray = byteArrayOf(4) + fixed(key.w.affineX) + fixed(key.w.affineY)

    private fun fixed(n: BigInteger): ByteArray = n.toByteArray().let { if (it.size > 32) it.copyOfRange(it.size - 32, it.size) else ByteArray(32 - it.size) + it }

    fun encode(b: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(b)
    fun decode(s: String): ByteArray = Base64.getUrlDecoder().decode(s)
}
