# HyperOS 3.0 Ultra Battery Saver — Verified Reverse-Engineering Report

- **Source Device:** Xiaomi Redmi `24115RA8EI` (`amethyst_in` / Redmi Note 14 Pro+ 5G)
- **OS / Build:** Android `16` (`BP2A.250605.031.A3`), HyperOS `OS3.0.305.0.WOPINXM` (`V816`)
- **Capture Date:** `2026-12-25` (20:12 – 20:21 IST)
- **Raw Capture Location:** Local device capture (excluded from git repository for privacy — contains personal account names, device identifiers, and Wi-Fi metadata)
- **Transitions Verified:**
  1. `STATE_CHANGE#1` (`20:13:19`): `0|0|0` → `0|1|0` (`POWER_SAVE_MODE_OPEN=1`)
  2. `STATE_CHANGE#2` (`20:13:44`): `0|1|0` → `1|1|0|com.miui.securityadd/com.miui.superpower.SuperPowerLauncherActivity`
  3. `STATE_CHANGE#3` (`20:15:17`): `1|1|0` → `1|1|1` (triggered on battery `43% → 42%` at `20:15:15.950`, `low_power=1`, `low_power_sticky=1`, `mPolicyLevel=2`)
  4. `STATE_CHANGE#4` (`20:20:49`): `1|1|1` → `0|0|1|com.miui.home/.launcher.Launcher` (EXIT rollback)

---

## 1. Involved ROM Packages & Components

| Package | Component | Role |
|---|---|---|
| `com.miui.securitycenter` | `com.miui.superpower.SuperPowerSettings` | Ultra Battery Saver settings screen (`SUPERPOWER_SAVE` / `SUPERPOWER_SAVE_NEW`) |
| `com.miui.securitycenter` | `com.miui.superpower.notification.SuperPowerTileService` | Quick Settings tile trigger (`onTileClick`) |
| `com.miui.securitycenter` | `com.miui.superpower.SuperPowerProgressActivity` | Fullscreen enter/exit transition progress UI |
| `com.miui.securitycenter` | `com.miui.powercenter.powersaver.PowerSaverProvider` | Entrypoint (`changeSuperPowerMode`, `cleanMemory`) |
| `com.miui.securitycenter` | `com.miui.superpower.notification.SuperPowerNotificationReceiver` | Binds notification handler during UPSM (`enter k`) |
| `com.miui.securityadd` | `com.miui.superpower.SuperPowerLauncherActivity` | Minimal HOME launcher (enabled on ENTER, disabled on EXIT!) |
| `com.miui.securityadd` | `com.miui.superpower.AppSelectActivity` | App picker dialog for editing allowed launcher slots |
| `com.miui.securityadd` | `com.miui.superpower.SuperLauncherProvider` | Launcher state/config provider |
| `com.miui.powerkeeper` | `PowerKeeperBackgroundService` / `PowerModeHandler` | Switches `powerMode = 3` (`ultimate`), `writeTpBalanceMode tp = 3` |
| `com.qualcomm.qti.powersavemode` | `PowerSaveModeActivity` / `SystemEventReceiver` | Vendor Qualcomm helper present on device |

*Note:* These Xiaomi APKs rely on platform signature permissions (`com.miui.securityadd.permission.SUPERPOWER_RECEIVE`, UID `1000`) and HyperOS framework APIs, so a portable clone for other rooted phones must be a clean-room replica rather than repackaged Xiaomi APKs.

---

## 2. Exact ENTER Execution Order (`SuperPowerSaveManager`)

1. **Power Mode Switch (`20:13:15.676`)**
   - `PowerSaverProvider: changeSuperPowerMode`
   - `POWER_SAVE_PRE_HIDE_MODE: enhance → ultimate` (`powerMode=3`, `PowerModeHandler: writeTpBalanceMode tp=3`)
   - `POWER_SAVE_MODE_OPEN=1`, `power_supersave_mode_open=1`
   - Launches `SuperPowerProgressActivity`
2. **Key Button Policy (`20:13:17.090`)**
   - `enter keybutton policy` → `leave keybutton policy`
3. **Setting Policy (`20:13:17.103`)**
   - Bluetooth disabled (`BluetoothManagerService: disable(com.miui.securitycenter, true)` → `bluetooth_on=0`, though GMS later re-enabled `BLE_ON`)
   - Location disabled (`LocationManagerService: [u0] location enabled = false`, `location_mode: 3 → 0`)
   - Master Auto-Sync closed (`ContentService.setMasterSyncAutomaticallyAsUser`, log: `master sync close`)
   - Refresh rate capped: `peak_refresh_rate`, `miui_refresh_rate`, `user_refresh_rate` `120 → 60` (`mActiveRenderFrameRate=60.0`)
   - Brightness & timeout: `screen_brightness_mode: 1 → 0`, `screen_brightness: 36 → 19` (`low_pwr`, `powerFactor=0.9`), `screen_off_timeout: 300000 → 15000`
   - Animations disabled: `window_animation_scale=0.0`, `transition_animation_scale=0.0`
   - Audio/Haptic/Wake/Update tweaks: `dtmf_tone=0`, `notification_light_pulse=0`, `vibrate_in_normal=0`, `vibrate_when_ringing=0`, `power_center_sound_mode_*=0` (dialer `1`), `power_center_wakeup_notification=0`, `power_center_wakeup_pickup=0`, `auto_download=0`, `auto_update=0`, `network_recommendations_enabled=0`, `face_unlcok_apply_for_lock=0`, `lock_screen_show_notifications=0`
   - FastConnect BT flags: `miui_disable_fast_connect_bt_off=1`, `miui_process_start_by_bt_on=0`, `is_fastconnect_scan_enable=0`, `fastconnect_version_control_flag=0`, `bluetooth_voip_not_black_device=0`
4. **Other Setting Policy (`20:13:17.264`)**
   - `color_scheme: 3 → 1`, `flag_lock_wallpaper_type=super_save_power`, `wallpaper_effect_type_1=0`, `sidebar_bounds=""`
5. **FCM Store (`20:13:17.277`, `enter f`)**
   - Snapshots list of FCM-enabled apps (`FCM apps store : [...]`)
6. **Notification Policy (`20:13:17.310`, `enter k`)**
   - Starts/binds `SuperPowerNotificationReceiver` to suppress non-essential notifications
7. **Background App Kill (`20:13:17.410`, `enter bkgapp policy`)**
   - `SuperPowerClean: cleanAllMemory` → `LockScreenClean` force-stops **22 packages** (including `ai.antigem`, `com.instagram.android`, `com.instapro3.android`, `org.mozilla.firefox`, `com.tailscale.novpn`, `com.truecaller`, `com.noisefit`, `com.miui.notes`, `com.mi.android.globalFileexplorer`, `com.android.vending`, `com.google.android.apps.messaging`, `app.revanced.android.gms`, `com.facebook.services`, `com.google.android.ext.services`, etc.)
   - Later, when interacting inside UPSM (`20:20:43.577`), `PowerSaverProvider: cleanMemory` killed 13 newly spawned apps while preserving `[com.whatsapp.w4b, com.instapro3.android, com.android.camera, com.android.chrome, ai.antigem, in.org.npci.upiapp, com.truecaller]`.
8. **Disable Package Policy (`20:13:18.430`, `enter disablepkg policy`)**
   - Disabled 7 packages:
     - `com.facebook.services`
     - `com.google.android.configupdater`
     - `com.google.android.ext.services`
     - `com.google.android.ext.shared`
     - `com.google.android.onetimeinitializer`
     - `com.google.android.partnersetup`
     - `com.google.android.printservice.recommendation`
   - Attempted 4 absent packages (logged `IllegalArgumentException`): `com.google.android.syncadapters.contacts`, `com.miui.voiceassist`, `com.miui.systemAdSolution`, `com.google.android.backuptransport`.
9. **SystemUI Policy & HOME Swap (`20:13:19.509`)**
   - Enables `com.miui.securityadd/com.miui.superpower.SuperPowerLauncherActivity` (`enabled state: 1`)
   - Swaps `android.app.role.HOME` from `com.miui.home` → `com.miui.securityadd`
   - Forces 3-button navigation (`navigation_mode: 2 → 0`, `force_fsg_nav_bar: 1 → 0`, `use_gesture_version_three: 1 → 0`)
   - Sets StatusBar disable mask via `com.miui.securitycenter`: `mDisableRecords[1] what1=0x010E0000` (`disableRecentAndStatusBar complete`)
   - Notifies `PushService: SuperPowerMode:true`
10. **Wi-Fi & CPU Observations**
    - Wi-Fi stayed ON (`setWifiPowerSaveStatus exception: java.lang.NullPointerException: null receiver`)
    - CPU hotplug/max frequencies were NOT modified (`online=0-7`, `cpu7 max=1900800`)
11. **Battery Tick Sync (`20:15:15.950`, `43% → 42%`)**
    - `SuperPowerSaveManager: powerStateChanged : 42`
    - `BatterySaverStateMachine: updateStateLocked` → enabled AOSP `low_power=1`, `low_power_sticky=1`, `Battery Saver is currently: ON`, `mPolicyLevel=2`.

---

## 3. Exact EXIT Execution Order (`20:20:47` – `20:20:49`)

1. `PowerSaverUtils: setHideMode(enhance)` → `POWER_SAVE_MODE_OPEN=0`, `power_supersave_mode_open=0`, `pc_security_center_super_power_mode_enter_local=0`
2. `resetDefaultHome` → `addRoleHolderAsUser(HOME, com.miui.home)` + disables `SuperPowerLauncherActivity` (`enabled state: 2`)
3. Reverses `keybutton` → `setting` → `other setting` → `f` (`FCM apps restore`) → `k` (`notifyservice onDestroy`) → `bkgapp` → `disablepkg` (re-enables all 7 packages) → `e` → `systemui` (`restoreFsgNavBar`, `enableRecentAndStatusBar complete`, `what1=0x00000000`)
4. Restores Bluetooth ON, Location ON, Refresh Rate `120Hz`, Animation scales `1.0`, Timeout `300000ms`, brightness mode `1`, navigation mode `2`, `sidebar_bounds`, `flag_lock_wallpaper_type=image`, `wallpaper_effect_type_1=3`, `auto_download/update=1`, `network_recommendations_enabled=1`, `face_unlcok_apply_for_lock=1`, `lock_screen_show_notifications=1`, `dtmf_tone=1`, `notification_light_pulse=1`, `vibrate_*=1`.

---

## 4. Bugs / Leaks Found in HyperOS 3.0 (Fixed in Our Replica!)

1. **`low_power=1` and `low_power_sticky=1` stayed ON after exit** (`Battery Saver is currently: ON`, `mPolicyLevel=2`).
2. **FastConnect BT flags leaked** (`miui_disable_fast_connect_bt_off=1`, `is_fastconnect_scan_enable=0`, `fastconnect_version_control_flag=0`, `bluetooth_voip_not_black_device=0` remained changed).
3. **`setWifiPowerSaveStatus` threw `NullPointerException`** leaving Wi-Fi un-managed.
4. **`color_scheme` drifted (`3 → 1 → 2`)** and **`POWER_BALANCED_MODE_OPEN` changed (`0 → 1`)** instead of exact pre-UPSM snapshot restore.

Our replica snapshots **every modified key atomically into `state.env`** before touching anything and restores exact original values on EXIT, uninstall, or crash recovery.
