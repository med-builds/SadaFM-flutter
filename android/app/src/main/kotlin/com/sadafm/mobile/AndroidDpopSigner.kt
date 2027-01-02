package com.sadafm.mobile

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.math.BigInteger
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.util.UUID

/**
 * Hardware-backed RFC 9449 DPoP ES256 signer backed by AndroidKeyStore.
 */
class AndroidDpopSigner : DpopSignerHostApi {
    companion object {
        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val KEY_ALIAS = "sadafm_dpop_p256"
    }

    override fun ensureKeyPair(callback: (Result<String>) -> Unit) {
        try {
            val pub = getOrCreatePublicKey()
            callback(Result.success(computeJwkThumbprint(pub)))
        } catch (e: Exception) {
            callback(Result.failure(e))
        }
    }

    override fun signDpopProof(
        method: String,
        url: String,
        accessToken: String,
        nonce: String?,
        callback: (Result<String>) -> Unit,
    ) {
        try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            val pub = getOrCreatePublicKey()
            val privateKey = ks.getKey(KEY_ALIAS, null) as java.security.PrivateKey

            val (xB64, yB64) = extractEcCoords(pub)
            val jwk = JSONObject()
                .put("kty", "EC")
                .put("crv", "P-256")
                .put("x", xB64)
                .put("y", yB64)

            val header = JSONObject()
                .put("typ", "dpop+jwt")
                .put("alg", "ES256")
                .put("jwk", jwk)

            val ath = base64Url(
                MessageDigest.getInstance("SHA-256").digest(accessToken.toByteArray(Charsets.UTF_8))
            )
            val payload = JSONObject()
                .put("jti", UUID.randomUUID().toString())
                .put("htm", method.uppercase())
                .put("htu", stripQueryAndFragment(url))
                .put("iat", System.currentTimeMillis() / 1000L)
                .put("ath", ath)
            if (!nonce.isNullOrEmpty()) {
                payload.put("nonce", nonce)
            }

            val signingInput = "${base64Url(header.toString().toByteArray(Charsets.UTF_8))}." +
                base64Url(payload.toString().toByteArray(Charsets.UTF_8))

            val sig = Signature.getInstance("SHA256withECDSA").apply {
                initSign(privateKey)
                update(signingInput.toByteArray(Charsets.UTF_8))
            }.sign()

            val joseSig = derToJose(sig, 32)
            callback(Result.success("$signingInput.${base64Url(joseSig)}"))
        } catch (e: Exception) {
            callback(Result.failure(e))
        }
    }

    override fun clearKeyPair(callback: (Result<Unit>) -> Unit) {
        try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            if (ks.containsAlias(KEY_ALIAS)) {
                ks.deleteEntry(KEY_ALIAS)
            }
            callback(Result.success(Unit))
        } catch (e: Exception) {
            callback(Result.failure(e))
        }
    }

    private fun getOrCreatePublicKey(): ECPublicKey {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        if (!ks.containsAlias(KEY_ALIAS)) {
            val kpg = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYSTORE_PROVIDER)
            val spec = KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .build()
            kpg.initialize(spec)
            kpg.generateKeyPair()
        }
        return ks.getCertificate(KEY_ALIAS).publicKey as ECPublicKey
    }

    private fun extractEcCoords(pub: ECPublicKey): Pair<String, String> {
        val x = toFixedUnsignedBytes(pub.w.affineX, 32)
        val y = toFixedUnsignedBytes(pub.w.affineY, 32)
        return base64Url(x) to base64Url(y)
    }

    private fun computeJwkThumbprint(pub: ECPublicKey): String {
        val (xB64, yB64) = extractEcCoords(pub)
        // RFC 7638 canonical lexicographical member order: crv, kty, x, y
        val canonical = """{"crv":"P-256","kty":"EC","x":"$xB64","y":"$yB64"}"""
        val digest = MessageDigest.getInstance("SHA-256").digest(canonical.toByteArray(Charsets.UTF_8))
        return base64Url(digest)
    }

    private fun stripQueryAndFragment(rawUrl: String): String =
        rawUrl.substringBefore('#').substringBefore('?')

    private fun toFixedUnsignedBytes(value: BigInteger, size: Int): ByteArray {
        val raw = value.toByteArray()
        val out = ByteArray(size)
        val srcPos = if (raw.size > size) raw.size - size else 0
        val length = minOf(raw.size, size)
        val destPos = size - length
        System.arraycopy(raw, srcPos, out, destPos, length)
        return out
    }

    private fun derToJose(der: ByteArray, componentSize: Int): ByteArray {
        var offset = 2
        if (der[1].toInt() and 0x80 != 0) {
            offset += (der[1].toInt() and 0x7f)
        }
        val rLen = der[offset + 1].toInt() and 0xff
        val r = BigInteger(1, der.copyOfRange(offset + 2, offset + 2 + rLen))
        offset += 2 + rLen
        val sLen = der[offset + 1].toInt() and 0xff
        val s = BigInteger(1, der.copyOfRange(offset + 2, offset + 2 + sLen))
        return toFixedUnsignedBytes(r, componentSize) + toFixedUnsignedBytes(s, componentSize)
    }

    private fun base64Url(bytes: ByteArray): String =
        Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
}
