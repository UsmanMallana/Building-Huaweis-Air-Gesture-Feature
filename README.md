# AirGesture Media Transfer: Zero-Touch Cross-Device Sharing

## System Objective
This project replicates and reverse-engineers the flagship "Air Gesture" media sharing technology (popularized by OEMs like Huawei). It establishes a zero-touch, cross-device pipeline allowing a user to physically "grab" a media file or screenshot from their mobile device in mid-air and instantly pull it onto their desktop environment using computer vision and local network protocols.

## Side-by-Side Comparison
*(Custom Python/Flutter Implementation vs Official Tech Demo)*

<!-- INSTRUCTION: Drag and drop your UWCV1390.MOV file directly into the GitHub web editor right below this line. GitHub will automatically generate a link that looks like https://github.com/user-attachments/... and embed the video automatically! -->

[https://github.com/user-attachments/assets/UWCV1390.mov](https://github.com/user-attachments/assets/2aa51364-5828-4936-af3e-80f20fa05d9a)

---

## System Architecture
The architecture bridges a Flutter-based mobile client with a multi-threaded Python desktop server, utilizing edge AI for spatial interaction.

### 1. Spatial Vision Engine (MediaPipe + OpenCV)
* **Kinematic Tracking:** Utilizes Google's MediaPipe Hands to generate a 21-point 3D hand skeleton in real-time.
* **State-Machine Gesture Detection:** To prevent false positives, the system evaluates a temporal sequence. It verifies an `Open Hand` (fingers fully extended past the PIP joint) transitioning cleanly into a `Closed Fist` before triggering the network payload.
* **Cross-Node Processing:** Supports both local webcam inference (`gesture_listener.py`) and remote frame-by-frame processing via WebSockets (`gesture_server.py`).

### 2. Network & Ingestion Layer
* **High-Speed Payload Transfer (FTP):** A custom, multi-threaded FTP server (`server.py` via `pyftpdlib`) listens on port 21, allowing the mobile client to rapidly ingest high-resolution images or screenshots to the desktop.
* **Real-Time Signaling (WebSockets):** Maintains an asynchronous WebSocket connection (`ws://0.0.0.0:8765`) to handle instant gesture event triggers and frame relays without the overhead of HTTP requests.

### 3. Mobile Client (Flutter)
* Acts as the media source. Captures screen context or gallery images and pushes them securely to the localized Python FTP server while syncing gesture events.

---

## Quick Start Guide

### Prerequisites
* **Python 3.8+** installed on the desktop machine.
* **Flutter SDK** installed for mobile deployment.
* **Local Network:** Both the desktop server and the mobile client must be connected to the same WLAN (Wi-Fi network).

### Step 1: Initialize the Desktop Servers
Clone the repository and install the required computer vision and networking dependencies:
```bash
pip install opencv-python mediapipe websockets pyftpdlib numpy
```

Open two separate terminals. In the first terminal, launch the high-speed FTP server to handle incoming file transfers:
```bash
python python_server/server.py
```

In the second terminal, launch the spatial vision engine to activate the webcam and begin gesture tracking:
```bash
python python_server/gesture_listener.py
```

### Step 2: Configure and Deploy the Mobile Client
Navigate to the Flutter project directory:
```bash
cd flutter_client
```

Open `lib/network_service.dart` and update the `IP_ADDRESS` variable to match your desktop's local IPv4 address (e.g., `192.168.1.X`). Then, deploy the app to your physical device:
```bash
flutter run --release
```

### Step 3: Execute the Transfer
1. Select an image or take a screenshot within the Flutter app.
2. Position your hand in view of your desktop webcam.
3. Perform the **"Grab"** gesture (Start with an open hand, then close into a fist).
4. The Python server will register the state change, pull the payload via FTP, and instantly render the image on your desktop monitor.

---

## Repository Structure

```text
AirGesture-Media-Transfer/
│
├── python_server/
│   ├── server.py                 # Core FTP ingestion server
│   ├── gesture_server.py         # Async WebSocket server for remote CV processing
│   ├── gesture_listener.py       # Local CV engine and OS file execution
│   └── requirements.txt          
│
├── flutter_client/
│   ├── lib/
│   │   ├── main.dart             # Flutter UI and state management
│   │   └── network_service.dart  # FTP and WebSocket client logic
│   └── pubspec.yaml
│
└── README.md
```

