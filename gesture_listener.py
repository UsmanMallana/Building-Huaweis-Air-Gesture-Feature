import cv2
import numpy as np
import mediapipe as mp
import time
from ftplib import FTP
import os
import subprocess

# --- SETUP ---

# Get the absolute directory path of the script
# This ensures 'downloads' folder is created next to the script, not where it's run from
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DOWNLOAD_DIR = os.path.join(SCRIPT_DIR, 'downloads')

print(f"--- Gesture Control Initializing ---")
print(f"Script location: {SCRIPT_DIR}")
print(f"Downloads will be saved to: {DOWNLOAD_DIR}")


# --- MediaPipe Hands Setup ---
mp_hands = mp.solutions.hands
hands = mp_hands.Hands(
    static_image_mode=False,
    max_num_hands=1,
    min_detection_confidence=0.7,
    min_tracking_confidence=0.5 # Better for tracking between frames
)
sequence = [] # Stores the sequence of detected gestures

# --- GESTURE DETECTION FUNCTIONS ---

def is_straight(landmarks):
    """
    Checks if all four fingers are straight.
    A finger is considered straight if its tip is farther from the wrist
    than its second knuckle (PIP joint). This is robust to hand rotation.
    """
    wrist = landmarks[mp_hands.HandLandmark.WRIST]
    # Check for Index, Middle, Ring, and Pinky fingers
    for finger_tip_index in [8, 12, 16, 20]:
        tip = landmarks[finger_tip_index]
        pip = landmarks[finger_tip_index - 2]  # PIP joint is 2 landmarks before the tip

        # Calculate vector distance from wrist to tip and wrist to PIP
        dist_wrist_tip = np.linalg.norm([tip.x - wrist.x, tip.y - wrist.y, tip.z - wrist.z])
        dist_wrist_pip = np.linalg.norm([pip.x - wrist.x, pip.y - wrist.y, pip.z - wrist.z])

        if dist_wrist_tip < dist_wrist_pip:
            return False  # Finger is curled
    return True

def is_fist(landmarks):
    """
    Checks if all four fingers are curled into a fist.
    A finger is considered curled if its tip is closer to the palm center
    than its base knuckle (MCP joint).
    """
    # We check if the tips of the fingers are closer to the palm's center than their base knuckles.
    # This indicates they are curled inwards.
    palm_center = landmarks[mp_hands.HandLandmark.WRIST] # Approximate palm center
    for finger_indices in [(8, 5), (12, 9), (16, 13), (20, 17)]: # (Tip, MCP knuckle)
        tip = landmarks[finger_indices[0]]
        mcp = landmarks[finger_indices[1]] # The knuckle at the base of the finger

        dist_palm_tip = np.linalg.norm([tip.x - palm_center.x, tip.y - palm_center.y, tip.z - palm_center.z])
        dist_palm_mcp = np.linalg.norm([mcp.x - palm_center.x, mcp.y - palm_center.y, mcp.z - palm_center.z])
        
        if dist_palm_tip > dist_palm_mcp:
            return False  # Finger is not curled inwards
    return True


# --- FTP AND FILE HANDLING ---

def download_latest_image(ftp_conn, local_dir):
    """Downloads the most recent PNG file from the FTP server."""
    print("\nAttempting to download latest image...")
    # Create the target directory if it doesn't exist.
    os.makedirs(local_dir, exist_ok=True)
    
    try:
        # Get a list of all files and filter for PNGs
        pngs = [f for f in ftp_conn.nlst() if f.lower().endswith('.png')]
        if not pngs:
            print("ERROR: No PNG files found on the FTP server.")
            return None
        
        # Assume the latest file is the one that comes last alphabetically/numerically
        latest_file = sorted(pngs)[-1]
        local_path = os.path.join(local_dir, latest_file)
        
        print(f"Found latest image: '{latest_file}'. Downloading...")
        with open(local_path, 'wb') as f:
            ftp_conn.retrbinary(f'RETR {latest_file}', f.write)
        print(f"SUCCESS: Image saved to '{local_path}'")
        return local_path
    except Exception as e:
        print(f"ERROR: An error occurred during FTP operation: {e}")
        return None

# --- MAIN PROGRAM LOOP ---

# Connect to FTP - IMPORTANT: replace with your credentials
try:
    print("\nConnecting to FTP server...")
    ftp = FTP('192.168.0.102') # Your FTP server IP
    ftp.login('user', 'pass')  # Your FTP username and password
    print("SUCCESS: Connected to FTP server.")
except Exception as e:
    print(f"FATAL ERROR: Could not connect to FTP server at '192.168.0.102'. {e}")
    exit()

cap = cv2.VideoCapture(1)
if not cap.isOpened():
    print("FATAL ERROR: Could not open camera.")
    ftp.quit()
    exit()

print("\n--- Ready! ---")
print("INSTRUCTIONS: Show a FIST to the camera, then open your hand to a STRAIGHT PALM.")

while True:
    ret, frame = cap.read()
    if not ret:
        print("ERROR: Failed to grab frame from camera. Exiting.")
        break

    # Flip the frame horizontally for a more intuitive "mirror" view
    frame = cv2.flip(frame, 1)
    
    # Convert color for MediaPipe and process to find hands
    rgb_frame = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
    results = hands.process(rgb_frame)

    # Main logic: check for hand landmarks
    if results.multi_hand_landmarks:
        landmarks = results.multi_hand_landmarks[0].landmark

        # The desired sequence is: Fist -> Straight
        if is_fist(landmarks):
            # Record that we've seen a fist
            if sequence != ['fist']:
                print("ACTION: Fist detected. Now open your hand to trigger.")
                sequence = ['fist']
        
        # Check for a straight hand ONLY if the last detected gesture was a fist
        elif is_straight(landmarks) and sequence == ['fist']:
            print("ACTION: Fist-to-Straight gesture confirmed!")
            
            # Trigger the download and open the file
            path = download_latest_image(ftp, DOWNLOAD_DIR)
            if path:
                try:
                    if os.name == 'nt':  # For Windows
                        os.startfile(path)
                    else:  # For macOS and Linux
                        subprocess.run(['xdg-open', path], check=True)
                except Exception as e:
                    print(f"ERROR: Failed to open the image file: {e}")
            
            # Reset the sequence to prevent immediate re-triggering
            print("\nWaiting for next gesture...")
            sequence = []
            time.sleep(2) # Add a small delay to avoid accidental triggers
    else:
        # If no hand is detected, reset the sequence
        if sequence:
            sequence = []

    # Display the camera feed to the user
    cv2.imshow('Gesture Control - Press ESC to Exit', frame)

    # Break the loop if the 'ESC' key is pressed
    if cv2.waitKey(5) & 0xFF == 27:
        break
    
    time.sleep(0.05) # Small sleep to reduce CPU usage

# --- CLEAN UP ---
print("\nExiting program...")
cap.release()
cv2.destroyAllWindows()
ftp.quit()
print("Cleanup complete. Goodbye!")