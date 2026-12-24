package me.whynbnb.gardecrin

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.PublicKey
import java.util.concurrent.Executor
import javax.crypto.Cipher

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "dev.gardecrin/biometric"
    private val alias = "gardecrin_master"
    private val prefsName = "gardecrin_secure"
    private val secretKey = "secret"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun executor(): Executor = ContextCompat.getMainExecutor(this)

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(biometricAvailable())
            "hasSecret" -> result.success(prefs().contains(secretKey))
            "authenticate" -> {
                val reason = call.argument<String>("reason") ?: "验证身份以解锁密码库"
                prompt(reason, null, result, { result.success(true) }, { result.success(false) })
            }
            "storeSecret" -> {
                val secret = call.argument<String>("secret")
                if (secret == null) {
                    result.error("ARG", "secret missing", null)
                    return
                }
                try {
                    val cipher = Cipher.getInstance("RSA/ECB/PKCS1Padding")
                    cipher.init(Cipher.ENCRYPT_MODE, publicKey())
                    val encrypted = cipher.doFinal(secret.toByteArray(Charsets.UTF_8))
                    prefs().edit().putString(secretKey, android.util.Base64.encodeToString(encrypted, android.util.Base64.DEFAULT)).apply()
                    result.success(true)
                } catch (e: Exception) {
                    result.error("STORE", e.message, null)
                }
            }
            "loadSecret" -> {
                val encoded = prefs().getString(secretKey, null)
                if (encoded == null) {
                    result.success(null)
                    return
                }
                try {
                    val cipher = Cipher.getInstance("RSA/ECB/PKCS1Padding")
                    cipher.init(Cipher.DECRYPT_MODE, privateKey())
                    prompt("解锁密码库", cipher, result, { active ->
                        if (active == null) {
                            result.success(null)
                            return@prompt
                        }
                        try {
                            val bytes = active.doFinal(android.util.Base64.decode(encoded, android.util.Base64.DEFAULT))
                            result.success(String(bytes, Charsets.UTF_8))
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }, { result.success(null) })
                } catch (e: Exception) {
                    result.error("LOAD", e.message, null)
                }
            }
            "deleteSecret" -> {
                prefs().edit().remove(secretKey).apply()
                try {
                    KeyStore.getInstance("AndroidKeyStore").apply {
                        load(null)
                        deleteEntry(alias)
                    }
                } catch (_: Exception) {
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun prefs() = getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    private fun biometricAvailable(): Boolean {
        val manager = BiometricManager.from(this)
        return manager.canAuthenticate(
            BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.BIOMETRIC_WEAK
        ) == BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun keyStore(): KeyStore =
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun ensureKey() {
        val store = keyStore()
        if (store.containsAlias(alias)) return
        val specBuilder = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_ECB)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_PKCS1)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            specBuilder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        }
        val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, "AndroidKeyStore")
        generator.initialize(specBuilder.build())
        generator.generateKeyPair()
    }

    private fun publicKey(): PublicKey {
        ensureKey()
        return keyStore().getCertificate(alias).publicKey
    }

    private fun privateKey(): PrivateKey {
        ensureKey()
        return keyStore().getKey(alias, null) as PrivateKey
    }

    private fun prompt(
        reason: String,
        crypto: Cipher?,
        methodResult: MethodChannel.Result,
        onSuccess: (Cipher?) -> Unit,
        onFailure: () -> Unit
    ) {
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Gardecrin")
            .setSubtitle(reason)
            .setNegativeButtonText("取消")
            .build()
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                val cipher = authResult.cryptoObject?.cipher
                if (crypto != null && cipher == null) {
                    methodResult.error("AUTH", "missing crypto object", null)
                } else {
                    onSuccess(cipher)
                }
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                // Report failure in the caller's expected type: authenticate
                // returns Boolean, loadSecret returns String? (null).
                onFailure()
            }

            override fun onAuthenticationFailed() {
                // allow the user to retry
            }
        }
        val prompt = BiometricPrompt(this, executor(), callback)
        if (crypto != null) {
            prompt.authenticate(info, BiometricPrompt.CryptoObject(crypto))
        } else {
            prompt.authenticate(info)
        }
    }
}
