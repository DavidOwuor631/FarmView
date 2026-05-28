import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Service that handles local, offline Text-to-Speech (TTS) output.
/// Configured for slower, clear speech targeting users with visual impairments.
class TtsService {
  final FlutterTts _flutterTts = FlutterTts();
  bool _isInitialized = false;
  bool _useMockTts = false;
  String _activeLanguage = 'en-US';

  bool get isInitialized => _isInitialized;
  String get activeLanguage => _activeLanguage;
  bool get useMockTts => _useMockTts;

  /// Initializes the TTS engine with a Swahili default and English fallback.
  /// Sets a slow speech rate (0.45) for high intelligibility.
  Future<void> init() async {
    try {
      if (kIsWeb) {
        // Simple fallback for web
        await _flutterTts.setLanguage("en-US");
        await _flutterTts.setSpeechRate(0.45);
        _activeLanguage = "en-US";
        _isInitialized = true;
        return;
      }

      // Configure speech rate: 0.4 to 0.5 is highly intelligible for visually impaired users.
      await _flutterTts.setSpeechRate(0.45);
      await _flutterTts.setVolume(1.0);
      await _flutterTts.setPitch(1.0);

      // Check language availability.
      // Swahili (Kenya) is the primary targeted language.
      bool hasSwKe = await _flutterTts.isLanguageAvailable("sw-KE");
      bool hasSw = await _flutterTts.isLanguageAvailable("sw");

      if (hasSwKe) {
        await _flutterTts.setLanguage("sw-KE");
        _activeLanguage = "sw-KE";
      } else if (hasSw) {
        await _flutterTts.setLanguage("sw");
        _activeLanguage = "sw";
      } else {
        // Fallback to English
        await _flutterTts.setLanguage("en-US");
        _activeLanguage = "en-US";
      }

      _isInitialized = true;
      debugPrint("TTS Initialized successfully with language: $_activeLanguage");
    } on MissingPluginException catch (e) {
      // Catch platform-specific unavailability (e.g. Linux desktop)
      debugPrint("TtsService: TTS not supported on this platform ($e). Falling back to console-print mode.");
      _useMockTts = true;
      _activeLanguage = "sw-KE (Simulated)";
      _isInitialized = true;
    } catch (e) {
      debugPrint("Fatal error initializing TTS: $e");
      _isInitialized = false;
      rethrow;
    }
  }

  /// Speaks the provided [text] audibly.
  /// If TTS is not initialized, it attempts initialization first.
  Future<void> speak(String text) async {
    debugPrint("TtsService SPEAK: \"$text\"");
    if (!_isInitialized) {
      try {
        await init();
      } catch (e) {
        debugPrint("Speak failed: TTS could not be initialized: $e");
        return;
      }
    }
    if (_useMockTts) {
      // Platform channel is not available. Suppress exception and print to console instead.
      return;
    }
    try {
      await _flutterTts.speak(text);
    } catch (e) {
      debugPrint("TtsService: Failed to speak: $e");
    }
  }

  /// Stops any current speech.
  Future<void> stop() async {
    if (_useMockTts) return;
    try {
      await _flutterTts.stop();
    } catch (e) {
      debugPrint("TtsService: Failed to stop speech: $e");
    }
  }
}
