# Eversolo DMP-A6 Non-Root ADB Optimizer

![DMP-A6 Optimize Banner](./assets/banner.png)

A single, reversible **PowerShell** script that cleans up unused background bloat, reduces unnecessary network chatter, sharpens UI responsiveness, and keeps **TizenTube Cobalt** / **SmartTube** ready in the background on the **Eversolo DMP-A6** (Android 11 / RK3568)
# All feedback would be a huge help — feel free to open an issue or leave a comment if you run into anything or have suggestions!
— **without root**.

Before changing anything, it automatically writes a full JSON snapshot (`dmpa6-backup-*.json`) so you can revert to your exact previous state with one command.

---

## Table of Contents

- [Features](#features)
- [What Is Never Touched](#what-is-never-touched)
- [How It Works](#how-it-works)
- [Prerequisites](#prerequisites)
- [Step-by-Step Tutorial](#step-by-step-tutorial)
- [Optional Flags & Examples](#optional-flags--examples)
- [Bonus: Switching TizenTube Cobalt to 64-bit (`arm64-v8a`)](#bonus-switching-tizentube-cobalt-to-64-bit-arm64-v8a)
- [Recommended In-App TizenTube Settings](#recommended-in-app-tizentube-settings)
- [Restoring Stock Settings](#restoring-stock-settings)
- [Wi-Fi & Travel Notes](#wi-fi--travel-notes)
- [Verified Non-Root Limits](#verified-non-root-limits)

---

## Features

| Module | What it changes |
|---|---|
| **Bloat Cleanup** | Disables 18 unused packages (via `pm disable-user --user 0`, fully reversible): factory tests (`com.cghs.stresstest`, `com.DeviceTest`, `com.zidoo.test`), unused print/PIM/carrier/daydream helpers (`calendar`, `bips`, `printservice.recommendation`, `bookmarkprovider`, `dreams.basic`, `dreams.phototable`, `egg`, `settings.intelligence`, `smspush`, `mms.service`, `simappdialog`, `blockednumber`), plus `com.zxt.dlna`, `com.zidoo.qplay`, and hidden `com.android.chrome` *(each optional to keep)*. |
| **Network Tweaks** | Disables unused cellular (`mobile_data=0`, `mobile_data_always_on=0`), idle radio scanning (`wifi_scan_always_enabled=0`, `ble_scan_always_enabled=0`, `wifi_wakeup_enabled=0`), captive-portal HTTP probes (`captive_portal_mode=0`, `captive_portal_detection_enabled=0`), opportunistic DoT probing (`private_dns_mode=off`), network scoring notifications, and `adaptive_connectivity_enabled=0`. Keeps Wi-Fi awake (`wifi_sleep_policy=2`) and sets `tcp_default_init_rwnd=60`. |
| **UI / UX Tweaks** | Instant animations (`0.0`), hides heads-up notification banners & bubbles (`0`), lowers `long_press_timeout` from `2000 ms` → `500 ms`, sets live screen brightness to `85%` (configurable), and sets screen-off timeout to `30 min` (configurable). |
| **Cast App Tuning** | Auto-detects **TizenTube Cobalt** (`io.gh.reisxd.tizentube.cobalt`) and/or **SmartTube** (`org.smarttube.stable`). Whitelists them from Doze, allows background execution (`RUN_IN_BACKGROUND` / `RUN_ANY_IN_BACKGROUND`), sets standby bucket to `active` (`5` / exempted), blocks `REQUEST_INSTALL_PACKAGES`, runs `cmd package compile -m speed -f`, trims memory (`RUNNING_MODERATE`), and warns if 32-bit TizenTube Cobalt (`armeabi-v7a`) is installed instead of `arm64-v8a`. |

---

## What Is Never Touched

- **Audio & Streaming:** Roon (`raat_server`), Tidal Connect (`zitc_server`), Qobuz Connect (`ziqbz_server`), Eversolo internal player & control API (`:9529`), `musicserver`, `audioserver`
- **EQ / DSP & Extras:** `com.android.musicfx`, `com.eversolo.eq`, `com.eversolo.eversolodrc`, `com.malbers.eversignal`
- **Hardware & System:** Bluetooth, CD playback & ripping, OTA updates, `com.android.settings`, `com.eversolo.setting`, `com.android.webview`, `com.android.captiveportallogin`
- **Stability-critical:** `com.android.printspooler` (disabling causes `RemotePrintSpooler` timeouts in `system_server`) and `com.android.providers.userdictionary` (disabling crashes Settings)

---

## How It Works

![DMP-A6 Optimize 4-Step Workflow](./assets/workflow.png)

---

## Prerequisites

- **Windows PC** with PowerShell (built into Windows 10/11)
- **Android Platform-Tools (`adb`)** — download from [developer.android.com/tools/releases/platform-tools](https://developer.android.com/tools/releases/platform-tools), extract (e.g. `C:\platform-tools`), and add that folder to your `PATH` *(or install via Android SDK at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`)*
- PC and **Eversolo DMP-A6** connected to the **same local network**
- [`DMP-A6-Optimize.ps1`](./DMP-A6-Optimize.ps1) downloaded into its own folder (e.g. `C:\dmpa6-optimize\`)

---

## Step-by-Step Tutorial

### Step 1 — Enable Developer Options & Wireless Debugging on the DMP-A6

1. On the DMP-A6 touchscreen, open **Settings → About device** *(or System → About)*.
2. Tap **Build number** **7 times** until you see *"You are now a developer!"*.
3. Go back to **Settings → System → Developer options**.
4. Toggle **Wireless debugging** **On** and allow debugging on your local network.
5. Tap **Wireless debugging** to open its menu and note the **IP address & Port** shown on screen (e.g. `192.168.1.50:37123`).

### Step 2 — Pair Your PC with the DMP-A6 via ADB

Open **PowerShell** on your Windows PC and verify `adb` is installed:

```powershell
adb version
```

If this is your **first time** connecting:

1. On the DMP-A6's Wireless debugging screen, tap **Pair device with pairing code**.
2. Note the **pairing IP:port** (different from the main connection port) and the **6-digit code**.
3. Run:

```powershell
adb pair <IP>:<PAIRING_PORT>
# Enter the 6-digit pairing code when prompted
```

4. Now confirm the device appears online (Android 11 usually auto-connects over mDNS):

```powershell
adb devices -l
```

If it doesn't show up automatically, connect manually using the **main** Wireless debugging IP:port:

```powershell
adb connect <IP>:<CONNECT_PORT>
adb devices -l
```

You should see your device listed with status **`device`** (not `offline` or `unauthorized`).

### Step 3 — Preview Changes First (`-WhatIfOnly`)

`cd` into the folder containing `DMP-A6-Optimize.ps1` and run a dry-run (makes **zero** changes):

```powershell
cd C:\dmpa6-optimize
powershell -NoProfile -ExecutionPolicy Bypass -File .\DMP-A6-Optimize.ps1 -WhatIfOnly
```

Check the printed list of packages, global/secure/system settings, and detected apps (`io.gh.reisxd.tizentube.cobalt`, `org.smarttube.stable`).

### Step 4 — Apply Optimizations

Run the script:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\DMP-A6-Optimize.ps1
```

What happens:
1. `[1/4]` Captures your current state and saves `dmpa6-backup-YYYYMMDD-HHMMSS.json` next to the script.
2. `[2/4]` Disables selected bloat packages, applies network & UI/UX tweaks, sets brightness live (`cmd display set-brightness`), and tunes TizenTube Cobalt / SmartTube if installed.
3. `[3/4]` Verifies core audio services (`raat_server`, `zitc_server`, `ziqbz_server`, `musicserver`, `audioserver`, EQ, Eversignal), live brightness, free RAM, and DIAL port `:8012`.
4. `[4/4]` Prints the exact one-line `-Restore` command pointing to your backup file.

> **Keep the `dmpa6-backup-*.json` file safe** — it stores your exact pre-optimization package states and settings.

### Step 5 — Disable Wireless Debugging (Optional)

When you're done, you can turn **Wireless debugging** off again on the DMP-A6. All applied settings persist across standby and reboots.

---

## Optional Flags & Examples

Mix and match any flags you want:

```powershell
# Keep DLNA, QPlay, and Chrome enabled
.\DMP-A6-Optimize.ps1 -KeepDlna -KeepQplay -KeepChrome

# Keep captive-portal browser pop-up (useful for hotel / cafe Wi-Fi)
.\DMP-A6-Optimize.ps1 -KeepCaptivePortal

# Custom brightness (10–100) and screen-off timeout (1–240 minutes)
.\DMP-A6-Optimize.ps1 -BrightnessPercent 80 -ScreenTimeoutMinutes 15

# Skip individual sections
.\DMP-A6-Optimize.ps1 -SkipNetwork
.\DMP-A6-Optimize.ps1 -SkipUi
.\DMP-A6-Optimize.ps1 -SkipApps

# Launch TizenTube Cobalt once, send it to Home, and trim memory so DIAL (:8012) is ready
.\DMP-A6-Optimize.ps1 -LaunchTizenTube

# Target a specific device when multiple ADB devices are connected
.\DMP-A6-Optimize.ps1 -Serial <ADB_SERIAL>
```

---

## Bonus: Switching TizenTube Cobalt to 64-bit (`arm64-v8a`)

The Eversolo DMP-A6 runs a 64-bit **RK3568 (`arm64-v8a`)**, yet many people accidentally sideload the 32-bit `cobalt-arm.apk`. If the script warns that `io.gh.reisxd.tizentube.cobalt` is `armeabi-v7a`:

1. Download **`cobalt-arm64.apk`** from the official [reisxd/TizenTubeCobalt releases](https://github.com/reisxd/TizenTubeCobalt/releases/latest).
2. Install it **over** your existing build (keeps your login & cookies because both share the same signature):

```powershell
adb install -r cobalt-arm64.apk
```

3. Re-run `.\DMP-A6-Optimize.ps1 -SkipNetwork -SkipUi -LaunchTizenTube`.

Measured on a DMP-A6 (`v2.0.3`, `arm` → `arm64`):

| Metric | `armeabi-v7a` | `arm64-v8a` + tuned | Change |
|---|---:|---:|---|
| Launch CPU time (~8s) | `12.67s` | **`6.91s`** | **-45%** |
| Foreground Private Dirty RAM | `85.7 MB` | **`62.4 MB`** | **-27%** |
| Foreground Private Other (V8/Cobalt) | `60.4 MB` | **`34.9 MB`** | **-42%** |
| System overhead | `21.1 MB` | **`11.7 MB`** | **-45%** |
| Background idle CPU (DIAL `:8012` live) | `1.5%` | **`1.0%`** | Near-idle |

*Note: On a full cold reboot, TizenTube Cobalt won't auto-start (it has no `BOOT_COMPLETED` receiver), whereas normal DMP-A6 standby (`suspend`) keeps it in RAM and ready to Cast.*

---

## Recommended In-App TizenTube Settings

Open **TizenTube Settings** inside the app for even lower lag on the 6" `2160×1080` screen:

- **Miscellaneous Settings**
  - `Enable Video Previews` → **Off** *(biggest scrolling CPU/RAM saver)*
  - `Enable High Quality Thumbnails` → **Off**
  - `Enable Shorts` → **Off**
  - `Hide End Screen Cards` → **On**
  - `Reload Home on Startup` → **Off**
  - `Fix UI` → **Off** *(Cobalt default)*
- **User Interface Settings**
  - `Disable Enlarged Thumbnails` → **On**
  - `Enable Shrinked Thumbnails` → **On**
  - `Disable Channels on Sidebar` → **On**
  - `Enable Clock` / `Enable Screen Dimming` → **Off**
- **Video Player Settings**
  - `Preferred Video Quality` → **`720p`** *(or `1080p`)*
  - `Preferred Video Codec` → **`VP9`** or **`AVC (H.264)`** *(RK3568 hardware-decodes AVC/VP9/HEVC/VP8; AV1 hardware decode is disabled)*
  - `Hide Related Videos` → **On**
- **DeArrow Settings** → `Enable DeArrow` → **Off** *(optional, reduces extra HTTP fetches)*
- **TizenTube Cobalt Updater** → `Check for updates on startup` → **Off**

---

## Restoring Stock Settings

To revert **every** package disable, global/secure/system setting, brightness level, Doze whitelist entry, and appops change:

```powershell
# Automatically picks the newest dmpa6-backup-*.json in the same folder
powershell -NoProfile -ExecutionPolicy Bypass -File .\DMP-A6-Optimize.ps1 -Restore

# Or specify a specific backup file
powershell -NoProfile -ExecutionPolicy Bypass -File .\DMP-A6-Optimize.ps1 -Restore -BackupFile .\dmpa6-backup-20261221-200000.json
```

---

## Wi-Fi & Travel Notes

- Moving to **another house's Wi-Fi** (WPA2/WPA3 + DHCP) works with no changes — no DNS or HTTP proxy is hardcoded, and `wifi_scan_always_enabled=0` only pauses background scanning when Wi-Fi is turned **off**.
- If you connect to a **hotel / cafe public Wi-Fi** that needs a web login page, either run with `-KeepCaptivePortal` or run `-Restore` first so Android's captive-portal sign-in pop-up appears.

---

## Verified Non-Root Limits

Because this script uses standard non-root ADB (`uid=2000(shell)`), it **cannot**:
- Write kernel parameters under `/proc/sys/net/*` (`Permission denied`)
- Turn off Wi-Fi power save (`iw wlan0 get power_save` stays `on`)
- Call `cmd wifi force-low-latency-mode` (`SecurityException`)
- Add a `BOOT_COMPLETED` receiver inside TizenTube Cobalt

For the lowest possible jitter and retries, plugging in **Ethernet** beats any software tweak.

---

## Disclaimer

Tested on **Eversolo DMP-A6** running **Android 11 (`rk3568_r`)**. Use at your own risk — always keep the generated `dmpa6-backup-*.json` file. Not affiliated with Eversolo or Zidoo.

