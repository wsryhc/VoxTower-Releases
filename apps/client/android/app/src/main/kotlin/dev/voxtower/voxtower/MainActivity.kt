package dev.voxtower.voxtower

import io.flutter.embedding.android.FlutterActivity

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.EventChannel
import android.net.ConnectivityManager
import android.net.Network
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import com.cloudwebrtc.webrtc.audio.AudioProcessingController
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
import android.media.AudioDeviceInfo
import android.media.AudioManager
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs

// Reads channel 0 of the SDK's FloatS16 buffer in place. Only a peak value
// crosses the platform channel, never PCM data.
private class Stage(private val capture: Boolean) : AudioProcessingAdapter.ExternalAudioFrameProcessing {
    companion object { init { System.loadLibrary("voicefilter") } }
    external fun configure(mode: Int)
    external fun cost(): Int
    external fun status(): Int
    private external fun filter(buffer: ByteBuffer, count: Int)
    private class Clip(val pcm: ShortArray, var position: Int = 0)
    private val pad = java.util.concurrent.atomic.AtomicReference<Clip?>()
    @Volatile var padVolume = .35f
    fun stopPad() = pad.set(null)
    fun playing() = pad.get() != null
    fun play(bytes: ByteArray) {
        val data = ShortArray(bytes.size/2)
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(data)
        pad.set(Clip(data))
    }
    @Volatile var enabled = false
    @Volatile var scale = 1f
    @Volatile var gate = false
    @Volatile var threshold=164.23f
    private var streak=0
    private var wasGated=false
    private var hold = 0
    private var envelope = 1f
    private val peak = AtomicInteger(-1)
    fun read(): Double = peak.getAndSet(-1).let { if (it < 0) -1.0 else it / 32768.0 }
    override fun initialize(sampleRateHz: Int, numChannels: Int) {}
    override fun reset(newRate: Int) {}
    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        val gain = scale
        val order = buffer.order()
        buffer.order(ByteOrder.nativeOrder())
        val gated = capture && gate
        val count = minOf(numFrames, buffer.limit()/4)
        if (capture && enabled) filter(buffer,count)
        if (gated && count>0) {
            var power=0f
            var top=0f
            var crosses=0
            var last=0f
            for (i in 0 until count) {
                val x=buffer.getFloat(i*4)
                power+=x*x
                top=maxOf(top,abs(x))
                if(i>0 && (last<0)!=(x<0))crosses++
                last=x
            }
            val energy=power/count
            val voiced=energy>=threshold*threshold && top*top<energy*36 && crosses*10<count*4
            if(!wasGated){hold=0;envelope=0f;streak=0}
            streak=if(voiced)minOf(streak+1,3) else 0
            if(streak==3 || (voiced && hold>0))hold=22
        } else { hold=0; envelope=1f }
        wasGated=gated
        val target=if(hold>0) 1f else 0f
        if (hold>0) hold--
        val step=(target-envelope)/maxOf(1,count)
        var high = 0f
        for (i in 0 until minOf(numFrames, buffer.limit() / 4)) {
            val input = buffer.getFloat(i * 4)
            if (gated) envelope+=step
            var out = input * gain * envelope
            val extra = abs(out) - 26214.4f
            if (gain > 1 && extra > 0) {
                out = Math.copySign(26214.4f + extra / (1f + extra / 6553.6f), out)
            }
            if (gated || gain != 1f) buffer.putFloat(i * 4, out)
            high = maxOf(high, abs(if (capture) out else input))
        }
        if (gated) envelope=target
        val clip = if (capture) pad.get() else null
        if (clip != null && count > 0) {
            val amount = padVolume
            for (i in 0 until count) {
                val index = clip.position + i*480/count
                if (index >= clip.pcm.size) break
                val x = buffer.getFloat(i*4) + clip.pcm[index]*amount
                buffer.putFloat(i*4, x.coerceIn(-32768f, 32767f))
            }
            clip.position += 480
            if (clip.position >= clip.pcm.size) pad.compareAndSet(clip, null)
        }
        buffer.order(order)
        val value = high.toInt()
        while (true) {
            val old = peak.get()
            if (old >= value || peak.compareAndSet(old, value)) break
        }
    }
}

class MainActivity : FlutterActivity() {
    private var alertPermission: MethodChannel.Result? = null
    private val chatPermissionCode = 18427
    private val chatNotificationId = 942
    private val chatChannel = "voxtower.chat"
    private val notifications get() = getSystemService(android.app.NotificationManager::class.java)

    private fun alertsAllowed(): Boolean {
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(android.app.NotificationChannel(
                chatChannel, "聊天提醒", android.app.NotificationManager.IMPORTANCE_DEFAULT))
            if (notifications.getNotificationChannel(chatChannel)?.importance == 0) return false
        }
        return notifications.areNotificationsEnabled()
    }
    private fun requestChatAlerts(result: MethodChannel.Result) {
        if (android.os.Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            if (alertPermission != null) { result.success(false); return }
            alertPermission = result
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), chatPermissionCode)
        } else result.success(alertsAllowed())
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode != chatPermissionCode) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
            return
        }
        alertPermission?.success(grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED && alertsAllowed())
        alertPermission = null
    }
    private fun chatAlert(mention: Boolean) {
        if (!alertsAllowed()) return
        val open = android.content.Intent(this, MainActivity::class.java)
            .addFlags(android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = android.app.PendingIntent.getActivity(this, chatNotificationId, open,
            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (android.os.Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this,chatChannel) else android.app.Notification.Builder(this)
        val note = builder.setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle("VoxTower")
            .setContentText(if (mention) "有人提及或回复了你" else "收到新的聊天消息")
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setContentIntent(tap).setAutoCancel(true).setOnlyAlertOnce(true).build()
        try { notifications.notify(chatNotificationId,note) } catch (_: SecurityException) {}
    }

    private var scanner: MethodChannel.Result? = null
    private val scanRequest = 18426

    @Deprecated("FlutterActivity dispatches plugin results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (requestCode != scanRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = scanner
        scanner = null
        if (resultCode == RESULT_OK) result?.success(data?.getStringExtra("SCAN_RESULT"))
        else if (data?.getBooleanExtra("MISSING_CAMERA_PERMISSION", false) == true)
            result?.error("camera", "Camera permission denied", null)
        else result?.success(null)
    }

    private fun scanInvite(result: MethodChannel.Result) {
        if (scanner != null) {result.error("busy", "Scanner already in use", null); return}
        scanner = result
        try {
            val options = com.journeyapps.barcodescanner.ScanOptions()
                .setDesiredBarcodeFormats("QR_CODE")
                .setBeepEnabled(false)
                .setBarcodeImageEnabled(false)
                .setPrompt("对准 VoxTower 临时房二维码，识别后确认邀请")
            startActivityForResult(options.createScanIntent(this), scanRequest)
        } catch (_: Exception) {
            scanner = null
            result.error("camera", "Scanner unavailable", null)
        }
    }

    private val mic = Stage(true)
    private val output = Stage(false)
    private var controller: AudioProcessingController? = null
    private var channel: MethodChannel? = null
    private var pendingPack: android.net.Uri? = null
    private var cue: android.media.MediaPlayer? = null
    private var callRoute: CallRoute? = null

    override fun onNewIntent(intent:android.content.Intent) {
        super.onNewIntent(intent)
        if(intent.action==android.content.Intent.ACTION_VIEW && intent.data?.scheme=="content"){
            pendingPack=intent.data
            channel?.invokeMethod("packReady",null)
        }
    }
    private fun readPack(result:MethodChannel.Result) {
        val uri=pendingPack
        pendingPack=null
        if(uri==null){result.success(null);return}
        try{
            val bytes=java.io.ByteArrayOutputStream()
            contentResolver.openInputStream(uri)!!.use { input ->
                val buf=ByteArray(8192)
                while(true){
                    val n=input.read(buf)
                    if(n<=0)break
                    require(bytes.size()+n<=1048576)
                    bytes.write(buf,0,n)
                }
            }
            result.success(bytes.toByteArray())
        }catch(_:Exception){result.error("pack","Cannot open pack",null)}
    }
    private fun playCue(bytes:ByteArray) {
        require(bytes.size in 46..160044)
        cue?.release()
        val file=java.io.File(cacheDir,"vox-cue.wav")
        file.writeBytes(bytes)
        val player=android.media.MediaPlayer()
        cue=player
        player.setDataSource(file.absolutePath)
        player.setOnCompletionListener { if(cue===it)cue=null; it.release() }
        player.setOnPreparedListener { it.start() }
        player.setOnErrorListener { p,_,_->if(cue===p)cue=null;p.release();true }
        player.prepareAsync()
    }

    private fun detachAudio() {
        controller?.capturePostProcessing?.removeProcessor(mic)
        controller?.renderPreProcessing?.removeProcessor(output)
        controller = null
    }

    private var callChannel: EventChannel? = null
    private var listener: ConnectivityManager.NetworkCallback? = null
    private fun stopWatchingNetwork() {
        val callback = listener
        listener = null
        VoiceService.onFailure = null
        if (callback != null) {
            try {
                getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(callback)
            } catch (_: RuntimeException) { }
        }
    }

    // Subscribe only while a call screen exists. Never expose network IDs to Dart.
    private fun watchCalls(engine: FlutterEngine) {
        callChannel = EventChannel(engine.dartExecutor.binaryMessenger, "voxtower/callEvents")
        callChannel?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                stopWatchingNetwork()
                VoiceService.onFailure = { sink.success("serviceFailed") }
                val callback = object : ConnectivityManager.NetworkCallback() {
                    private var first = true
                    override fun onAvailable(network: Network) {
                        if (first) {
                            first = false
                            return
                        }
                        val sender = this
                        runOnUiThread {
                            if (listener === sender) sink.success("network")
                        }
                    }
                }
                try {
                    listener = callback
                    getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(callback)
                } catch (_: RuntimeException) {
                    listener = null
                }
            }
            override fun onCancel(arguments: Any?) = stopWatchingNetwork()
        })
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        watchCalls(flutterEngine)
        if(intent?.action==android.content.Intent.ACTION_VIEW && intent?.data?.scheme=="content")pendingPack=intent.data
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "voxtower/audio")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "mediaRoute" -> {
                    // Inspect connected outputs only. Never connect, pair, force
                    // speakerphone, or change system volume / other apps' focus.
                    val mode = call.arguments as? String
                    val bluetooth = mode == "auto" && getSystemService(AudioManager::class.java)
                        .getDevices(AudioManager.GET_DEVICES_OUTPUTS).any {
                            when (it.type) {
                                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                                AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER,
                                AudioDeviceInfo.TYPE_HEARING_AID -> true
                                else -> false
                            }
                        }
                    val media = mode == "media" || bluetooth
                    // A single owner for the lifetime of this WebRTC engine.
                    // Avoid legacy AudioSwitch toggling speakerphone and SCO
                    // during every last-peer disposal or channel change.
                    if (mode == "call" && android.os.Build.VERSION.SDK_INT >= 31) {
                        callRoute = runCatching {
                            CallRoute(getSystemService(AudioManager::class.java))
                                .takeIf { it.choices().containsKey("bluetooth") }
                        }.getOrNull()
                    }
                    AudioSwitchManager.setAudioSessionManagementEnabled(!media && callRoute == null)
                    result.success(if (media) "media" else if (callRoute != null) "direct" else "call")
                }
                "callDevices", "callSelect", "callRelease" -> {
                    val route = callRoute
                    if (route == null || android.os.Build.VERSION.SDK_INT < 31) {
                        result.error("route", "No communication route", null)
                    } else when (call.method) {
                        "callDevices" -> result.success(route.choices())
                        "callSelect" -> route.select(call.arguments as String, result)
                        else -> { route.release(); result.success(null) }
                    }
                }
                "requestChatAlerts" -> requestChatAlerts(result)
                "chatAlert" -> {chatAlert(call.arguments == true);result.success(null)}
                "clearChatAlert" -> {notifications.cancel(chatNotificationId);result.success(null)}
                "scanInvite" -> scanInvite(result)
                "installUpdate" -> {
                    try {
                        val file=java.io.File(call.arguments as String).canonicalFile
                        require(file.parentFile==java.io.File(cacheDir,"vt-updates").canonicalFile &&
                            Regex("VoxTower-[0-9]+[.]apk").matches(file.name) && file.isFile)
                        @Suppress("DEPRECATION")
                        fun verifyUpdate(){
                            val flags=if(android.os.Build.VERSION.SDK_INT>=28) android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES else android.content.pm.PackageManager.GET_SIGNATURES
                            val current=packageManager.getPackageInfo(packageName,flags)
                            val next=requireNotNull(packageManager.getPackageArchiveInfo(file.path,flags))
                            require(next.packageName==packageName)
                            if(android.os.Build.VERSION.SDK_INT>=28){
                                val active=requireNotNull(current.signingInfo).apkContentsSigners.single()
                                val signing=requireNotNull(next.signingInfo)
                                require(!signing.hasMultipleSigners() && signing.signingCertificateHistory.contains(active))
                                require(next.longVersionCode>current.longVersionCode)
                            }else{
                                require(current.signatures!!.single()==next.signatures!!.single())
                                require(next.versionCode>current.versionCode)
                            }
                        }
                        verifyUpdate()
                        val uri=androidx.core.content.FileProvider.getUriForFile(this,packageName+".updates",file)
                        startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW)
                            .setDataAndType(uri,"application/vnd.android.package-archive")
                            .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        result.success(null)
                    } catch (_:Exception) { result.error("install","Cannot open installer",null) }
                }
                "takePack" -> readPack(result)
                "playCue" -> {
                    try {playCue(call.arguments as ByteArray);result.success(null)}
                    catch(_:Exception){result.error("audio","Cannot play sound",null)}
                }
                "seal", "unseal" -> {
                    try {
                        result.success(Vault.transform(call.method == "seal", call.arguments as ByteArray))
                    } catch (_: Exception) { result.error("credential", "Local storage unavailable", null) }
                }
                "voiceService" -> {
                    val intent = android.content.Intent(this, VoiceService::class.java)
                    val mode = call.arguments as? Int ?: 0
                    try {
                        if (mode == 0) stopService(intent) else {
                            intent.putExtra("mic",mode == 2)
                            if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(intent)
                            else startService(intent)
                        }
                        result.success(null)
                    } catch (_: Exception) { result.error("voice", "Cannot start foreground service",null) }
                }
                "noise" -> {
                    val mode=(call.arguments as Int).coerceIn(0,2)
                    mic.configure(mode)
                    mic.enabled=mode!=0
                    result.success(null)
                }
                "boardStop" -> { mic.stopPad(); result.success(null) }
                "boardStatus" -> result.success(intArrayOf(0,0,if(mic.playing()) 1 else 0,0))
                "boardVolume" -> {
                    mic.padVolume = (call.arguments as Int).coerceIn(0,100)*.01f
                    result.success(null)
                }
                "boardPlay" -> {
                    val pcm = call.arguments as? ByteArray
                    if (pcm == null || pcm.size !in 2..1440000 || pcm.size % 2 != 0)
                        result.error("pcm", "Invalid clip", null)
                    else { mic.play(pcm); result.success(null) }
                }
                "noiseStatus" -> result.success(listOf(mic.status(),mic.cost()))
                "threshold" -> {
                    val db=(call.arguments as Int).coerceIn(-60,-24)
                    mic.threshold=(32768*Math.pow(10.0,db/20.0)).toFloat()
                    result.success(null)
                }
                "gate" -> { mic.gate = call.arguments == true; result.success(null) }
                "mix" -> {
                    val apm = FlutterWebRTCPlugin.sharedSingleton?.audioProcessingController
                    val values = call.arguments as? List<*>
                    val a = values?.getOrNull(0) as? Int
                    val b = values?.getOrNull(1) as? Int
                    if (apm == null || a == null || b == null || a !in 0..1000 || b !in 0..300) {
                        result.error("unavailable", "Invalid audio configuration", null)
                        return@setMethodCallHandler
                    }
                    if (apm !== controller) {
                        detachAudio()
                        apm.capturePostProcessing.addProcessor(mic)
                        apm.renderPreProcessing.addProcessor(output)
                        controller = apm
                    }
                    mic.scale = a / 100f
                    output.scale = b / 100f
                    result.success(null)
                }
                "levels" -> result.success(listOf(mic.read(), output.read()))
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (android.os.Build.VERSION.SDK_INT >= 31) callRoute?.release()
        callRoute = null
        stopWatchingNetwork()
        callChannel?.setStreamHandler(null)
        callChannel = null
        cue?.release()
        cue=null
        stopService(android.content.Intent(this, VoiceService::class.java))
        mic.stopPad()
        channel?.setMethodCallHandler(null)
        detachAudio()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
