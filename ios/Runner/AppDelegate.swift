import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let synthesizer = AVSpeechSynthesizer()
  private var speechRate: Float = AVSpeechUtteranceDefaultSpeechRate

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.hisabsathi.hisab_sathi/tts",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        switch call.method {
        case "getVoicesInfo":
          let voices = AVSpeechSynthesisVoice.speechVoices()
          let neSupported = voices.contains { $0.language.lowercased().hasPrefix("ne") }
          let enSupported = voices.contains { $0.language.lowercased().hasPrefix("en") }
          let locales = Array(Set(voices.map { $0.language })).sorted()
          result([
            "ready": true,
            "nepaliSupported": neSupported,
            "englishSupported": enSupported,
            "locales": locales,
          ])
        case "setSpeechRate":
          if let args = call.arguments as? [String: Any],
             let multiplier = args["rate"] as? Double {
            let clamped = max(0.5, min(1.5, multiplier))
            self.speechRate = Float(clamped) * AVSpeechUtteranceDefaultSpeechRate
          }
          result(true)
        case "speak":
          guard let args = call.arguments as? [String: Any],
                let text = args["text"] as? String,
                !text.isEmpty else {
            result(["spoken": false, "reason": "empty_text"])
            return
          }
          let lang = (args["language"] as? String) ?? "en"
          let voices = AVSpeechSynthesisVoice.speechVoices()
          let voice: AVSpeechSynthesisVoice?
          if lang.hasPrefix("ne") {
            voice = voices.first { $0.language.lowercased().hasPrefix("ne") }
            if voice == nil {
              result(["spoken": false, "reason": "nepali_voice_unavailable"])
              return
            }
          } else {
            voice = AVSpeechSynthesisVoice(language: "en-US")
          }
          self.synthesizer.stopSpeaking(at: .immediate)
          let utterance = AVSpeechUtterance(string: text)
          utterance.voice = voice
          utterance.rate = self.speechRate
          self.synthesizer.speak(utterance)
          result(["spoken": true, "locale": voice?.language ?? "en-US"])
        case "stop":
          self.synthesizer.stopSpeaking(at: .immediate)
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
