import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as imglib;
import 'package:web_socket_channel/io.dart';
import 'package:screenshot/screenshot.dart';
import 'package:ftpconnect/ftpconnect.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
  runApp(MyApp(cameras: cameras));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  MyApp({required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: CameraScreen(cameras),
      debugShowCheckedModeBanner: false,
    );
  }
}

class CameraScreen extends StatefulWidget {
  final List<CameraDescription> cameras;
  CameraScreen(this.cameras);

  @override
  _CameraScreenState createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with SingleTickerProviderStateMixin {
  late CameraController _controller;
  late IOWebSocketChannel _ws;
  final ScreenshotController _screenshotController = ScreenshotController();
  VideoPlayerController? _videoController;
  File? _galleryVideo;
  final TextEditingController _ipController = TextEditingController(
    text: '192.168.0.102',
  );
  bool _isConnected = false;
  String _connectionStatus = 'Not Connected';

  // Animation variables
  late AnimationController _animationController;
  late Animation<double> _tickAnimation; // Changed for tick animation
  bool _isUploading = false;
  String _uploadStatus = '';
  bool _showTick = false; // New state for showing the tick

  @override
  void initState() {
    super.initState();

    // Initialize animation controller
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(
        milliseconds: 500,
      ), // Duration for tick animation
    );

    // Tick animation setup (scale animation for the tick)
    _tickAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );
  }

  Future<void> _connect() async {
    if (_ipController.text.isEmpty) {
      setState(() => _connectionStatus = 'Please enter IP address');
      return;
    }

    setState(() => _connectionStatus = 'Connecting...');

    try {
      // Connect WebSocket
      _ws = IOWebSocketChannel.connect('ws://${_ipController.text}:8765');
      await _ws.ready;

      // Initialize camera
      await _initCamera();

      // Set up WebSocket listener
      _ws.stream.listen(
        (message) {
          debugPrint('WS recv: $message');
          final data = json.decode(message);
          if (data['event'] == 'open_to_fist') {
            debugPrint('Gesture detected: open_to_fist');
            _captureAndUpload();
          }
        },
        onError: (error) {
          debugPrint('WS error: $error');
          setState(() => _connectionStatus = 'WS Error: $error');
        },
        onDone: () {
          debugPrint('WS closed');
          setState(() => _connectionStatus = 'WS Disconnected');
        },
      );

      setState(() {
        _isConnected = true;
        _connectionStatus = 'Connected to ${_ipController.text}';
      });
    } catch (e) {
      debugPrint('Connection error: $e');
      setState(() => _connectionStatus = 'Connection Failed: $e');
    }
  }

  Future<void> _initCamera() async {
    final front = widget.cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => widget.cameras.first,
    );
    _controller = CameraController(front, ResolutionPreset.low);

    try {
      await _controller.initialize();
      debugPrint('Camera initialized on front lens');
      _controller.startImageStream((image) async {
        try {
          final bytes = await _convertYUV420toJpeg(image);
          if (_isConnected) {
            _ws.sink.add(base64Encode(bytes));
            debugPrint('Frame sent: ${bytes.length} bytes');
          }
        } catch (e) {
          debugPrint('Frame send error: $e');
        }
      });
      setState(() {});
    } catch (e) {
      debugPrint('Camera init error: $e');
      setState(() => _connectionStatus = 'Camera Error: $e');
    }
  }

  Future<Uint8List> _convertYUV420toJpeg(CameraImage image) async {
    final int width = image.width;
    final int height = image.height;
    final List<int> y = image.planes[0].bytes;
    final List<int> u = image.planes[1].bytes;
    final List<int> v = image.planes[2].bytes;
    final uvRowStride = image.planes[1].bytesPerRow;
    final uvPixelStride = image.planes[1].bytesPerPixel!;

    final img = imglib.Image(width: width, height: height);
    for (int yIndex = 0; yIndex < height; yIndex++) {
      for (int xIndex = 0; xIndex < width; xIndex++) {
        final uvIndex =
            uvRowStride * (yIndex >> 1) + (xIndex >> 1) * uvPixelStride;
        final yp = y[yIndex * width + xIndex] & 0xFF;
        final up = u[uvIndex] & 0xFF;
        final vp = v[uvIndex] & 0xFF;
        final r = (yp + (1.370705 * (vp - 128))).clamp(0, 255).toInt();
        final g =
            (yp - (0.337633 * (up - 128)) - (0.698001 * (vp - 128)))
                .clamp(0, 255)
                .toInt();
        final b = (yp + (1.732446 * (up - 128))).clamp(0, 255).toInt();
        img.setPixelRgb(xIndex, yIndex, r, g, b);
      }
    }
    return Uint8List.fromList(imglib.encodeJpg(img));
  }

  Future<void> _pickGalleryVideo() async {
    final pickedFile = await ImagePicker().pickVideo(
      source: ImageSource.gallery,
    );
    if (pickedFile != null) {
      setState(() {
        _galleryVideo = File(pickedFile.path);
        _videoController?.dispose();
        _videoController = VideoPlayerController.file(_galleryVideo!)
          ..initialize().then((_) {
            setState(() {
              _videoController!.setLooping(true);
              _videoController!.play();
            });
          });
      });
    }
  }

  Future<void> _captureAndUpload() async {
    if (_videoController == null || !_videoController!.value.isInitialized) {
      _showStatusMessage('No video selected!');
      return;
    }

    if (_isUploading) {
      _showStatusMessage('Upload already in progress');
      return;
    }

    setState(() {
      _isUploading = true;
      _uploadStatus = 'Capturing frame...';
    });

    // Trigger screenshot animation (green tick)
    setState(() {
      _showTick = true;
    });
    _animationController.reset();
    _animationController.forward().then((_) {
      // Hide tick after animation
      setState(() {
        _showTick = false;
      });
    });

    // Capture the screenshot
    debugPrint('Capturing video frame screenshot');
    final image = await _screenshotController.capture();
    if (image == null) {
      debugPrint('Screenshot null');
      setState(() {
        _isUploading = false;
        _uploadStatus = 'Capture failed!';
      });
      return;
    }

    setState(() => _uploadStatus = 'Saving frame...');

    final tempDir = await Directory.systemTemp.createTemp();
    final file = File(
      '${tempDir.path}/video_frame_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(image);
    debugPrint('Video frame saved: ${file.path}');

    setState(() => _uploadStatus = 'Uploading to server...');

    final ftp = FTPConnect(_ipController.text, user: 'user', pass: 'pass');
    try {
      await ftp.connect();
      debugPrint('FTP connected');
      await ftp.uploadFile(file, sRemoteName: file.path.split('/').last);
      debugPrint('FTP upload success');

      setState(() => _uploadStatus = 'Upload complete!');
      _showStatusMessage('Screenshot uploaded successfully');
    } catch (e) {
      debugPrint('FTP error: $e');
      setState(() => _uploadStatus = 'Upload failed!');
      _showStatusMessage('Upload failed: $e');
    } finally {
      await ftp.disconnect();
      debugPrint('FTP disconnected');
      setState(() => _isUploading = false);

      // Clear status after delay
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _uploadStatus = '');
      });
    }
  }

  void _showStatusMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _videoController?.dispose();
    _ws.sink.close();
    _ipController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool showVideoUI =
        _videoController != null && _videoController!.value.isInitialized;

    return Scaffold(
      appBar:
          showVideoUI
              ? null // Hide AppBar when video is selected
              : AppBar(
                title: const Text('Gesture Controlled Video'),
                backgroundColor: Colors.blueGrey,
              ),
      body:
          _isConnected
              ? Stack(
                fit: StackFit.expand,
                children: [
                  // Camera preview (hidden but still streaming)
                  Opacity(
                    opacity: 0.0,
                    child:
                        _controller.value.isInitialized
                            ? CameraPreview(_controller)
                            : Container(),
                  ),

                  // Video player displayed on top
                  if (showVideoUI)
                    Screenshot(
                      controller: _screenshotController,
                      child: AspectRatio(
                        aspectRatio: _videoController!.value.aspectRatio,
                        child: VideoPlayer(_videoController!),
                      ),
                    ),

                  // Green tick animation overlay
                  if (_showTick)
                    Center(
                      child: ScaleTransition(
                        scale: _tickAnimation,
                        child: const Icon(
                          Icons.check_circle,
                          color: Colors.green,
                          size: 100,
                        ),
                      ),
                    ),

                  // Connection status overlay (always visible if connected)
                  Positioned(
                    top:
                        showVideoUI
                            ? 10
                            : 100, // Adjust position if AppBar is hidden
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _connectionStatus,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),

                  // Upload status overlay
                  if (_isUploading)
                    Positioned(
                      bottom: 20,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                                strokeWidth: 2,
                              ),
                              const SizedBox(width: 15),
                              Text(
                                _uploadStatus,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              )
              : Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextField(
                      controller: _ipController,
                      decoration: const InputDecoration(
                        labelText: 'Enter Server IP',
                        border: OutlineInputBorder(),
                        hintText: '192.168.x.x',
                        prefixIcon: Icon(Icons.computer),
                      ),
                      keyboardType: TextInputType.number,
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: _connect,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 30,
                          vertical: 15,
                        ),
                        backgroundColor: Colors.blueGrey,
                      ),
                      icon: const Icon(Icons.wifi),
                      label: const Text(
                        'Connect',
                        style: TextStyle(fontSize: 18),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      _connectionStatus,
                      style: TextStyle(
                        color:
                            _connectionStatus.contains('Failed')
                                ? Colors.red
                                : Colors.grey,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
      floatingActionButton:
          showVideoUI
              ? null // Hide FloatingActionButton when video is selected
              : FloatingActionButton.extended(
                onPressed: _pickGalleryVideo,
                icon: const Icon(Icons.video_library),
                label: const Text('Select Video'),
                backgroundColor: Colors.blueGrey,
              ),
      floatingActionButtonLocation:
          showVideoUI
              ? null
              : FloatingActionButtonLocation
                  .endFloat, // Adjust location if needed
    );
  }
}
