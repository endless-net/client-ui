package net.endlessnet.endlessnet_client_ui

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Called only by the in-process registration runtime. Keep state outside Android backups. */
internal class EnrollmentStorage(context: Context) {
    private val dir = File(context.noBackupFilesDir, "enrollment")
    private val state = AtomicFile(File(dir, "state"))
    private val identity = AtomicFile(File(dir, "installation"))
    private val alias = "net.endlessnet.enrollment.state.v1"
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    init {
        check(dir.isDirectory || dir.mkdir())
    }

    @Synchronized fun installationId(): String {
        if (present(identity)) return UUID.fromString(String(identity.readFully(), Charsets.UTF_8)).toString()
        check(!present(state))
        val id = UUID.randomUUID().toString()
        write(identity, id.toByteArray(Charsets.UTF_8))
        return id
    }

    private fun key(): SecretKey {
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        check(!present(state))
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).build())
        return generator.generateKey()
    }

    @Synchronized fun load(): ByteArray? {
        if (!present(state)) return null
        val bytes = state.readFully()
        require(bytes.size >= 12 + 16)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(installationId().toByteArray(Charsets.UTF_8))
        return cipher.doFinal(bytes, 12, bytes.size - 12)
    }

    @Synchronized fun save(plaintext: ByteArray) {
        val id = installationId()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(id.toByteArray(Charsets.UTF_8))
        check(cipher.iv.size == 12)
        write(state, cipher.iv + cipher.doFinal(plaintext))
    }

    private fun present(file: AtomicFile) = file.baseFile.exists() || File(file.baseFile.path + ".bak").exists()

    private fun write(file: AtomicFile, bytes: ByteArray) {
        val out = file.startWrite()
        try {
            out.write(bytes)
            file.finishWrite(out)
        } catch (e: Throwable) {
            file.failWrite(out)
            throw e
        }
    }
}
