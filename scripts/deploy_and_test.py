import os
import subprocess
import sys
import threading
from datetime import datetime

class Colors:
    MAGENTA = '\033[95m'
    BLUE = '\033[94m'
    CYAN = '\033[96m'
    GREEN = '\033[92m'
    YELLOW = '\033[93m'
    RED = '\033[91m'
    RESET = '\033[0m'
    BOLD = '\033[1m'

DEVICE_COLORS = [Colors.BLUE, Colors.CYAN, Colors.GREEN, Colors.MAGENTA]

import argparse

DEBUG_APK_PATH = os.path.join('build', 'app', 'outputs', 'flutter-apk', 'app-debug.apk')
RELEASE_APK_PATH = os.path.join('build', 'app', 'outputs', 'flutter-apk', 'app-release.apk')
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
    return result

def get_connected_devices():
    result = run_cmd(['adb', 'devices'], check=False)
    devices = []
    lines = result.stdout.strip().split('\n')[1:] # Skip the first line 'List of devices attached'
    for line in lines:
        if '\tdevice' in line:
            devices.append(line.split('\t')[0])
    return devices

def deploy_to_device(device_id, apk_path):
    print(f"\n========== DEPLOYING TO {device_id} ==========")
    
    # Uninstall old APK
    print(f"[{device_id}] Uninstalling old app...")
    run_cmd(['adb', '-s', device_id, 'uninstall', PACKAGE_NAME], check=False)
    
    # Install new APK
    print(f"[{device_id}] Installing new APK...")
    run_cmd(['adb', '-s', device_id, 'install', '-r', apk_path])
    
    # Grant permissions
    print(f"[{device_id}] Granting runtime permissions...")
    for perm in PERMISSIONS:
        run_cmd(['adb', '-s', device_id, 'shell', 'pm', 'grant', PACKAGE_NAME, perm], check=False)
        
    # Grant Overlay permission (SYSTEM_ALERT_WINDOW) via AppOps
    print(f"[{device_id}] Granting Overlay permission (SYSTEM_ALERT_WINDOW)...")
    run_cmd(['adb', '-s', device_id, 'shell', 'appops', 'set', PACKAGE_NAME, 'SYSTEM_ALERT_WINDOW', 'allow'], check=False)
        
    # Launch app
    print(f"[{device_id}] Launching application...")
    run_cmd(['adb', '-s', device_id, 'shell', 'monkey', '-p', PACKAGE_NAME, '-c', 'android.intent.category.LAUNCHER', '1'], check=False)
    
    # Clear logs
    run_cmd(['adb', '-s', device_id, 'logcat', '-c'], check=False)
    print(f"[{device_id}] Deployment Complete!")

def log_listener(device_id, log_file_path, color_code):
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
            if 'flutter' in line.lower() or 'tapshare' in line.lower() or 'error' in line.lower():
                log_line = f"[{device_id}] {line.strip()}"
                
                # Apply colors for terminal output
                print_line = log_line
                if ' E ' in log_line or 'error' in log_line.lower() or 'exception' in log_line.lower():
                    print_line = f"{Colors.RED}{log_line}{Colors.RESET}"
                elif ' W ' in log_line or 'warning' in log_line.lower():
                    print_line = f"{Colors.YELLOW}{log_line}{Colors.RESET}"
                elif 'flutter' in log_line.lower():
                    print_line = f"{color_code}{log_line}{Colors.RESET}"
                    
                print(print_line)
                f.write(log_line + '\n')
                f.flush()

def main():
    parser = argparse.ArgumentParser(description="Deploy and test TapShare on multiple devices.")
    parser.add_argument('--skip-build', action='store_true', help="Skip the Flutter build step if the APK already exists")
    parser.add_argument('--release', action='store_true', help="Deploy the release APK instead of debug")
    args = parser.parse_args()

    apk_path = RELEASE_APK_PATH if args.release else DEBUG_APK_PATH

    if args.skip_build and os.path.exists(apk_path):
        print(f"Skipping build. Using existing APK at: {apk_path}")
    else:
        # Delete stale APK to avoid deploying a broken build
        if os.path.exists(apk_path):
            os.remove(apk_path)
            print(f"Removed stale APK: {apk_path}")

        print("Building the latest APK...")
        build_cmd = ['flutter', 'build', 'apk', '--dart-define=TRANSFER_PROTOCOL=QUIC']
        if not args.release:
            build_cmd.append('--debug')
        result = run_cmd(build_cmd, check=False)

        # Flutter emits warnings to stderr which can cause non-zero exit on Windows.
        # The real check is whether the APK was actually produced.
        if result.returncode != 0 and not os.path.exists(apk_path):
            print(f"{Colors.RED}Build FAILED:{Colors.RESET}")
            print(result.stderr)
            sys.exit(1)
        elif result.returncode != 0:
            print(f"{Colors.YELLOW}Build completed with warnings:{Colors.RESET}")
            # Filter out non-critical PowerShell NativeCommandError noise
            for line in result.stderr.splitlines():
                if 'NativeCommandError' not in line:
                    print(f"  {line}")

    if not os.path.exists(apk_path):
        print(f"Error: APK not found at {apk_path}")
        sys.exit(1)

    devices = get_connected_devices()
    if not devices:
        print("Error: No ADB devices found. Please connect your phones.")
        sys.exit(1)
        
    print(f"Found {len(devices)} device(s): {', '.join(devices)}")
    
    for device_id in devices:
        deploy_to_device(device_id, apk_path)
        
    # Setup logs directory
    logs_dir = os.path.join('scripts', 'logs')
    os.makedirs(logs_dir, exist_ok=True)
    
    timestamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    
    print(f"\n========== LISTENING TO LOGS ==========")
    print(f"Logs are being saved to {logs_dir}")
    print("Press Ctrl+C to stop.")
    
    threads = []
    for idx, device_id in enumerate(devices):
        # Sanitize device id for filename
        safe_device_id = device_id.replace(':', '_').replace('.', '_')
        log_file_path = os.path.join(logs_dir, f"session_{timestamp}_{safe_device_id}.log")
        
        device_color = DEVICE_COLORS[idx % len(DEVICE_COLORS)]
        
        t = threading.Thread(target=log_listener, args=(device_id, log_file_path, device_color), daemon=True)
        t.start()
        threads.append(t)
        
    try:
        for t in threads:
            t.join()
    except KeyboardInterrupt:
        print("\nStopped listening to logs.")

if __name__ == "__main__":
    main()
