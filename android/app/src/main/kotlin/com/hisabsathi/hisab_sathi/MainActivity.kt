package com.hisabsathi.hisab_sathi

import android.os.Bundle
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val channelName = "com.hisabsathi.hisab_sathi/tts"
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var speechRate = 0.95f

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (tts == null) {
            tts = TextToSpeech(this, this)
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getVoicesInfo" -> {
                        val engine = tts
                        if (!ttsReady || engine == null) {
                            result.success(
                                mapOf(
                                    "ready" to false,
                                    "nepaliSupported" to false,
                                    "englishSupported" to false,
                                    "locales" to emptyList<String>(),
                                )
                            )
                            return@setMethodCallHandler
                        }
                        val neStatus = engine.isLanguageAvailable(Locale("ne", "NP"))
                        val neBaseStatus = engine.isLanguageAvailable(Locale("ne"))
                        val enStatus = engine.isLanguageAvailable(Locale.US)
                        val neOk = neStatus >= TextToSpeech.LANG_AVAILABLE ||
                            neBaseStatus >= TextToSpeech.LANG_AVAILABLE
                        val enOk = enStatus >= TextToSpeech.LANG_AVAILABLE
                        val localeTags = engine.availableLanguages
                            ?.map { it.toLanguageTag() }
                            ?.sorted()
                            ?: emptyList()
                        result.success(
                            mapOf(
                                "ready" to true,
                                "nepaliSupported" to neOk,
                                "englishSupported" to enOk,
                                "locales" to localeTags,
                            )
                        )
                    }

                    "setSpeechRate" -> {
                        val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                        speechRate = rate.coerceIn(0.4f, 1.8f)
                        tts?.setSpeechRate(speechRate)
                        result.success(true)
                    }

                    "speak" -> {
                        val engine = tts
                        val text = call.argument<String>("text") ?: ""
                        val language = call.argument<String>("language") ?: "en"
                        if (!ttsReady || engine == null || text.isBlank()) {
                            result.success(mapOf("spoken" to false, "reason" to "engine_unavailable"))
                            return@setMethodCallHandler
                        }
                        val targetLocale = if (language.startsWith("ne")) {
                            Locale("ne", "NP")
                        } else {
                            Locale("en", "US")
                        }
                        val availability = engine.isLanguageAvailable(targetLocale)
                        if (language.startsWith("ne") && availability < TextToSpeech.LANG_AVAILABLE) {
                            result.success(
                                mapOf(
                                    "spoken" to false,
                                    "reason" to "nepali_voice_unavailable",
                                )
                            )
                            return@setMethodCallHandler
                        }
                        engine.language = targetLocale
                        engine.setSpeechRate(speechRate)
                        val utteranceId = "hs-${System.currentTimeMillis()}"
                        engine.speak(text, TextToSpeech.QUEUE_FLUSH, Bundle.EMPTY, utteranceId)
                        result.success(mapOf("spoken" to true, "locale" to targetLocale.toLanguageTag()))
                    }

                    "stop" -> {
                        tts?.stop()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onInit(status: Int) {
        ttsReady = (status == TextToSpeech.SUCCESS)
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
