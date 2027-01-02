package com.sadafm.mobile

import android.os.Build
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Base64
import org.json.JSONObject
import java.math.BigInteger
import java.net.URI
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.util.UUID

/**
 * Hardware-backed RFC 9449 DPoP signer for Android.
 * Uses AndroidKeyStore (StrongBox when available, automatic TEE fallback).
 */
class DpopSignerImpl : DpopSignerHostApi {
  companion object {
    private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "com.sadafm.mobile.dpop.p256"
    private const val COMPONENT_SIZE = 32
  }

  private val cryptoExecutor = Executors.newSingleThreadExecutor()
  private val mainHandler = Handler(Looper.getMainLooper())

  override fun ensureKeyPair(callback: (Result<String>) -> Unit) {
    cryptoExecutor.execute {
      val result = runCatching {
        val entry = loadOrCreateKeyEntry()
        val (x, y) = extractPublicKeyCoordinates(entry)
        computeJwkThumbprint(x, y)
      }
      mainHandler.post { callback(result) }
    }
  }

  override fun signDpopProof(
    method: String,
    url: String,
    accessToken: String,
    nonce: String?,
    callback: (Result<String>) -> Unit,
  ) {
    cryptoExecutor.execute {
      val result = runCatching {
      val entry = loadOrCreateKeyEntry()
      val (x, y) = extractPublicKeyCoordinates(entry)
      val htu = normalizeHtu(url)

      val jwk = JSONObject()
        .put("kty", "EC")
        .put("crv", "P-256")
        .put("x", x)
        .put("y", y)

      val header = JSONObject()
        .put("typ", "dpop+jwt")
        .put("alg", "ES256")
        .put("jwk", jwk)

      val payload = JSONObject()
        .put("jti", UUID.randomUUID().toString())
        .put("htm", method.uppercase())
        .put("htu", htu)
        .put("iat", System.currentTimeMillis() / 1000L)
        .put("ath", sha256Base64Url(accessToken.toByteArray(Charsets.UTF_8)))

      if (!nonce.isNullOrEmpty()) {
        payload.put("nonce", nonce)
      }

      val headerB64 = base64UrlEncode(header.toString().toByteArray(Charsets.UTF_8))
      val payloadB64 = base64UrlEncode(payload.toString().toByteArray(Charsets.UTF_8))
      val signingInput = "$headerB64.$payloadB64"

      val derSig = signEs256(entry.privateKey, signingInput.toByteArray(Charsets.UTF_8))
      val rawSig = derToP1363(derSig, COMPONENT_SIZE)
      "$signingInput.${base64UrlEncode(rawSig)}"
      }
      mainHandler.post { callback(result) }
    }
  }

  override fun clearKeyPair(callback: (Result<Unit>) -> Unit) {
    cryptoExecutor.execute {
      val result = runCatching {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        if (ks.containsAlias(KEY_ALIAS)) {
          ks.deleteEntry(KEY_ALIAS)
        }
      }
      mainHandler.post { callback(result) }
    }
  }

  private fun loadOrCreateKeyEntry(): KeyStore.PrivateKeyEntry {
    val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
    val existing = ks.getEntry(KEY_ALIAS, null) as? KeyStore.PrivateKeyEntry
    if (existing != null) return existing

    generateKeyPair(useStrongBox = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
    return ks.getEntry(KEY_ALIAS, null) as KeyStore.PrivateKeyEntry
  }

  private fun generateKeyPair(useStrongBox: Boolean) {
    val generator = KeyPairGenerator.getInstance(
      KeyProperties.KEY_ALGORITHM_EC,
      ANDROID_KEYSTORE,
    )
    val builder = KeyGenParameterSpec.Builder(
      KEY_ALIAS,
      KeyProperties.PURPOSE_SIGN,
    )
      .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
      .setDigests(KeyProperties.DIGEST_SHA256)

    if (useStrongBox && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      builder.setIsStrongBoxBacked(true)
    }

    try {
      generator.initialize(builder.build())
      generator.generateKeyPair()
    } catch (e: StrongBoxUnavailableException) {
      if (useStrongBox) {
        generateKeyPair(useStrongBox = false)
      } else {
        throw e
      }
    }
  }

  private fun extractPublicKeyCoordinates(
    entry: KeyStore.PrivateKeyEntry,
  ): Pair<String, String> {
    val pub = entry.certificate.publicKey as ECPublicKey
    val xBytes = toFixedUnsignedBytes(pub.w.affineX, COMPONENT_SIZE)
    val yBytes = toFixedUnsignedBytes(pub.w.affineY, COMPONENT_SIZE)
    return base64UrlEncode(xBytes) to base64UrlEncode(yBytes)
  }

  private fun signEs256(privateKey: PrivateKey, data: ByteArray): ByteArray {
    return Signature.getInstance("SHA256withECDSA").run {
      initSign(privateKey)
      update(data)
      sign()
    }
  }

  private fun computeJwkThumbprint(x: String, y: String): String {
    // Lexicographical key order required by RFC 7638.
    val canonical = "{\"crv\":\"P-256\",\"kty\":\"EC\",\"x\":\"$x\",\"y\":\"$y\"}"
    return sha256Base64Url(canonical.toByteArray(Charsets.UTF_8))
  }

  private fun normalizeHtu(rawUrl: String): String {
    val uri = URI(rawUrl)
    return URI(uri.scheme, uri.authority, uri.path, null, null).toString()
  }

  private fun sha256Base64Url(bytes: ByteArray): String {
    val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
    return base64UrlEncode(digest)
  }

  private fun base64UrlEncode(bytes: ByteArray): String =
    Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)

  private fun toFixedUnsignedBytes(value: BigInteger, length: Int): ByteArray {
    val raw = value.toByteArray()
    val result = ByteArray(length)
    val srcOffset = if (raw.size > length && raw[0] == 0.toByte()) raw.size - length else 0
    val copyLen = minOf(raw.size - srcOffset, length)
    System.arraycopy(raw, srcOffset, result, length - copyLen, copyLen)
    return result
  }

  /** Converts ASN.1 DER ECDSA signature to 64-byte IEEE P1363 R || S. */
  private fun derToP1363(der: ByteArray, componentSize: Int): ByteArray {
    require(der.size >= 8 && der[0] == 0x30.toByte()) { "Invalid DER signature" }
    var index = 1
    index += if ((der[index].toInt() and 0x80) != 0) {
      1 + (der[index].toInt() and 0x7F)
    } else {
      1
    }

    fun readInt(): ByteArray {
      require(index + 2 <= der.size && der[index] == 0x02.toByte()) { "Invalid DER integer" }
      index++
      val len = der[index].toInt() and 0xFF
      index++
      require(index + len <= der.size) { "Truncated DER integer" }
      var start = index
      var count = len
      index += len
      while (count > componentSize && der[start] == 0.toByte()) {
        start++
        count--
      }
      require(count <= componentSize) { "DER integer overflow" }
      val out = ByteArray(componentSize)
      System.arraycopy(der, start, out, componentSize - count, count)
      return out
    }

    val r = readInt()
    val s = readInt()
    return r + s
  }
}
