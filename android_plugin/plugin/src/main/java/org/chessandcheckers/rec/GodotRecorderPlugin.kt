package org.chessandcheckers.rec

import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import android.view.PixelCopy
import android.view.Surface
import androidx.annotation.NonNull
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONArray
import java.io.File

/**
 * Grava a partida em vídeo, para o relato de erro (`autoload/match_recorder.gd`).
 *
 * Copia a superfície do próprio jogo (`PixelCopy`), e não a tela do aparelho: por
 * isso não pede permissão nenhuma, e notificação ou outro app nunca aparecem.
 *
 * O vídeo sai em pedaços de [SEGMENT_MS]. Um MP4 só abre depois de fechado, então
 * um arquivo único se perderia inteiro se o app morresse; em pedaços, perde-se o
 * último. Girar a tela também abre um pedaço novo, porque o codec tem tamanho
 * fixo. Só os últimos [KEEP_MS] ficam: os pedaços mais antigos são apagados.
 *
 * Tudo roda numa thread própria: uma falha aqui para a gravação, nunca o jogo.
 */
class GodotRecorderPlugin(godot: Godot) : GodotPlugin(godot) {

    private val thread = HandlerThread("cascapp-rec").apply { start() }
    private val handler = Handler(thread.looper)

    // Daqui para baixo, só a thread da gravação mexe.
    private var dir: File? = null
    private var paused = false
    private var generation = 0
    private var bitmap: Bitmap? = null
    private var segment: Segment? = null
    // Os pedaços fechados, do mais antigo ao mais novo, com a duração de cada um.
    private val parts = ArrayDeque<Pair<File, Long>>()
    private var frames = 0
    private var costMs = 0L

    @NonNull
    override fun getPluginName() = "GodotRecorder"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(CUT)

    /** Começa uma gravação nova em [path] (pasta absoluta), apagando a anterior. */
    @UsedByGodot
    fun start(path: String) {
        handler.post {
            halt()
            val folder = File(path)
            folder.deleteRecursively()
            if (!folder.mkdirs()) return@post
            dir = folder
            frames = 0
            costMs = 0
            tick(generation)
        }
    }

    /** Para de gravar. Os pedaços ficam na pasta até o próximo [start]. */
    @UsedByGodot
    fun stop() {
        handler.post { halt() }
    }

    /**
     * Fecha o pedaço em curso e emite `recording_cut` com os caminhos de todos, do
     * mais antigo ao mais novo, numa lista JSON. A gravação continua.
     */
    @UsedByGodot
    fun cut() {
        handler.post {
            closeSegment()
            emitSignal(CUT, JSONArray(parts.map { it.first.absolutePath }).toString())
        }
    }

    // Em segundo plano não há superfície; o pedaço fecha para não virar um vídeo
    // com um buraco do tamanho da ausência.
    override fun onMainPause() {
        handler.post {
            paused = true
            closeSegment()
        }
    }

    override fun onMainResume() {
        handler.post { paused = false }
    }

    private fun halt() {
        generation++
        closeSegment()
        if (frames > 0) Log.i(TAG, "gravação: $frames quadros, ${costMs / frames} ms por quadro")
        frames = 0
        dir = null
        parts.clear()
        bitmap = null
    }

    private fun tick(mine: Int) {
        if (mine != generation) return
        val began = SystemClock.elapsedRealtime()
        val view = godot.renderView?.view
        if (paused || view == null || view.width == 0 || view.height == 0 || !view.holder.surface.isValid) {
            handler.postDelayed({ tick(mine) }, FRAME_MS)
            return
        }
        // Múltiplos de 16: há codec que recusa ou entorta outro tamanho.
        val scale = minOf(1f, LONG_SIDE.toFloat() / maxOf(view.width, view.height))
        val width = maxOf(16, (view.width * scale).toInt() / 16 * 16)
        val height = maxOf(16, (view.height * scale).toInt() / 16 * 16)
        val target = bitmap?.takeIf { it.width == width && it.height == height }
            ?: Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also { bitmap = it }
        try {
            PixelCopy.request(view, target, { result ->
                if (mine == generation) {
                    if (result == PixelCopy.SUCCESS && !paused) encode(target)
                    val spent = SystemClock.elapsedRealtime() - began
                    handler.postDelayed({ tick(mine) }, maxOf(1L, FRAME_MS - spent))
                }
            }, handler)
        } catch (_: IllegalArgumentException) {
            // A superfície sumiu entre a conferência e o pedido.
            handler.postDelayed({ tick(mine) }, FRAME_MS)
        }
    }

    private fun encode(frame: Bitmap) {
        val folder = dir ?: return
        try {
            val now = SystemClock.elapsedRealtime()
            val open = segment
            if (open != null &&
                (open.width != frame.width || open.height != frame.height || now - open.startedAt >= SEGMENT_MS)
            ) closeSegment()
            val into = segment ?: Segment(File(folder, "$now$PART"), frame.width, frame.height, now)
                .also { segment = it }
            val began = SystemClock.elapsedRealtime()
            into.write(frame)
            costMs += SystemClock.elapsedRealtime() - began
            frames++
        } catch (error: Exception) {
            Log.w(TAG, "gravação parou", error)
            generation++
            closeSegment()
        }
    }

    private fun closeSegment() {
        val done = segment ?: return
        segment = null
        val video = done.close() ?: return
        parts.addLast(video to SystemClock.elapsedRealtime() - done.startedAt)
        var total = parts.sumOf { it.second }
        while (total - parts.first().second >= KEEP_MS) {
            val (file, length) = parts.removeFirst()
            total -= length
            file.delete()
        }
    }

    /** Um MP4 em curso. Enquanto aberto chama-se `.part`; fechado, `.mp4`. */
    private class Segment(val file: File, val width: Int, val height: Int, val startedAt: Long) {
        private val codec = MediaCodec.createEncoderByType(MIME)
        private var muxer: MediaMuxer? = null
        private var track = -1
        private var surface: Surface? = null
        private var firstUs = -1L
        private val info = MediaCodec.BufferInfo()

        init {
            try {
                codec.configure(MediaFormat.createVideoFormat(MIME, width, height).apply {
                    setInteger(
                        MediaFormat.KEY_COLOR_FORMAT,
                        MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
                    )
                    setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE)
                    // Sem taxa constante, o codec do Galaxy A16 ignora a pedida e o
                    // vídeo sai 4 vezes maior. Quem não aceita fica no modo padrão.
                    val constant = MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR
                    val can = codec.codecInfo.getCapabilitiesForType(MIME).encoderCapabilities
                    if (can.isBitrateModeSupported(constant)) {
                        setInteger(MediaFormat.KEY_BITRATE_MODE, constant)
                    }
                    setInteger(MediaFormat.KEY_FRAME_RATE, (1000 / FRAME_MS).toInt())
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 10)
                }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                surface = codec.createInputSurface()
                codec.start()
                muxer = MediaMuxer(file.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            } catch (error: Exception) {
                surface?.release()
                codec.release()
                throw error
            }
        }

        // Pela superfície de entrada do codec: a GPU converte a cor. Convertendo
        // aqui, pixel a pixel, um Galaxy A16 gastava metade de um núcleo.
        fun write(frame: Bitmap) {
            drain(false)
            val into = surface ?: return
            val canvas = into.lockHardwareCanvas()
            try {
                canvas.drawBitmap(frame, 0f, 0f, null)
            } finally {
                into.unlockCanvasAndPost(canvas)
            }
        }

        private fun drain(toEnd: Boolean) {
            val out = muxer ?: return
            val deadline = SystemClock.elapsedRealtime() + CLOSE_MS
            while (true) {
                val index = codec.dequeueOutputBuffer(info, if (toEnd) WAIT_US else 0)
                if (index == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (!toEnd || SystemClock.elapsedRealtime() > deadline) return
                } else if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = out.addTrack(codec.outputFormat)
                    out.start()
                } else if (index >= 0) {
                    val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (!config && info.size > 0 && track >= 0) {
                        // A hora vem do relógio do sistema; o vídeo começa no zero.
                        if (firstUs < 0) firstUs = info.presentationTimeUs
                        info.presentationTimeUs -= firstUs
                        out.writeSampleData(track, codec.getOutputBuffer(index)!!, info)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }

        /** Fecha o arquivo e o devolve. Nulo quando não sobrou vídeo que abra. */
        fun close(): File? {
            var good = false
            try {
                codec.signalEndOfInputStream()
                drain(true)
                // Fechado antes do primeiro quadro sair do codec, o MP4 fica vazio.
                if (firstUs >= 0) {
                    muxer?.stop()
                    good = true
                }
            } catch (error: Exception) {
                Log.w(TAG, "pedaço perdido", error)
            }
            try { muxer?.release() } catch (_: Exception) { }
            muxer = null
            try { codec.release() } catch (_: Exception) { }
            surface?.release()
            if (!good) {
                file.delete()
                return null
            }
            val video = File(file.parentFile, file.name.removeSuffix(PART) + DONE)
            return video.takeIf { file.renameTo(it) }
        }
    }

    companion object {
        private const val TAG = "GodotRecorder"
        private val CUT = SignalInfo("recording_cut", String::class.java)
        private const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC
        private const val PART = ".part"
        private const val DONE = ".mp4"
        private const val LONG_SIDE = 640
        private const val FRAME_MS = 125L
        private const val BIT_RATE = 300_000
        private const val SEGMENT_MS = 30_000L
        private const val KEEP_MS = 120_000L
        private const val WAIT_US = 10_000L
        private const val CLOSE_MS = 500L
    }
}
