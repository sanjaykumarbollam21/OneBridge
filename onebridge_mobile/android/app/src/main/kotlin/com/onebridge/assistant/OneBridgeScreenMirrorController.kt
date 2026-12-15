package com.onebridge.assistant

import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjection
import android.os.Build
import android.util.DisplayMetrics
import android.view.WindowManager
import org.webrtc.DataChannel
import org.webrtc.DefaultVideoDecoderFactory
import org.webrtc.DefaultVideoEncoderFactory
import org.webrtc.EglBase
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.MediaStream
import org.webrtc.PeerConnection
import org.webrtc.PeerConnectionFactory
import org.webrtc.RtpReceiver
import org.webrtc.ScreenCapturerAndroid
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import org.webrtc.SurfaceTextureHelper
import org.webrtc.VideoCapturer
import org.webrtc.VideoSource
import org.webrtc.VideoTrack

/**
 * Coordinates MediaProjection screen capture and view-only LAN P2P WebRTC streaming.
 * Uses an empty ICE server list (host/LAN candidates only) and zero remote-control channels.
 */
object OneBridgeScreenMirrorController {

    private var factoryInitialized = false
    private val lock = Any()

    private var appContextRef: Context? = null
    private var activeSessionId: String? = null
    private var activePeerName: String = "Windows PC"
    private var eglBase: EglBase? = null
    private var factory: PeerConnectionFactory? = null
    private var peerConnection: PeerConnection? = null
    private var surfaceTextureHelper: SurfaceTextureHelper? = null
    private var videoCapturer: VideoCapturer? = null
    private var videoSource: VideoSource? = null
    private var videoTrack: VideoTrack? = null

    fun isActive(): Boolean = synchronized(lock) { activeSessionId != null }

    fun currentSessionId(): String? = synchronized(lock) { activeSessionId }

    /**
     * Allow only local LAN host candidates (never TURN relay or public srflx).
     */
    fun isLocalLanIceCandidate(candidateSdp: String): Boolean {
        val trimmed = candidateSdp.trim()
        if (trimmed.isEmpty()) return false
        val parts = trimmed.split(Regex("\\s+"))
        val typIndex = parts.indexOf("typ")
        if (typIndex >= 0 && typIndex + 1 < parts.size) {
            val candType = parts[typIndex + 1].lowercase()
            if (candType != "host") {
                return false
            }
        }
        return true
    }

    /**
     * Computes scaled even capture dimensions capped at maxWidth while maintaining aspect ratio.
     */
    fun computeScaledCaptureSize(screenWidth: Int, screenHeight: Int, maxWidth: Int = 720): Pair<Int, Int> {
        val w = screenWidth.coerceAtLeast(360)
        val h = screenHeight.coerceAtLeast(640)
        val scale = if (w > maxWidth) maxWidth.toFloat() / w.toFloat() else 1.0f
        val targetW = ((w * scale).toInt() / 2) * 2
        val targetH = ((h * scale).toInt() / 2) * 2
        return targetW.coerceAtLeast(360) to targetH.coerceAtLeast(640)
    }

    fun beginMediaProjectionSession(
        appContext: Context,
        sessionId: String,
        peerName: String,
        projectionData: Intent,
    ) {
        stopActiveMirror("replaced", stopServiceToo = false)

        synchronized(lock) {
            appContextRef = appContext.applicationContext
            activeSessionId = sessionId
            activePeerName = peerName

            if (!factoryInitialized) {
                PeerConnectionFactory.initialize(
                    PeerConnectionFactory.InitializationOptions.builder(appContext.applicationContext)
                        .setEnableInternalTracer(false)
                        .createInitializationOptions(),
                )
                factoryInitialized = true
            }

            val egl = EglBase.create()
            eglBase = egl

            val pcf = PeerConnectionFactory.builder()
                .setVideoEncoderFactory(DefaultVideoEncoderFactory(egl.eglBaseContext, true, true))
                .setVideoDecoderFactory(DefaultVideoDecoderFactory(egl.eglBaseContext))
                .createPeerConnectionFactory()
            factory = pcf

            val rtcConfig = PeerConnection.RTCConfiguration(emptyList()).apply {
                sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
                continualGatheringPolicy = PeerConnection.ContinualGatheringPolicy.GATHER_ONCE
            }

            val pc = pcf.createPeerConnection(
                rtcConfig,
                object : PeerConnection.Observer {
                    override fun onIceCandidate(candidate: IceCandidate?) {
                        if (candidate == null) return
                        if (!isLocalLanIceCandidate(candidate.sdp)) return
                        val sid = synchronized(lock) { activeSessionId } ?: return
                        OneBridgeNativeBridge.emitEvent(
                            "screen_mirror_ice",
                            mapOf(
                                "session_id" to sid,
                                "candidate" to candidate.sdp,
                                "sdpMid" to candidate.sdpMid,
                                "sdpMLineIndex" to candidate.sdpMLineIndex,
                            ),
                        )
                    }

                    override fun onIceConnectionChange(newState: PeerConnection.IceConnectionState?) {
                        if (newState == PeerConnection.IceConnectionState.FAILED ||
                            newState == PeerConnection.IceConnectionState.CLOSED
                        ) {
                            stopActiveMirror("webrtc_closed", stopServiceToo = true)
                        }
                    }

                    override fun onDataChannel(dc: DataChannel?) {
                        // Strictly view-only: immediately close any inbound control channel
                        dc?.close()
                    }

                    override fun onSignalingChange(newState: PeerConnection.SignalingState?) {}
                    override fun onIceConnectionReceivingChange(receiving: Boolean) {}
                    override fun onIceGatheringChange(newState: PeerConnection.IceGatheringState?) {}
                    override fun onIceCandidatesRemoved(candidates: Array<out IceCandidate>?) {}
                    override fun onAddStream(stream: MediaStream?) {}
                    override fun onRemoveStream(stream: MediaStream?) {}
                    override fun onRenegotiationNeeded() {}
                    override fun onAddTrack(receiver: RtpReceiver?, streams: Array<out MediaStream>?) {}
                },
            )
            if (pc == null) {
                stopActiveMirror("peer_connection_failed", stopServiceToo = true)
                return
            }
            peerConnection = pc

            val (capW, capH) = resolveScreenSize(appContext.applicationContext)
            val textureHelper = SurfaceTextureHelper.create("OneBridgeScreenCapture", egl.eglBaseContext)
            surfaceTextureHelper = textureHelper

            val capturer = ScreenCapturerAndroid(
                projectionData,
                object : MediaProjection.Callback() {
                    override fun onStop() {
                        stopActiveMirror("system_revoked", stopServiceToo = true)
                    }
                },
            )
            videoCapturer = capturer

            val source = pcf.createVideoSource(capturer.isScreencast)
            videoSource = source
            capturer.initialize(textureHelper, appContext.applicationContext, source.capturerObserver)
            capturer.startCapture(capW, capH, 15)

            val track = pcf.createVideoTrack("ONEBRIDGE_SCREEN_V0", source)
            track.setEnabled(true)
            videoTrack = track
            pc.addTrack(track, listOf("ONEBRIDGE_SCREEN_STREAM"))

            val offerConstraints = MediaConstraints().apply {
                mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveVideo", "false"))
                mandatory.add(MediaConstraints.KeyValuePair("OfferToReceiveAudio", "false"))
            }
            pc.createOffer(
                object : SdpObserver {
                    override fun onCreateSuccess(desc: SessionDescription?) {
                        if (desc == null) return
                        pc.setLocalDescription(
                            object : SdpObserver {
                                override fun onSetSuccess() {
                                    OneBridgeNativeBridge.emitEvent(
                                        "screen_mirror_offer",
                                        mapOf(
                                            "session_id" to sessionId,
                                            "sdp" to desc.description,
                                            "type" to "offer",
                                        ),
                                    )
                                }

                                override fun onSetFailure(err: String?) {
                                    stopActiveMirror("offer_set_failed", stopServiceToo = true)
                                }

                                override fun onCreateSuccess(p0: SessionDescription?) {}
                                override fun onCreateFailure(p0: String?) {}
                            },
                            desc,
                        )
                    }

                    override fun onCreateFailure(err: String?) {
                        stopActiveMirror("offer_create_failed", stopServiceToo = true)
                    }

                    override fun onSetSuccess() {}
                    override fun onSetFailure(p0: String?) {}
                },
                offerConstraints,
            )

            OneBridgeNativeBridge.emitEvent(
                "screen_mirror_started",
                mapOf("session_id" to sessionId, "peer_name" to peerName, "view_only" to true),
            )
        }
    }

    fun applyRemoteAnswer(sessionId: String, sdp: String): Boolean {
        val pc = synchronized(lock) {
            if (activeSessionId != sessionId) null else peerConnection
        } ?: return false
        val answer = SessionDescription(SessionDescription.Type.ANSWER, sdp)
        pc.setRemoteDescription(
            object : SdpObserver {
                override fun onSetSuccess() {}
                override fun onSetFailure(err: String?) {
                    stopActiveMirror("answer_failed", stopServiceToo = true)
                }

                override fun onCreateSuccess(p0: SessionDescription?) {}
                override fun onCreateFailure(p0: String?) {}
            },
            answer,
        )
        return true
    }

    fun addRemoteIceCandidate(sessionId: String, candidate: String, sdpMid: String?, sdpMLineIndex: Int): Boolean {
        if (!isLocalLanIceCandidate(candidate)) return false
        val pc = synchronized(lock) {
            if (activeSessionId != sessionId) null else peerConnection
        } ?: return false
        return pc.addIceCandidate(IceCandidate(sdpMid ?: "0", sdpMLineIndex, candidate))
    }

    fun stopActiveMirror(reason: String, stopServiceToo: Boolean = true) {
        val endedSessionId: String?
        val ctx: Context?
        synchronized(lock) {
            endedSessionId = activeSessionId
            ctx = appContextRef
            activeSessionId = null

            try {
                videoCapturer?.stopCapture()
            } catch (_: Throwable) {
            }
            try {
                videoCapturer?.dispose()
            } catch (_: Throwable) {
            }
            videoCapturer = null

            try {
                videoTrack?.dispose()
            } catch (_: Throwable) {
            }
            videoTrack = null

            try {
                videoSource?.dispose()
            } catch (_: Throwable) {
            }
            videoSource = null

            try {
                surfaceTextureHelper?.dispose()
            } catch (_: Throwable) {
            }
            surfaceTextureHelper = null

            try {
                peerConnection?.close()
                peerConnection?.dispose()
            } catch (_: Throwable) {
            }
            peerConnection = null

            try {
                factory?.dispose()
            } catch (_: Throwable) {
            }
            factory = null

            try {
                eglBase?.release()
            } catch (_: Throwable) {
            }
            eglBase = null
        }

        if (stopServiceToo && ctx != null) {
            try {
                ctx.stopService(Intent(ctx, OneBridgeScreenMirrorService::class.java))
            } catch (_: Throwable) {
            }
        }

        if (endedSessionId != null) {
            OneBridgeNativeBridge.emitEvent(
                "screen_mirror_stopped",
                mapOf("session_id" to endedSessionId, "reason" to reason),
            )
        }
    }

    private fun resolveScreenSize(context: Context): Pair<Int, Int> {
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        return if (wm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.currentWindowMetrics.bounds
            computeScaledCaptureSize(bounds.width(), bounds.height())
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm?.defaultDisplay?.getRealMetrics(dm)
            computeScaledCaptureSize(dm.widthPixels, dm.heightPixels)
        }
    }
}
