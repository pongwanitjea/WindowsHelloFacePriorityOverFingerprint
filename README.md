# Windows Hello Face Priority (WHFacePriority)

An automated Windows service/daemon that manages biometric devices to ensure Windows prioritizes **Windows Hello Face** unlock when an external or integrated Hello Face-compatible camera is present, while automatically falling back to the **Fingerprint Sensor** when the camera is disconnected. 

It is specially designed for laptops (like ASUS ROG/ZenBook series) to ensure that the fingerprint sensor is re-enabled prior to system shutdown, preserving firmware-level fingerprint capture on the power button (which captures your fingerprint during boot for auto-login).

---

## 🌟 Features

- **Automatic Device Management**: Automatically disables the fingerprint sensor when the Windows Hello Face camera is connected, forcing Windows to use face recognition. Re-enables the fingerprint sensor immediately when the camera is unplugged.
- **Zero UAC Prompts**: Runs entirely in the background under the `SYSTEM` account, meaning you will never see User Account Control prompts during operation.
- **Asus/Firmware Auto-Login Support**: Automatically re-enables the fingerprint sensor before system shutdown/restart, so that the laptop's firmware can capture your fingerprint at the power button press and automatically log you into Windows on the next boot.
- **Robust Polling Daemon**: Avoids unreliable WMI event subscription behaviors under non-interactive SYSTEM sessions by using a lightweight state polling loop.
- **Dual Shutdown Protection**: Employs both a live WMI shutdown event listener and a dedicated Windows Event Log-triggered scheduled task to guarantee the fingerprint sensor is re-enabled on shutdown.
- **Self-Rotating Logs**: Outputs status to a local log file, which automatically limits its size (default: 10 KB) to prevent disk space exhaustion.

---

## 📂 Project Structure

| File | Description |
| :--- | :--- |
| [`WindowsHelloFacePriority.ps1`](file:///d:/WindowsHelloFacePriority/WindowsHelloFacePriority.ps1) | The main background monitoring daemon. Runs in an infinite polling loop. |
| [`EnableFingerprint.ps1`](file:///d:/WindowsHelloFacePriority/EnableFingerprint.ps1) | A standalone safety script designed to re-enable the fingerprint sensor during system shutdown. |
| [`config.ini`](file:///d:/WindowsHelloFacePriority/config.ini) | Configuration file for device Hardware IDs and daemon settings. |
| [`Install.ps1`](file:///d:/WindowsHelloFacePriority/Install.ps1) | Setup script that registers the Scheduled Tasks as SYSTEM. |
| [`Uninstall.ps1`](file:///d:/WindowsHelloFacePriority/Uninstall.ps1) | Cleanup script that stops/removes the scheduled tasks and re-enables the fingerprint device. |
| [`Check-Syntax.ps1`](file:///d:/WindowsHelloFacePriority/Check-Syntax.ps1) | A utility script to verify the PowerShell syntax of all project scripts. |

---

## ⚙️ Configuration (`config.ini`)

Before installing, you must configure the Hardware IDs for your fingerprint sensor and Windows Hello Face camera in [`config.ini`](file:///d:/WindowsHelloFacePriority/config.ini).

```ini
[Devices]
FingerprintHWID = USB\Something_replace_your_own_fingerprint
FaceHWID = USB\Something_replace_your_own_facecamera

[Settings]
LogFile = 
PollInterval = 10
HeartbeatMinutes = 60
MaxLogSizeKB = 10
```

### Finding Your Hardware IDs
1. Press `Win + X` and select **Device Manager**.
2. Locate your devices:
   - **Fingerprint sensor**: Usually under *Biometric devices*.
   - **Windows Hello Face camera**: Usually under *Cameras* or *Imaging devices*.
3. Right-click the device and select **Properties**.
4. Navigate to the **Details** tab.
5. In the *Property* dropdown, select **Hardware Ids**.
6. Copy the value (e.g., `USB\VID_04F2&PID_B593&REV_0012&MI_00`) and paste a partial match (e.g., `USB\VID_04F2&PID_B593`) into the corresponding parameter in `config.ini`.

### Setting Definitions
- **`FingerprintHWID`**: Hardware ID pattern of the fingerprint reader to disable/enable.
- **`FaceHWID`**: Hardware ID pattern of the Windows Hello Face camera.
- **`LogFile`**: Absolute path for the log file. If left blank, it defaults to `WHFacePriority.log` in the script directory.
- **`PollInterval`**: Frequency in seconds to check for camera state changes (default is `10` seconds).
- **`HeartbeatMinutes`**: Log an informational status update every N minutes to show the service is alive (default is `60` minutes). Set to `0` to disable heartbeat logging.
- **`MaxLogSizeKB`**: Maximum allowed size in kilobytes before the log rotates (keeping only the last 50 lines).

---

## 🚀 Installation & Setup

1. **Clone/Download** this repository to a permanent directory (e.g., `D:\WindowsHelloFacePriority\`).
2. **Configure** `config.ini` with your device IDs.
3. Open **PowerShell as Administrator** (Right-click PowerShell -> *Run as administrator*).
4. Run the installer:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
   cd "D:\WindowsHelloFacePriority"
   .\Install.ps1
   ```
5. The installer will create a folder named `\WHFacePriority\` in Task Scheduler and configure two tasks:
   - **`WHFacePriority-Monitor`**: Runs at system boot (with a 30-second delay) under the `SYSTEM` account.
   - **`WHFacePriority-Shutdown`**: Runs when a system shutdown/restart event is detected.

---

## 🛠️ Uninstallation

If you wish to remove the service and restore your fingerprint device to its default state:

1. Open **PowerShell as Administrator**.
2. Run the uninstaller:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
   cd "D:\WindowsHelloFacePriority"
   .\Uninstall.ps1
   ```
3. This stops and removes both scheduled tasks, deletes the scheduler folder, and re-enables the fingerprint sensor.

---

## 🔍 Verification & Logs

You can verify that the service is running properly by checking the log file (by default `WHFacePriority.log` in the project folder):

```text
[2026-06-21 14:10:00] [INFO] Windows Hello Face Priority Monitor v1.2 starting
[2026-06-21 14:10:00] [INFO]   Fingerprint HWID : USB\Something_replace_your_own_fingerprint
[2026-06-21 14:10:00] [INFO]   Face Camera HWID : USB\Something_replace_your_own_facecamera
[2026-06-21 14:10:00] [INFO]   Poll interval    : 10s
[2026-06-21 14:10:01] [INFO] Startup: face camera is PRESENT -- disabling fingerprint
[2026-06-21 14:10:01] [INFO] Fingerprint sensor DISABLED [USB\Something_replace_your_own_fingerprint]
[2026-06-21 14:10:01] [INFO] Shutdown WMI watcher registered (WHF_Shutdown).
[2026-06-21 14:10:01] [INFO] Polling every 10s for face camera state changes...
```

---

## 💡 Troubleshooting

| Issue | Cause | Solution |
| :--- | :--- | :--- |
| **Fingerprint sensor is still enabled when camera is plugged in** | Incorrect Hardware ID in `config.ini` or task not running. | Verify `config.ini` IDs. Check `WHFacePriority.log` for errors or verify the task status in Task Scheduler. |
| **Access Denied errors during install** | Script was not run with Administrator privileges. | Re-open PowerShell using "Run as administrator" and execute `Install.ps1`. |
| **Scripts fail to execute** | Windows Execution Policy blocks script execution. | Ensure you run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force` in your session before executing the scripts. |

---

## 📜 License

This project is open-source and available under the [MIT License](LICENSE).
