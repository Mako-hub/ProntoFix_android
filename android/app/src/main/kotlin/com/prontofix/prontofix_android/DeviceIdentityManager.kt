package com.prontofix.prontofix_android

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.SecureRandom
import java.security.Signature
import java.security.spec.ECGenParameterSpec

class DeviceIdentityManager(context: Context) {
    companion object {
        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val KEY_ALIAS = "prontofix_device_identity_ec_p256"
        private const val PREFS_NAME = "prontofix_identity_prefs"
        private const val KEY_DEVICE_ID = "device_id"
        private const val KEY_CREATED_AT = "created_at"
        private val DEVICE_ID_REGEX = Regex("^\\d{9}$")
    }

    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val secureRandom = SecureRandom()

    fun isAvailable(): Boolean {
        return try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER)
            ks.load(null)
            true
        } catch (_: Exception) {
            false
        }
    }

    @Synchronized
    fun get(): Map<String, Any>? {
        return try {
            val deviceId = prefs.getString(KEY_DEVICE_ID, null) ?: return null
            if (!DEVICE_ID_REGEX.matches(deviceId)) return null
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            val entry = ks.getEntry(KEY_ALIAS, null) as? KeyStore.PrivateKeyEntry ?: return null
            val publicKeySpki = Base64.encodeToString(entry.certificate.publicKey.encoded, Base64.NO_WRAP)
            val createdAt = prefs.getLong(KEY_CREATED_AT, System.currentTimeMillis())
            mapOf(
                "deviceId" to deviceId,
                "publicKeySpki" to publicKeySpki,
                "createdAt" to createdAt
            )
        } catch (_: Exception) {
            null
        }
    }

    @Synchronized
    fun getOrCreate(): Map<String, Any>? {
        return get() ?: regenerate()
    }

    @Synchronized
    fun regenerate(): Map<String, Any>? {
        return try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            if (ks.containsAlias(KEY_ALIAS)) {
                ks.deleteEntry(KEY_ALIAS)
            }

            val kpg = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYSTORE_PROVIDER)
            val spec = KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY
            )
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .build()
            kpg.initialize(spec)
            val keyPair = kpg.generateKeyPair()

            val deviceId = (100000000 + secureRandom.nextInt(900000000)).toString()
            val createdAt = System.currentTimeMillis()
            val publicKeySpki = Base64.encodeToString(keyPair.public.encoded, Base64.NO_WRAP)

            prefs.edit()
                .putString(KEY_DEVICE_ID, deviceId)
                .putLong(KEY_CREATED_AT, createdAt)
                .apply()

            mapOf(
                "deviceId" to deviceId,
                "publicKeySpki" to publicKeySpki,
                "createdAt" to createdAt
            )
        } catch (_: Exception) {
            null
        }
    }

    @Synchronized
    fun sign(nonce: String): String? {
        if (nonce.isEmpty()) return null
        return try {
            val deviceId = prefs.getString(KEY_DEVICE_ID, null) ?: return null
            if (!DEVICE_ID_REGEX.matches(deviceId)) return null
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            val entry = ks.getEntry(KEY_ALIAS, null) as? KeyStore.PrivateKeyEntry ?: return null

            val payload = "$nonce:$deviceId".toByteArray(Charsets.UTF_8)
            val signature = Signature.getInstance("SHA256withECDSA")
            signature.initSign(entry.privateKey)
            signature.update(payload)
            val derSignature = signature.sign()
            val p1363 = derToP1363(derSignature, 32) ?: return null
            Base64.encodeToString(p1363, Base64.NO_WRAP)
        } catch (_: Exception) {
            null
        }
    }

    private fun derToP1363(der: ByteArray, componentSize: Int): ByteArray? {
        if (der.size < 8 || der[0] != 0x30.toByte()) return null
        var offset = 2
        if ((der[1].toInt() and 0x80) != 0) {
            val lenBytes = der[1].toInt() and 0x7F
            offset = 2 + lenBytes
        }
        if (offset >= der.size || der[offset] != 0x02.toByte()) return null
        val rLen = der[offset + 1].toInt() and 0xFF
        val rStart = offset + 2
        if (rStart + rLen >= der.size) return null

        val sTagIndex = rStart + rLen
        if (der[sTagIndex] != 0x02.toByte()) return null
        val sLen = der[sTagIndex + 1].toInt() and 0xFF
        val sStart = sTagIndex + 2
        if (sStart + sLen > der.size) return null

        val out = ByteArray(componentSize * 2)
        if (!copyComponent(der, rStart, rLen, out, 0, componentSize)) return null
        if (!copyComponent(der, sStart, sLen, out, componentSize, componentSize)) return null
        return out
    }

    private fun copyComponent(
        src: ByteArray,
        srcPos: Int,
        srcLen: Int,
        dst: ByteArray,
        dstPos: Int,
        componentSize: Int
    ): Boolean {
        var pos = srcPos
        var len = srcLen
        while (len > componentSize && pos < src.size && src[pos] == 0.toByte()) {
            pos += 1
            len -= 1
        }
        if (len > componentSize || len <= 0) return false
        System.arraycopy(src, pos, dst, dstPos + (componentSize - len), len)
        return true
    }
}
