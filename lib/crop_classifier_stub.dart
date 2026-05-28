import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

/// Web-compatible stub implementation of CropClassifier that does not depend on dart:ffi or tflite_flutter.
class CropClassifierImpl {
  bool get isModelLoaded => false;
  bool get useMockInference => true;
  String? get loadError => "TFLite haiauniwi kwenye Vivinjari vya Wavuti (FFI is unavailable). Hali ya kuiga imewashwa.";

  /// Web dummy loader.
  Future<void> loadModel() async {
    debugPrint("CropClassifierWeb: Loaded simulation model for Web platform.");
  }

  /// Runs simulated web inference.
  Future<Map<String, dynamic>> classifyImage(CameraImage? cameraImage) async {
    // Simulate web inference latency (200ms)
    await Future.delayed(const Duration(milliseconds: 200));

    // Choose class index dynamically based on time
    final selectedIndex = DateTime.now().millisecond % 5;
    
    final Map<int, String> cropClasses = {
      0: "Mahindi weusi wenye afya",
      1: "Ugonjwa wa Maize Lethal Necrosis",
      2: "Nyanya zenye afya",
      3: "Ugonjwa wa Baka Choto kwenye Nyanya",
      4: "Kwekwe hatari",
    };

    return {
      'success': true,
      'index': selectedIndex,
      'label': cropClasses[selectedIndex]!,
      'confidence': 0.88,
    };
  }

  /// No-op clean up on Web.
  void close() {}
}
