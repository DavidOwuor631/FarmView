import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'crop_classifier.dart';
import 'tts_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Set preferred orientations to portrait only for ease of access
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  
  runApp(const FarmviewApp());
}

class FarmviewApp extends StatelessWidget {
  const FarmviewApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Farmview',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        primaryColor: const Color(0xFFFFEA00), // Canary yellow
      ),
      home: const FarmviewHome(),
    );
  }
}

class FarmviewHome extends StatefulWidget {
  const FarmviewHome({super.key});

  @override
  State<FarmviewHome> createState() => _FarmviewHomeState();
}

class _FarmviewHomeState extends State<FarmviewHome> with WidgetsBindingObserver {
  // Services
  final TtsService _ttsService = TtsService();
  final CropClassifier _cropClassifier = CropClassifier();

  // Camera variables
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];
  CameraImage? _latestFrame;
  bool _isCameraInitialized = false;
  bool _useMockCamera = false;
  String _cameraStatusMessage = "Inapakia kamera...";

  // Control and Throttling Flags
  bool _isProcessing = false;
  String _statusText = "GONGA POPOTE ILI KUCHUNGUZA";
  String _resultText = "";
  double _lastConfidence = 0.0;
  bool _hasError = false;
  String _errorMessage = "";

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeServicesAndCamera();
  }

  /// Entry point for initializing speech, classifiers, and the camera feed.
  Future<void> _initializeServicesAndCamera() async {
    try {
      // 1. Initialize Text-to-Speech Engine
      setState(() {
        _statusText = "Kuanzisha sauti...";
      });
      await _ttsService.init();
      
      // Welcome user audibly
      await _ttsService.speak(
        "Karibu kwenye Farmview. Mfumo wa sauti umewashwa. Mfumo unapakia kamera na faili za uchunguzi."
      );

      // 2. Load TFLite Model
      setState(() {
        _statusText = "Kupakia mfumo wa AI...";
      });
      await _cropClassifier.loadModel();
      
      if (_cropClassifier.useMockInference) {
        // Model file failed/missing. Inform user audibly but let application run in simulation
        await _ttsService.speak(
          "Ilani: Mfumo unatumia hali ya kuiga kwa sababu faili la uchunguzi halikupatikana."
        );
      }

      // 3. Request permissions and set up camera
      await _setupCamera();
    } catch (e) {
      _handleFatalError("Hitilafu ya kuanzisha mfumo: $e");
    }
  }

  /// Manages runtime permissions and initializes the camera controller.
  Future<void> _setupCamera() async {
    try {
      setState(() {
        _statusText = "Kuomba ruhusa ya kamera...";
        _cameraStatusMessage = "Inaomba ruhusa...";
      });

      var status = await Permission.camera.status;
      if (!status.isGranted) {
        status = await Permission.camera.request();
      }

      if (!status.isGranted) {
        _handleFatalError("Kamera imenyimwa ruhusa. Tafadhali wezesha kamera kwenye mipangilio.");
        return;
      }

      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        _handleFatalError("Kamera haikupatikana kwenye kifaa hiki.");
        return;
      }

      // Select rear camera
      CameraDescription? rearCamera;
      for (var camera in _cameras) {
        if (camera.lensDirection == CameraLensDirection.back) {
          rearCamera = camera;
          break;
        }
      }
      rearCamera ??= _cameras.first;

      // Medium resolution preset to optimize processing speed on budget Android devices
      _cameraController = CameraController(
        rearCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      await _cameraController!.initialize();

      // Start the image stream to continuously capture frames
      // The stream drops frames if _isProcessing is true
      await _cameraController!.startImageStream((CameraImage image) {
        _latestFrame = image;
      });

      setState(() {
        _isCameraInitialized = true;
        _cameraStatusMessage = "Kamera Iko Tayari";
        _statusText = "GONGA POPOTE ILI KUCHUNGUZA";
        _hasError = false;
      });

      await _ttsService.speak(
        "Kamera iko tayari sasa. Gonga skrini mara moja au ubonyeze kwa muda mrefu ili kupima mmea."
      );
    } catch (e) {
      debugPrint("Camera initialization failed: $e. Falling back to simulated camera feed.");
      setState(() {
        _isCameraInitialized = true;
        _useMockCamera = true;
        _cameraStatusMessage = "Kamera Imeigwa (Linux Desktop)";
        _statusText = "GONGA POPOTE ILI KUCHUNGUZA";
        _hasError = false;
      });
      await _ttsService.speak(
        "Kamera haipatikani kwenye mfumo huu. Hali ya kuiga kamera imewashwa. Gonga skrini ili kupima."
      );
    }
  }

  /// Triggers the diagnostic audit loop manually when tapping or long pressing the screen.
  Future<void> _triggerDiagnosticAudit() async {
    // If the system is already processing an inference loop, we discard/drop this event
    if (_isProcessing) {
      debugPrint("Diagnostic request ignored: inference loop is already active.");
      return;
    }

    if (!_isCameraInitialized || (_latestFrame == null && !_useMockCamera)) {
      await _ttsService.speak("Kamera haijakamilika kupakia. Tafadhali subiri sekunde moja kisha uguse tena.");
      return;
    }

    setState(() {
      _isProcessing = true;
      _statusText = "TAFADHALI SUBIRI, INAPIMA...";
      _resultText = "";
      _lastConfidence = 0.0;
    });

    // Vibrate to provide tactile feedback for low-vision users
    HapticFeedback.heavyImpact();

    // Spoken indicator to show analysis is starting
    await _ttsService.speak("Tafadhali subiri, tunachunguza mmea.");

    try {
      // Execute local Edge-AI model run
      final result = await _cropClassifier.classifyImage(_useMockCamera ? null : _latestFrame);

      if (result['success'] == true) {
        final String label = result['label'];
        final double confidence = result['confidence'];
        final int percent = (confidence * 100).round();

        setState(() {
          _resultText = label;
          _lastConfidence = confidence;
          _statusText = "KIPIMO KIMEKAMILIKA";
        });

        // Speak the Swahili diagnostic string
        final speechText = "Ugonjwa uliogunduliwa ni $label, kwa uhakika wa asilimia $percent.";
        await _ttsService.speak(speechText);
      } else {
        // Parsed output failed to pass the 65% minimum confidence score threshold
        final double confidence = result['confidence'];
        final int percent = (confidence * 100).round();
        
        setState(() {
          _resultText = "Uchunguzi hauna uhakika";
          _lastConfidence = confidence;
          _statusText = "JARIBU TENA";
        });

        await _ttsService.speak(
          "Hatukuweza kutambua ugonjwa kwa uhakika wa kutosha. Tulipata asilimia $percent pekee. Tafadhali gusa tena ukiwa karibu zaidi na mmea."
        );
      }
    } catch (e) {
      // Robust error handling for low-memory or runtime exceptions during preprocessing
      debugPrint("Error inside diagnostic pipeline: $e");
      setState(() {
        _resultText = "Hitilafu wakati wa uchunguzi";
        _statusText = "GONGA ILI UJARIBU TENA";
      });
      await _ttsService.speak("Samahani, hitilafu ilitokea wakati wa kupima. Tafadhali jaribu tena.");
    } finally {
      // 3-second cool-down delay to prevent CPU overheating and give user time to digest audio feedback
      await Future.delayed(const Duration(seconds: 3));

      // Reset state for next trigger, only if no fatal error occurred in the meantime
      if (mounted && _isCameraInitialized && !_hasError) {
        setState(() {
          _isProcessing = false;
          _statusText = "GONGA POPOTE ILI KUCHUNGUZA";
        });
      }
    }
  }

  /// Handles fatal app lifecycle errors, displaying and speaking the error to the user.
  void _handleFatalError(String message) {
    debugPrint("Fatal app error: $message");
    if (!mounted) return;
    setState(() {
      _hasError = true;
      _errorMessage = message;
      _statusText = "HITILAFU KUTOKEA";
      _isCameraInitialized = false;
    });
    
    _ttsService.speak("Hitilafu ilitokea. $message");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? cameraController = _cameraController;

    // App is minimized or closed: release camera resources
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      cameraController.dispose();
      _ttsService.stop();
    } else if (state == AppLifecycleState.resumed) {
      _setupCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    _cropClassifier.close();
    _ttsService.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: Semantics(
        label: "Skrini kuu ya programu ya Farmview. Gusa popote kwenye skrini ili kupima ugonjwa wa mmea.",
        focused: true,
        child: GestureDetector(
          onTap: _triggerDiagnosticAudit,
          onLongPress: _triggerDiagnosticAudit,
          child: Stack(
            children: [
              // 1. Full screen camera preview (Visual background)
              Positioned.fill(
                child: _isCameraInitialized && _cameraController != null && !_useMockCamera
                    ? FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: size.width,
                          height: size.height,
                          child: CameraPreview(_cameraController!),
                        ),
                      )
                    : Container(
                        color: Colors.black,
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _useMockCamera ? Icons.videocam_off_rounded : Icons.camera_alt_rounded,
                                color: const Color(0xFFFFEA00),
                                size: 80,
                              ),
                              const SizedBox(height: 20),
                              Text(
                                _cameraStatusMessage,
                                style: const TextStyle(
                                  fontSize: 24,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              if (_useMockCamera) ...[
                                const SizedBox(height: 10),
                                const Text(
                                  "(Hali ya majaribio kwenye Desktop)",
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
              ),

              // 2. Aggressive, High-contrast Accessibility Border Viewport Overlay
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _isProcessing 
                            ? const Color(0xFFFFEA00) // Pulsing Yellow when active
                            : const Color(0xFFFFFFFF), // White in standby
                        width: 12.0,
                      ),
                    ),
                  ),
                ),
              ),

              // 3. Status text container at the top (extremely high contrast yellow on black)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Container(
                    margin: const EdgeInsets.all(12.0),
                    padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 12.0),
                    color: Colors.black,
                    child: Text(
                      _statusText.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 22,
                        color: Color(0xFFFFEA00), // Canary yellow
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),

              // 4. Diagnostic display at the bottom (Black box with yellow borders and huge text)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Container(
                    margin: const EdgeInsets.all(12.0),
                    padding: const EdgeInsets.all(20.0),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      border: Border.all(
                        color: const Color(0xFFFFEA00),
                        width: 4.0,
                      ),
                      borderRadius: BorderRadius.circular(8.0),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_hasError) ...[
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.red,
                            size: 40,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _errorMessage,
                            style: const TextStyle(
                              fontSize: 18,
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ] else ...[
                          Text(
                            _resultText.isEmpty ? "Hakuna Matokeo Bado" : _resultText,
                            style: const TextStyle(
                              fontSize: 24,
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (_lastConfidence > 0) ...[
                            const SizedBox(height: 8),
                            Text(
                              "Uhakika: ${(_lastConfidence * 100).round()}%",
                              style: const TextStyle(
                                fontSize: 18,
                                color: Color(0xFFFFEA00),
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ]
                      ],
                    ),
                  ),
                ),
              ),

              // 5. Full viewport loading visual cover when analyzing
              if (_isProcessing)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.65),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        margin: const EdgeInsets.symmetric(horizontal: 24),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          border: Border.all(
                            color: const Color(0xFFFFEA00),
                            width: 6.0,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 80,
                              height: 80,
                              child: CircularProgressIndicator(
                                color: Color(0xFFFFEA00),
                                strokeWidth: 10.0,
                              ),
                            ),
                            SizedBox(height: 24),
                            Text(
                              "TAFADHALI SUBIRI...\nINAPIMA MMEA",
                              style: TextStyle(
                                fontSize: 26,
                                color: Color(0xFFFFEA00),
                                fontWeight: FontWeight.w900,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
