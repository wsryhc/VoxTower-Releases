package dev.voxtower.voxtower

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

object Vault {
    private const val alias = "VoxTower.stations.v1"
    fun transform(seal: Boolean, data: ByteArray): ByteArray {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key = store.getKey(alias,null) as? SecretKey ?: run {
            require(seal)
            KeyGenerator.getInstance("AES","AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            }.generateKey()
        }
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        if (seal) {
            cipher.init(Cipher.ENCRYPT_MODE,key)
            return cipher.iv + cipher.doFinal(data)
        }
        require(data.size > 28)
        cipher.init(Cipher.DECRYPT_MODE,key,GCMParameterSpec(128,data,0,12))
        return cipher.doFinal(data,12,data.size-12)
    }
}

class VoiceService : Service() {
    companion object {
        var onFailure: (() -> Unit)? = null
    }
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val mic = intent?.getBooleanExtra("mic",false)==true
        val id = "voxtower.call"
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(id,"语音通话", NotificationManager.IMPORTANCE_LOW))
        }
        val open=Intent(this,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap=PendingIntent.getActivity(this,0,open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder=if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this,id) else Notification.Builder(this)
        val note=builder.setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("VoxTower · 后台通话").setContentText("点按返回通话")
            .setContentIntent(tap).setOngoing(true).setOnlyAlertOnce(true).build()
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK or
                    (if (mic) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0)
                startForeground(941,note,type)
            } else startForeground(941,note)
        } catch (_: RuntimeException) {
            onFailure?.invoke()
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }
}
