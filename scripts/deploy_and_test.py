import os
import subprocess
import sys
import threading
from datetime import datetime

APK_PATH = os.path.join('build', 'app', 'outputs', 'flutter-apk', 'app-debug.apk')
PACKAGE_NAME = 'com.tapshare.tapshare'

PERMISSIONS = [
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.BLUETOOTH_CONNECT',
    'android.permission.BLUETOOTH_SCAN',
    'android.permission.BLUETOOTH_ADVERTISE',
    'android.permission.NEARBY_WIFI_DEVICES',
    'android.permission.POST_NOTIFICATIONS'
]

def run_cmd(cmd, check=True):
    print(f"> {' '.join(cmd)}")
    result = subprocess.run(cmd, capture_output=True, text=True, shell=True)
    if check and result.returncode != 0:
        print(f"Error executing: {' '.join(cmd)}\n{result.stderr}")
    return result.stdout.strip()

def get_connected_devices():
    output = run_cmd(['adb', 'devices'], check=False)
    devices = []
    lines = output.split('\n')[1:] # Skip the first line 'List of devices attached'
    for line in lines:
        if '\tdevice' in line:
            devices.append(line.split('\t')[0])
    return devices

def deploy_to_device(device_id):
    print(f"\n========== DEPLOYING TO {device_id} ==========")
    
    # Uninstall old APK
    print(f"[{device_id}] Uninstalling old app...")
    run_cmd(['adb', '-s', device_id, 'uninstall', PACKAGE_NAME], check=False)
    
    # Install new APK
    print(f"[{device_id}] Installing new APK...")
    run_cmd(['adb', '-s', device_id, 'install', '-r', APK_PATH])
    
    # Grant permissions
    print(f"[{device_id}] Granting permissions...")
    for perm in PERMISSIONS:
        run_cmd(['adb', '-s', device_id, 'shell', 'pm', 'grant', PACKAGE_NAME, perm], check=False)
        
    # Launch app
    print(f"[{device_id}] Launching application...")
    run_cmd(['adb', '-s', device_id, 'shell', 'monkey', '-p', PACKAGE_NAME, '-c', 'android.intent.category.LAUNCHER', '1'], check=False)
    
    # Clear logs
    run_cmd(['adb', '-s', device_id, 'logcat', '-c'], check=False)
    print(f"[{device_id}] Deployment Complete!")

def log_listener(device_id, log_file_path):
    process = subprocess.Popen(
        ['adb', '-s', device_id, 'logcat'],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding='utf-8',
        errors='replace'
    )
    
    with open(log_file_path, 'w', encoding='utf-8') as f:
        for line in process.stdout:
            if 'flutter' in line.lower() or 'tapshare' in line.lower():
                log_line = f"[{device_id}] {line.strip()}"
                print(log_line)
                f.write(log_line + '\n')
                f.flush()

def main():
    print("Building the latest APK...")
    run_cmd(['flutter', 'build', 'apk', '--debug'])

    devices = get_connected_devices()
    if not devices:
        print("Error: No ADB devices found. Please connect your phones.")
        sys.exit(1)
        
    print(f"Found {len(devices)} device(s): {', '.join(devices)}")
    
    for device_id in devices:
        deploy_to_device(device_id)
        
    # Setup logs directory
    logs_dir = os.path.join('scripts', 'logs')
    os.makedirs(logs_dir, exist_ok=True)
    
    timestamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    
    print(f"\n========== LISTENING TO LOGS ==========")
    print(f"Logs are being saved to {logs_dir}")
    print("Press Ctrl+C to stop.")
    
    threads = []
    for device_id in devices:
        # Sanitize device id for filename
        safe_device_id = device_id.replace(':', '_').replace('.', '_')
        log_file_path = os.path.join(logs_dir, f"session_{timestamp}_{safe_device_id}.log")
        
        t = threading.Thread(target=log_listener, args=(device_id, log_file_path), daemon=True)
        t.start()
        threads.append(t)
        
    try:
        for t in threads:
            t.join()
    except KeyboardInterrupt:
        print("\nStopped listening to logs.")

if __name__ == "__main__":
    main()
