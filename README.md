# Galaxy Watch Cleaner & Optimizer

<p align="center">
  <b>Wireless ADB debloating, wakelock isolation, UI tuning, and AOT native speed compilation for Samsung Galaxy Watch (One UI Watch 5 – 8 / Wear OS 4 – 6).</b><br>
  <i>Built from live telemetry profiling on an Exynos W920 Galaxy Watch 5 running One UI Watch 8.0 (Android 16). Zero root required, 100% reversible.</i>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License"></a>
  <img src="https://img.shields.io/badge/Root-Not%20Required-success.svg" alt="No Root Required">
  <img src="https://img.shields.io/badge/Platform-Windows%20%7C%20macOS%20%7C%20Linux-orange.svg" alt="Platforms">
  <img src="https://img.shields.io/badge/One%20UI%20Watch-5%20%7C%206%20%7C%208-blue.svg" alt="One UI Watch">
</p>

---

## Why One UI Watch 8 Feels Sluggish on Older Galaxy Watches

Live memory, wake-lock, and ART compiler profiling on a Galaxy Watch 5 (`SM-R910`, `1.33 GiB` usable RAM) showed why lag and idle battery drain happen even right after updates:

1. **zRAM Memory Pressure:** Background daemons (Customization Service / Runestone, Samsung TTS alongside Google TTS, Smart Switch migration watcher, Reminder, Voice Recorder, Spotify, etc.) burn hundreds of MB of RAM, leaving only ~200 MB free and forcing `kswapd0` and `lmkd` to constantly swap/reclaim active UI pages.
2. **Telemetry & Privacy Sandbox Wakelocks:** Services like `diagmonagent`, `runestone.app` (`KeepAliveService`), `GooglePartnerSetup`, and Android 16's `adservices` / `federatedcompute` / `ondevicepersonalization` periodically wake up the CPU over Wi-Fi/BLE.
3. **JIT Compilation Overhead (`speed-profile`):** Continuous 24/7 services (`healthservices`, `Samsung Health`, active watch faces, Google Assistant, Maps, Messages, Samsung Pay) ship partially compiled (`speed-profile`), spending watch CPU cycles JIT-compiling at runtime instead of running pure Ahead-of-Time (`speed`) ARM machine code.

For full technical metrics and `dumpsys` findings, read the [One UI Watch 8 Forensic Performance Analysis](docs/oneui-watch8-performance-analysis.md).

---

## Measured Results (Galaxy Watch 5 — One UI Watch 8.0 / Android 16)

| Metric | Stock One UI Watch 8 | After Galaxy Watch Cleaner | Improvement |
| :--- | :---: | :---: | :--- |
| **`MemAvailable`** | `203,724 kB` (~199 MiB) | **`420,172 kB` (~410 MiB)** | **+106% available RAM (2.06x)** |
| **Raw `MemFree`** | `54,776 kB` (~53 MiB) | **`175,352 kB` (~171 MiB)** | **3.2x free RAM headroom** |
| **Telemetry / Bloat Services** | `KeepAlive`, `SamsungTTS`, `ContentObserver`, `diagmonagent` | **0 active bloat services** | Eliminated idle background wakeups |
| **Core Daily Apps Dexopt** | `speed-profile` / `verify` | **`status=speed` (Full AOT)** | Instant cold opens & lower wakeup CPU |
| **UI Transition Scale** | `1.0x` | **`0.5x`** | 2x faster tile & drawer animations |

---

## What Gets Cleaned vs. What Stays Intact

All packages are split into three transparent lists under [`packages/`](packages/):

1. **[`packages/tier1-telemetry-bixby.txt`](packages/tier1-telemetry-bixby.txt) *(Recommended — Safe for Everyone)*:**
   * **Telemetry & Demo:** Runestone Customization (`runestone.app`), `diagmonagent`, `dqagent`, Knox Cloud enterprise stub, Self Diagnostics, Retail Demo loop, leftover Air Command stub.
   * **Android 16 Privacy Sandbox:** `adservices.api`, `federatedcompute.services`, `ondevicepersonalization.services`.
   * **Unused Bixby / Migration / Duplicate Speech:** `smartswitchassistant`, Samsung TTS (`com.samsung.SMT`), Bixby (`bixby.agent`, `bixby.wakeup`, `intellivoiceservice`) — *comment these lines out if you actively use Bixby instead of Google Assistant/Gemini.*
   * **AppOps Isolation:** Restricts background wakeups on `com.google.android.partnersetup`.
2. **[`packages/tier2-optional-apps.txt`](packages/tier2-optional-apps.txt) *(Optional — Review Before Running)*:**
   * Removes Wear apps you only need on your phone (`Spotify`, `YouTube Music` watch app, `Outlook`, `Google Keep`, `Nike Run Club`, `Samsung Reminder`, `Voice Recorder`, `Samsung Music`, `Music Transfer`, `SmartThings`, `Samsung Cloud`, `Samsung Global Goals`).
   * *Note:* Keeping `Samsung Media Controller` lets you uninstall Spotify / YT Music from the watch while still controlling any music/audio playing on your phone!
3. **[`packages/watchfaces-unused.txt`](packages/watchfaces-unused.txt):**
   * Removes unused novelty stock watch faces while automatically detecting and **preserving your active watch face** plus core modular faces and runtime helpers (`companionhelper`, `complicationhelper`, `dwf.receiver`, `watchface.runtime`).

### Critical Packages Explicitly Protected (Never Touched)
* **Google Assistant / Gemini hooks:** Keeps `com.samsung.android.messaging`, `com.samsung.android.video.wearable`, `com.samsung.android.gallery.watch`, and `com.samsung.android.watch.alarm` enabled so Assistant voice commands don't break.
* **Samsung Phone Pairing & Health:** Keeps **Samsung Health**, **Samsung Health Monitor (ECG/BP)**, **Google Health Services**, **Samsung Pay / Wallet**, **Google Maps**, **Messages**, **Phone / Dialer**, **Modes & Routines**, **Find My Watch**, and **Media Controller**.

---

## Quick Start

### Step 1: Enable Wireless ADB on Your Watch
1. On your Galaxy Watch, open **Settings → About watch → Software information**.
2. Tap **Software version** 7 times until *Developer mode turned on* appears.
3. Connect the watch and computer to the same Wi-Fi network (putting the watch on its charger prevents Wi-Fi from sleeping).
4. Open **Settings → Developer options**, enable **ADB debugging**, then enable **Wireless debugging**.
5. Tap **Wireless debugging → Pair new device** to get your `<WATCH_IP>:<PAIR_PORT>` and 6-digit pairing code (keep that dialog open while running `-PairTarget`), plus note the main `<WATCH_IP>:<PORT>` on the previous screen.

> Prerequisites: Install [Android SDK Platform Tools (`adb`)](https://developer.android.com/tools/releases/platform-tools).

---

### Step 2 (Windows PowerShell)

```powershell
git clone https://github.com/vapork/galaxy-watch-cleaner.git
cd galaxy-watch-cleaner

# First-time wireless pairing + recommended clean & AOT speed optimization:
.\clean-galaxy-watch.ps1 -PairTarget <WATCH_IP>:<PAIR_PORT> -PairCode <6_DIGIT_CODE> -Target <WATCH_IP>:<PORT> -All

# Optional: also strip unused Tier 2 user/Samsung apps (review packages\tier2-optional-apps.txt first!):
.\clean-galaxy-watch.ps1 -Target <WATCH_IP>:<PORT> -All -OptionalApps
```

Available flags:
* `-All`: Runs Tier 1 safe debloat + unused watch face cleanup + `0.5x` animation tuning + AOT `speed` compilation.
* `-SafeTelemetry`: Disables `tier1-telemetry-bixby.txt` and restricts `GooglePartnerSetup` AppOps only.
* `-OptionalApps`: Uninstalls/disables items listed in `tier2-optional-apps.txt` for user 0.
* `-UnusedWatchFaces`: Disables unused stock watch faces in `watchfaces-unused.txt` (skips active watch face).
* `-TuneAnimations`: Sets window, transition, and animator scales to `0.5x`.
* `-CompileAOT`: Runs `cmd package compile -m speed -f` on installed third-party apps, active watch face, and core daily apps.
* `-Restore`: Re-enables all disabled/removed system packages (`pm enable` / `install-existing`), clears AppOps blocks, and resets animations to `1.0x`.

---

### Step 2 (macOS / Linux Bash)

```bash
git clone https://github.com/vapork/galaxy-watch-cleaner.git
cd galaxy-watch-cleaner
chmod +x clean-galaxy-watch.sh

# Pair once if new PC:
adb pair <WATCH_IP>:<PAIR_PORT> <6_DIGIT_CODE>

# Run recommended suite (Tier 1 + unused watch faces + 0.5x animations + AOT speed):
./clean-galaxy-watch.sh --target <WATCH_IP>:<PORT> --all

# Or include Tier 2 optional apps:
./clean-galaxy-watch.sh --target <WATCH_IP>:<PORT> --all --optional
```

---

### Step 3: Turn Off Wireless Debugging When Finished
Once finished, turn **Wireless debugging** and **ADB debugging** **Off** under **Settings → Developer options** on your watch to stop Wi-Fi debugging standby drain and secure the device. Your optimizations remain active across reboots.

---

## Tested Models
* **Samsung Galaxy Watch 5 (44mm, `SM-R910`)** — One UI Watch 8.0 (Android 16 / Exynos W920)
* Compatible with **Galaxy Watch 4, 5, 5 Pro, 6, 7, FE, and Ultra** running Wear OS (One UI Watch 4.5 – 8.x).

---

## License
Released under the [MIT License](LICENSE). Contributions, PRs, and additional watch profile notes are welcome!
