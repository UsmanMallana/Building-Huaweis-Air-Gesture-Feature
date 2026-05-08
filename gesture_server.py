import asyncio
import base64
import cv2
import numpy as np
import mediapipe as mp
import websockets
import json

# MediaPipe Hands setup
mp_hands = mp.solutions.hands
hands = mp_hands.Hands(
    static_image_mode=False,
    max_num_hands=1,
    min_detection_confidence=0.7,
    min_tracking_confidence=0.5
)
sequence = []  # track gesture history

async def process_frame(ws, message):
    # Log receipt
    print(f"Received frame: {len(message)} bytes")
    # Decode base64 JPEG to OpenCV image
    try:
        data = base64.b64decode(message)
        np_arr = np.frombuffer(data, np.uint8)
        img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    except Exception as e:
        print(f"Decoding error: {e}")
        return
    if img is None:
        print("Decoded image is None")
        return

    # Convert to RGB and detect
    rgb = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
    results = hands.process(rgb)
    if not results.multi_hand_landmarks:
        print("No hand detected")
        # Reset sequence if hand is lost
        global sequence
        sequence = []
        return
        
    print("Hand detected, extracting landmarks...")
    lm = results.multi_hand_landmarks[0].landmark
    
    # --- REVISED GESTURE LOGIC ---

    def is_straight():
        """
        Checks if all four fingers are straight.
        A finger is considered straight if its tip is farther from the wrist
        than its second knuckle (PIP joint).
        """
        wrist = lm[mp_hands.HandLandmark.WRIST]
        for finger_tip_index in [8, 12, 16, 20]:
            tip = lm[finger_tip_index]
            pip = lm[finger_tip_index - 2] # PIP joint is 2 landmarks before the tip

            # Calculate distance from wrist to tip and wrist to PIP
            dist_wrist_tip = np.linalg.norm([tip.x - wrist.x, tip.y - wrist.y])
            dist_wrist_pip = np.linalg.norm([pip.x - wrist.x, pip.y - wrist.y])

            if dist_wrist_tip < dist_wrist_pip:
                return False # Finger is curled
        return True

    def is_fist():
        """
        Checks if all four fingers are curled into a fist.
        A finger is considered curled if its tip is lower (higher y-value)
        than its second knuckle (PIP joint).
        """
        # Tip landmarks: 8, 12, 16, 20
        # PIP landmarks (second knuckle): 6, 10, 14, 18
        for finger_indices in [(8, 6), (12, 10), (16, 14), (20, 18)]:
            tip = lm[finger_indices[0]]
            pip = lm[finger_indices[1]]
            
            # For a fist, the tip of the finger should be "below" its knuckle.
            # In image coordinates, a higher Y value means lower on the screen.
            if tip.y < pip.y:
                return False # Finger is not fully curled
        return True

    # --- REVISED SEQUENCE HANDLING ---
    
    # Check for gestures and update sequence
    straight = is_straight()
    fist = is_fist()

    if straight:
        if sequence != ['straight']:
            print("Straight hand detected")
            sequence = ['straight']
    elif fist and sequence == ['straight']:
        print("Open-to-fist gesture detected")
        try:
            await ws.send(json.dumps({'event': 'open_to_fist'}))
            print("Sent 'open_to_fist' event")
        except Exception as e:
            print(f"Sending event failed: {e}")
        finally:
            # Reset sequence after detection
            sequence = []
    # If neither gesture is detected, but a hand is present,
    # you might want to reset the sequence if it was previously 'straight'.
    # This prevents getting stuck waiting for a fist.
    elif not fist and sequence == ['straight']:
        sequence = [] # Reset if hand is no longer straight and not yet a fist


async def handler(ws, path):
    print(f"Client connected: {path}")
    try:
        async for message in ws:
            await process_frame(ws, message)
    except websockets.ConnectionClosed:
        print("Client disconnected")

async def main():
    print("Starting WebSocket server at ws://0.0.0.0:8765")
    async with websockets.serve(handler, '0.0.0.0', 8765):
        await asyncio.Future()  # run forever

if __name__ == '__main__':
    asyncio.run(main())