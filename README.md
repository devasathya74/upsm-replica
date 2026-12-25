# UPSM Replica (Rooted Ultra Power Saving Mode)

Clean-room replica of **Xiaomi HyperOS 3.0 Ultra Battery Saver** (`OS3.0.305.0.WOPINXM`, Android 16), built for **any rooted Android phone** (`Magisk` / `KernelSU` / `APatch`).

> Full verified reverse-engineering report: [HYPEROS_ANALYSIS.md](./HYPEROS_ANALYSIS.md)

## What's Inside

1. **`module/` + `dist/upsm_replica_magisk_v1.0.zip`** — Ready-to-flash Magisk / KernelSU / APatch module:
   - `data/upsm_engine.sh`: Complete POSIX `sh` root engine mirroring all **11 HyperOS stages** (ENTER + symmetric EXIT rollback + `cleanmem` + `status` + `recover` + atomic `state.env` journal).
   - `system/bin/upsmctl`: Global root CLI wrapper (`upsmctl on|off|toggle|status|cleanmem|recover`).
   - `service.sh`: Boot-time crash recovery (if reboot happens mid-transition, automatically restores normal mode cleanly!).
   - `uninstall.sh`: Guaranteed full rollback when removing the module.
   - `data/default_config.conf`: Toggle every feature (Wi-Fi, Bluetooth, Mobile Data, Location, Master Auto-Sync, 60Hz, Dim Brightness, 15s Timeout, Animations OFF, Force Doze, Optional CPU max-freq cap, StatusBar lock, BG app kill, Disabled packages).
   - `data/default_disable_pkgs.txt`: Verified HyperOS package list (with `ext.services` / `ext.shared` commented out safely as opt-in for non-Xiaomi ROMs).
2. **`app/`** — Complete standalone Android APK source (pure Android SDK Java + XML, zero Maven dependencies):
   - `UltraLauncherActivity`: Pure AMOLED black minimal HOME launcher (big clock/date, battery %, remaining time estimate, 6-slot editable grid + `+ Add` slot, top-right Exit, Clean Memory pill, hardware Back blocked). Disabled by default just like HyperOS `SuperPowerLauncherActivity` — enabled and assigned `ROLE_HOME` only while UPSM is active!
   - `ProgressActivity`: Fullscreen enter/exit transition splash screen (mirrors `SuperPowerProgressActivity`).
   - `AppSelectActivity`: Editable allowed-app picker (mirrors `AppSelectActivity`).
   - `UpsmTileService`: Quick Settings Tile (mirrors `SuperPowerTileService`).
   - `UpsmNotificationListener`: Suppresses notifications from non-allowed apps while keeping Phone / Messages / Clock / allowed apps (mirrors `enter k`).
   - `RootShell.java` + `RootSyncHelper.java`: Invokes `/data/adb/upsm_replica/upsm_engine.sh` via `su`, and toggles Master Auto-Sync via `app_process` (`IContentService.setMasterSyncAutomaticallyAsUser`) without fragile binder transaction codes!

---

## Install on Another Rooted Phone

### Step 1: Flash the Magisk / KernelSU / APatch module
1. Copy `dist/upsm_replica_magisk_v1.0.zip` to the target rooted phone.
2. Flash in **Magisk Manager / KernelSU / APatch** and reboot.
3. Engine & config install to `/data/adb/upsm_replica/`:
   - Config: `/data/adb/upsm_replica/config.conf`
   - Allowed apps (never killed): `/data/adb/upsm_replica/allowlist.txt`
   - Package disable list: `/data/adb/upsm_replica/disable_pkgs.txt`

### Step 2: Use via CLI right away (works even before installing APK!)
```sh
su -c "upsmctl on"        # Enter Ultra Power Saving Mode
su -c "upsmctl status"    # Check state, home role, battery, CPU, backup
su -c "upsmctl cleanmem"  # Kill non-allowed background apps
su -c "upsmctl off"       # Full atomic rollback to original state
su -c "upsmctl recover"   # Emergency restore if stuck
```

### Step 3: Build & Install the Companion Replica APK (`app/`)
- **Easiest (No PC needed!):** Push/open this repo on GitHub → **Actions → Build UPSM Replica** (or **Releases** for `v*` tags) → download both `UPSMReplica-debug.apk` and `upsm_replica_magisk_v1.0.zip` straight on your other phone!
- **On PC (Android Studio):** Open `app/` → Build APK → install → grant Root (`su`) + Notification Access (for notification suppression) + optionally add Quick Settings tile.
- **On Termux (requires approval before installing packages):** Install `openjdk-17` + Android SDK `android.jar` + `build-tools` (`d8`/`zipalign`/`apksigner`), then run `bash scripts/build_apk_cli.sh`.

---

## HyperOS 3.0 Bug Fixes Built In
1. **No leaked `low_power=1` / `low_power_sticky=1`** on exit (original values restored verbatim).
2. **No leaked FastConnect BT flags** or drifted `color_scheme` / `POWER_BALANCED_MODE_OPEN`.
3. **Working Wi-Fi control** (HyperOS hit `NullPointerException` in `setWifiPowerSaveStatus`).
4. **Crash/Reboot safety** via atomic `state.env` + `journal.state` + `service.sh` recovery.
5. **Safe package disabling**: Only disables packages that exist AND were previously enabled; only re-enables packages we ourselves disabled!

## Safety Warning
- Always keep your dialer, SMS, clock, launcher, and root manager out of `disable_pkgs.txt` (enforced by built-in `PROTECT_PKGS` guard).
- `ENABLE_CPU_LIMIT=0` is off by default for cross-SoC safety; enable only after confirming your device's `scaling_available_frequencies`.
- `com.google.android.ext.services` and `com.google.android.ext.shared` are commented out by default in `default_disable_pkgs.txt` to avoid breaking non-Xiaomi ROM autofill/notification services.
