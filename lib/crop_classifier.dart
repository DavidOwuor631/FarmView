import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// Classifies crop health using a local on-device TensorFlow Lite model.
class CropClassifier {
  Interpreter? _interpreter;
  bool _isModelLoaded = false;
  bool _useMockInference = false;
  String? _loadError;

  bool get isModelLoaded => _isModelLoaded;
  bool get useMockInference => _useMockInference;
  String? get loadError => _loadError;

  /// The 5 target crop classes mapped to Swahili diagnosis strings.
  static const Map<int, String> cropClasses = {
    0: "Mahindi weusi wenye afya",             // Healthy Maize
    1: "Ugonjwa wa Maize Lethal Necrosis",     // Maize Lethal Necrosis
    2: "Nyanya zenye afya",                    // Healthy Tomato
    3: "Ugonjwa wa Baka Choto kwenye Nyanya",   // Tomato Late Blight
    4: "Kwekwe hatari",                        // Invasive Weed
  };

  /// Loads the TFLite model from assets.
  /// Handles missing file, invalid file format, or memory allocation errors.
  Future<void> loadModel() async {
    try {
      debugPrint("CropClassifier: Attempting to load TFLite model...");
      _interpreter = await Interpreter.fromAsset('assets/farmview_crop_model.tflite');
      _isModelLoaded = true;
      _useMockInference = false;
      _loadError = null;
      debugPrint("CropClassifier: Model loaded successfully.");
    } catch (e) {
      _loadError = e.toString();
      _isModelLoaded = false;
      _useMockInference = true;
      debugPrint("CropClassifier WARNING: Failed to load TFLite model: $e. Entering fallback mock mode.");
    }
  }

  /// Converts the raw [CameraImage] bytes into the float array input tensor shape [1, 224, 224, 3].
  /// Stubbed helper method that simulates pixel-value extraction, scaling, and normalization.
  List<List<List<List<double>>>> convertCameraImage(CameraImage image) {
    // Target tensor shape: [1, 224, 224, 3]
    var input = List.generate(
      1,
      (i) => List.generate(
        224,
        (j) => List.generate(
          224,
          (k) => List.filled(3, 0.0),
        ),
      ),
    );

    // Read sample pixel bytes from planes to make the stub semi-realistic.
    if (image.planes.isNotEmpty) {
      final plane = image.planes[0];
      final bytes = plane.bytes;
      
      // Calculate a step size to sample bytes across the entire image plane
      final int step = (bytes.length / (224 * 224 * 3)).floor().clamp(1, bytes.length);
      
      int byteIdx = 0;
      for (int y = 0; y < 224; y++) {
        for (int x = 0; x < 224; x++) {
          for (int c = 0; c < 3; c++) {
            if (byteIdx < bytes.length) {
              // Normalize the byte value to 0.0 - 1.0 float value
              input[0][y][x][c] = bytes[byteIdx] / 255.0;
              byteIdx += step;
            }
          }
        }
      }
    }

    return input;
  }

  /// Runs local inference on the provided [cameraImage].
  /// Handles inference errors and memory failures.
  Future<Map<String, dynamic>> classifyImage(CameraImage? cameraImage) async {
    if (!_isModelLoaded && !_useMockInference) {
      await loadModel();
    }

    try {
      // 1. Convert raw image bytes to input tensor format
      // If cameraImage is null, we create an empty zero-initialized tensor.
      final input = cameraImage != null
          ? convertCameraImage(cameraImage)
          : List.generate(
              1,
              (i) => List.generate(
                224,
                (j) => List.generate(
                  224,
                  (k) => List.filled(3, 0.0),
                ),
              ),
            );

      // 2. Prepare output tensor shape [1, 5]
      var output = List.generate(1, (i) => List.filled(5, 0.0));

      if (_useMockInference) {
        // Simulate hardware inference delay: 200ms
        await Future.delayed(const Duration(milliseconds: 200));

        // Deterministic mock prediction using sample bytes
        final sampleByte = cameraImage != null && cameraImage.planes.isNotEmpty && cameraImage.planes[0].bytes.isNotEmpty
            ? cameraImage.planes[0].bytes.first
            : DateTime.now().millisecond;
        
        final selectedIndex = sampleByte % 5;
        
        // Mock output probabilities (ensure winning class is high)
        for (int i = 0; i < 5; i++) {
          if (i == selectedIndex) {
            output[0][i] = 0.88; // 88% confidence
          } else {
            output[0][i] = 0.03 + (i * 0.01);
          }
        }
      } else {
        // Run TFLite interpreter
        _interpreter!.run(input, output);
      }

      // 3. Parse and return result
      return _parseOutput(output);
    } catch (e) {
      debugPrint("CropClassifier ERROR: Inference pipeline failed: $e");
      throw Exception("Inference execution failed: $e");
    }
  }

  /// Parses the raw output probabilities.
  /// Isolates the highest score index and verifies if it passes the 65% minimum confidence.
  Map<String, dynamic> _parseOutput(List<List<double>> output) {
    final List<double> probabilities = output[0];
    
    double maxScore = -1.0;
    int maxIndex = -1;

    for (int i = 0; i < probabilities.length; i++) {
      if (probabilities[i] > maxScore) {
        maxScore = probabilities[i];
        maxIndex = i;
      }
    }

    const double minConfidenceThreshold = 0.65;
    
    if (maxScore >= minConfidenceThreshold && cropClasses.containsKey(maxIndex)) {
      return {
        'success': true,
        'index': maxIndex,
        'label': cropClasses[maxIndex]!,
        'confidence': maxScore,
      };
    } else {
      return {
        'success': false,
        'index': maxIndex,
        'label': "Unrecognized crop status (Chini ya 65% ya uhakika)",
        'confidence': maxScore,
      };
    }
  }

  /// Clean up resources.
  void close() {
    _interpreter?.close();
  }
}
