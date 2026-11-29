# One UI Watch 8 (Android 16) Forensic Performance & Battery Analysis

> **Tested Hardware:** Samsung Galaxy Watch 5 (44mm, `SM-R910` / Exynos W920 `s5e5515`)  
> **OS Tested:** One UI Watch 8.0 (`BP2A.250325.020`, Android 16 / SDK 36)  
> **Usable Physical RAM:** `1,392,576 kB` (~1.33 GiB) + `974,792 kB` zRAM Swap

---

## 1. Why Older Galaxy Watches Slow Down on One UI Watch 8

Our live telemetry capture (`dumpsys cpuinfo`, `dumpsys meminfo`, `dumpsys batterystats`, and `dumpsys package dexopt`) on a stock Galaxy Watch 5 running One UI Watch 8 revealed three overlapping bottlenecks:

### A. zRAM Thrashing on 1.33 GiB Physical RAM
Before optimization, `MemAvailable` sat at just **`203,724 kB` (~199 MiB)** while **`kswapd0`** (`3.3%` CPU) and **`lmkd`** actively compressed/evicted pages, causing thousands of major page faults across `system_server`, `SecClockworkSysUi`, and `Samsung Health`. Every unnecessary 25–35 MB background daemon (`Spotify` `35.6 MB`, `Reminder` `34.0 MB`, `Runestone` `29.4 MB`, `SamsungTTS` `28.1 MB`, `VoiceRecorder` `26.9 MB`, `SmartSwitchAssistant` `23.1 MB`) directly evicts your active watch face or Health tiles into compressed swap.

### B. Background Telemetry & Assistant Wakelocks
`dumpsys batterystats --charged` caught persistent background wakeups from services the user wasn't even using:
* **`com.sec.android.diagmonagent` (`UsageStatsMonitor$LoggingJobService`):** Held `1m 47s` CPU/job wakelocks under system UID `1000`.
* **`com.samsung.android.watch.runestone.app` (`KeepAliveService`):** Held `29.4 MB` persistent RAM plus frequent `*alarm*` wakeups.
* **`com.google.android.partnersetup`:** Held `2m 50s` `*alarm*` wakelocks.
* **Android 16 AdServices / Federated Compute (`com.android.adservices.api`, `federatedcompute.services`, `ondevicepersonalization.services`):** Running on-device personalization & federated compute telemetry on a 398 mAh battery.
* **Unused Bixby + Samsung TTS:** Even when **Google Assistant / Gemini** was selected and `samsung_voice_input_privacy_legal_agree=0`, `com.samsung.SMT` remained bound by the framework at `28.1 MB` RSS alongside `bixby.agent`, `bixby.wakeup`, and `intellivoiceservice`.

### C. `speed-profile` / JIT Overhead on Critical 24/7 Apps
While Samsung prebuilt SystemUI (`SecClockworkSysUi`, `ClockworkSystemUI`, `SecClockworkSettings`) at `[status=speed]`, updated user & Google services packages shipped at `[status=speed-profile]` (`install-dm` / `bg-dexopt`):
* `com.google.android.wearable.healthservices` (runs **24/7 continuously** for step & HR recording)
* `com.samsung.android.wear.shealth` & `com.samsung.android.shealthmonitor`
* `com.samsung.android.watch.watchface.simpleclassic` & `com.google.android.wearable.dwf.receiver`
* `com.google.android.wearable.assistant`, `com.google.android.apps.maps`, `com.google.android.apps.messaging`, `com.samsung.android.samsungpay.gear`, `com.samsung.android.mediacontroller`, `com.samsung.android.app.routines`

Running `cmd package compile -m speed -f <pkg>` ahead-of-time compiles the full APK (`base.apk` -> `base.odex`) into native ARM machine code so the dual-core Cortex-A55 SoC no longer spends battery JIT-compiling hot paths when waking your wrist.

---

## 2. Critical Packages You Must NOT Remove

Removing the wrong Samsung packages breaks core Wear OS features even on stock setups:
* **Google Assistant / Gemini Hooks:** Community & empirical testing confirm **Google Assistant** on Galaxy Watches breaks if you remove `com.samsung.android.messaging`, `com.samsung.android.video.wearable`, `com.samsung.android.gallery.watch`, or `com.samsung.android.watch.alarm`. All four are explicitly excluded from our lists.
* **Phone Audio / Video Playback Control (including custom phone apps):** Keeping `com.samsung.android.mediacontroller` and `com.samsung.android.wearable.media.sessions` ensures you can remove Watch-local Spotify / YouTube Music apps while still controlling any music app playing on your phone.
* **Paired Samsung Phone Features:** Keep `com.samsung.android.shealthmonitor` (ECG/Blood Pressure), `com.samsung.android.app.routines` (Modes & Sleep sync), `com.samsung.android.samsungpay.gear` (Samsung Wallet/Pay), `com.samsung.android.wcs.extension`, and `com.samsung.android.mobileservice`.
* **Watch Face Helpers:** Never remove `companionhelper`, `complicationhelper`, `watchface.runtime`, or `dwf.receiver`.
