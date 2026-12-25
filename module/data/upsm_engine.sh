#!/system/bin/sh
# ==============================================================================
# UPSM Replica Engine (Clean-Room Root Clone of HyperOS 3.0 SuperPowerSaveManager)
# Supports Magisk / KernelSU / APatch (POSIX sh / mksh / dash compatible)
# Also supports UPSM_DRY_RUN=1 and custom UPSM_BASE_DIR for safe automated testing.
# ==============================================================================

BASE_DIR="${UPSM_BASE_DIR:-/data/adb/upsm_replica}"
STATE_DIR="${UPSM_STATE_DIR:-$BASE_DIR/state}"
CONFIG_FILE="$BASE_DIR/config.conf"
ALLOWLIST_FILE="$BASE_DIR/allowlist.txt"
DISABLE_FILE="$BASE_DIR/disable_pkgs.txt"

STATE_ENV="$STATE_DIR/state.env"
JOURNAL_FILE="$STATE_DIR/journal.state"
DISABLED_RECORD="$STATE_DIR/disabled_pkgs.list"
CPU_RECORD="$STATE_DIR/cpu_orig.list"
KILLED_RECORD="$STATE_DIR/killed_pkgs.list"
FCM_RECORD="$STATE_DIR/fcm_store.list"
LOCK_FILE="$STATE_DIR/engine.lock"
LOG_FILE="$STATE_DIR/upsm.log"

DRY_RUN="${UPSM_DRY_RUN:-0}"
SYS_CPU_ROOT="${UPSM_SYS_CPU_ROOT:-/sys/devices/system/cpu}"

# ---- Default Config (overridden by config.conf) ----
REPLICA_PKG="com.upsm.replica"
REPLICA_LAUNCHER_CMP="com.upsm.replica/.UltraLauncherActivity"
ENABLE_HOME_SWAP=1
TARGET_REFRESH_RATE=60
SET_BRIGHTNESS=1
TARGET_BRIGHTNESS=19
TARGET_TIMEOUT_MS=15000
DISABLE_ANIMATIONS=1
ENABLE_DARK_MODE=1
SUPPRESS_AOD=1
DISABLE_DTMF_TONE=1
DISABLE_NOTIF_PULSE=1
DISABLE_VIBRATION=1
DISABLE_HAPTIC=1
HIDE_LOCKSCREEN_NOTIFS=1
DISABLE_AUTO_UPDATES=1
DISABLE_NET_RECOMMENDATIONS=1
DISABLE_BLUETOOTH=1
DISABLE_WIFI=0
DISABLE_MOBILE_DATA=0
DISABLE_LOCATION=1
DISABLE_MASTER_SYNC=1
ENABLE_DATA_SAVER=1
ENABLE_AOSP_LOW_POWER=1
FORCE_DOZE_MODE="light"
ENABLE_STATUSBAR_LOCK=1
FORCE_THREE_BUTTON_NAV=1
ENABLE_KILL_BG_APPS=1
ENABLE_DISABLE_PKGS=1
ENABLE_CPU_LIMIT=0
CPU_MAX_PERCENT=60
CPU_OFFLINE_CORES=""
PROTECT_PKGS="com.topjohnwu.magisk me.weishu.kernelsu me.bmax.apatch com.termux ai.antigem"

[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"

mkdir -p "$STATE_DIR"

log() {
  ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'now')"
  echo "[$ts] $*" >> "$LOG_FILE"
  echo "$*"
}

emit_progress() {
  pct="$1"
  label="$2"
  log "STEP:${pct}:${label}"
}

set_journal() {
  printf '%s\n' "$1" > "$JOURNAL_FILE.tmp" && mv -f "$JOURNAL_FILE.tmp" "$JOURNAL_FILE"
}

get_journal() {
  [ -f "$JOURNAL_FILE" ] && tr -d '\r\n' < "$JOURNAL_FILE" 2>/dev/null || echo "OFF"
}

acquire_lock() {
  if [ -d "$LOCK_FILE" ]; then
    old_pid=""
    [ -f "$LOCK_FILE/pid" ] && old_pid="$(tr -d '\r\n' < "$LOCK_FILE/pid" 2>/dev/null || true)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
      log "ERROR: Another upsm_engine operation (pid=$old_pid) holds lock ($LOCK_FILE)."
      exit 2
    fi
    log "WARN: Removing stale lock ($LOCK_FILE, pid=${old_pid:-none})"
    rm -rf "$LOCK_FILE" 2>/dev/null || true
  fi
  mkdir "$LOCK_FILE" 2>/dev/null || {
    log "ERROR: Failed to acquire lock."
    exit 2
  }
  printf '%s\n' "$$" > "$LOCK_FILE/pid"
  trap 'rm -rf "$LOCK_FILE" 2>/dev/null || true' EXIT INT TERM
}

run_cmd() {
  if [ "$DRY_RUN" = "1" ]; then
    echo "DRY:$*" >> "$LOG_FILE"
    return 0
  fi
  "$@" >/dev/null 2>&1
}

s_get() {
  val="$(settings get "$1" "$2" 2>/dev/null | tr -d '\r')"
  case "$val" in
    ""|"null") printf '%s' "__UNSET__" ;;
    *) printf '%s' "$val" ;;
  esac
}

s_put() {
  ns="$1"
  key="$2"
  val="$3"
  if [ "$val" = "__UNSET__" ]; then
    run_cmd settings delete "$ns" "$key"
  else
    run_cmd settings put "$ns" "$key" "$val"
  fi
}

s_put_if_exists() {
  ns="$1"
  key="$2"
  val="$3"
  cur="$(s_get "$ns" "$key")"
  if [ "$cur" != "__UNSET__" ]; then
    s_put "$ns" "$key" "$val"
  fi
}

# Quote value safely for POSIX sh sourcing in state.env
save_kv() {
  k="$1"
  v="$2"
  esc="$(printf '%s' "$v" | sed "s/'/'\\\\''/g")"
  printf "%s='%s'\n" "$k" "$esc" >> "$STATE_ENV.tmp"
}

has_pkg() {
  pm path "$1" >/dev/null 2>&1
}

is_pkg_enabled() {
  # Returns 0 if installed and NOT in disabled list
  has_pkg "$1" || return 1
  if pm list packages -d 2>/dev/null | grep -qx "package:$1"; then
    return 1
  fi
  return 0
}

is_protected_pkg() {
  pkg="$1"
  case "$pkg" in
    android|"$REPLICA_PKG"|com.android.systemui|com.android.settings|com.android.phone|\
    com.android.server.telecom|com.android.providers.*|com.android.mms|\
    com.android.dialer|com.google.android.dialer|com.android.contacts|\
    com.google.android.contacts|com.google.android.apps.messaging|\
    com.android.deskclock|com.google.android.deskclock|com.android.camera|\
    com.android.camera2|com.google.android.gms|com.google.android.gsf|\
    com.android.shell|com.android.permissioncontroller|com.android.packageinstaller|\
    com.google.android.inputmethod.*|com.android.inputmethod.*|com.miui.home|\
    com.mi.android.globallauncher|com.miui.securitycenter|com.miui.powerkeeper|\
    com.miui.securityadd|com.xiaomi.finddevice)
      return 0 ;;
  esac
  for p in $PROTECT_PKGS; do
    [ "$pkg" = "$p" ] && return 0
  done
  if [ -n "${orig_home_pkg:-}" ] && [ "$pkg" = "$orig_home_pkg" ]; then
    return 0
  fi
  if [ -f "$ALLOWLIST_FILE" ]; then
    while IFS= read -r ap || [ -n "$ap" ]; do
      ap="$(echo "$ap" | sed 's/#.*//;s/[[:space:]]//g')"
      [ -n "$ap" ] && [ "$pkg" = "$ap" ] && return 0
    done < "$ALLOWLIST_FILE"
  fi
  if [ -n "${orig_ime_pkg:-}" ] && [ "$pkg" = "$orig_ime_pkg" ]; then
    return 0
  fi
  return 1
}

set_master_sync() {
  mode="$1" # true | false
  # Prefer clean Java app_process helper shipped inside companion APK (no fragile binder codes)
  apk_path="$(pm path "$REPLICA_PKG" 2>/dev/null | head -n 1 | sed 's/^package://')"
  if [ -n "$apk_path" ]; then
    run_cmd env CLASSPATH="$apk_path" app_process /system/bin com.upsm.replica.RootSyncHelper "$mode" && return 0
  fi
  log "WARN: RootSyncHelper unavailable (companion APK not installed); skipping master auto-sync=$mode"
  return 1
}

get_master_sync() {
  apk_path="$(pm path "$REPLICA_PKG" 2>/dev/null | head -n 1 | sed 's/^package://')"
  if [ -n "$apk_path" ]; then
    res="$(CLASSPATH="$apk_path" app_process /system/bin com.upsm.replica.RootSyncHelper get 2>/dev/null | tr -d '\r')"
    case "$res" in
      true|false) printf '%s' "$res"; return 0 ;;
    esac
  fi
  printf '%s' "__UNSET__"
}

set_bt_state() {
  target="$1" # enable | disable
  if command -v cmd >/dev/null 2>&1; then
    run_cmd cmd bluetooth_manager "$target" && return 0
  fi
  run_cmd svc bluetooth "$target" || true
}

set_wifi_state() {
  target="$1" # enable | disable
  if [ "$target" = "disable" ]; then
    run_cmd cmd wifi set-wifi-enabled disabled || run_cmd svc wifi disable || true
  else
    run_cmd cmd wifi set-wifi-enabled enabled || run_cmd svc wifi enable || true
  fi
}

set_data_state() {
  target="$1" # enable | disable
  run_cmd cmd phone data "$target" || run_cmd svc data "$target" || true
}

set_location_state() {
  mode="$1" # 0 | 3 | etc
  if [ "$mode" = "0" ]; then
    run_cmd cmd location set-location-enabled false || true
  else
    run_cmd cmd location set-location-enabled true || true
  fi
  s_put secure location_mode "$mode"
}

get_default_home_pkg() {
  r="$(cmd role get-role-holders --user 0 android.app.role.HOME 2>/dev/null | head -n 1 | tr -d '\r')"
  if [ -n "$r" ] && [ "$r" != "$REPLICA_PKG" ] && [ "$r" != "android" ]; then
    printf '%s' "$r"
    return 0
  fi
  comp="$(cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN 2>/dev/null | tail -n 1 | tr -d '\r')"
  case "$comp" in
    android/*) printf '%s' "" ;;
    */*) printf '%s' "${comp%%/*}" ;;
    *) printf '%s' "" ;;
  esac
}

get_default_ime_pkg() {
  ime="$(settings get secure default_input_method 2>/dev/null | tr -d '\r')"
  case "$ime" in
    */*) printf '%s' "${ime%%/*}" ;;
    *) printf '%s' "" ;;
  esac
}

snapshot_state() {
  : > "$STATE_ENV.tmp"
  oh_pkg="$(get_default_home_pkg)"
  oi_pkg="$(get_default_ime_pkg)"
  save_kv orig_home_pkg "$oh_pkg"
  save_kv orig_ime_pkg "$oi_pkg"
  save_kv orig_master_sync "$(get_master_sync)"

  # Standard Android settings
  save_kv orig_low_power "$(s_get global low_power)"
  save_kv orig_low_power_sticky "$(s_get global low_power_sticky)"
  save_kv orig_window_anim "$(s_get global window_animation_scale)"
  save_kv orig_transition_anim "$(s_get global transition_animation_scale)"
  save_kv orig_animator_scale "$(s_get global animator_duration_scale)"
  save_kv orig_bt_on "$(s_get global bluetooth_on)"
  save_kv orig_wifi_on "$(s_get global wifi_on)"
  save_kv orig_mobile_data "$(s_get global mobile_data)"
  save_kv orig_net_rec "$(s_get global network_recommendations_enabled)"
  save_kv orig_force_fsg_nav "$(s_get global force_fsg_nav_bar)"
  save_kv orig_use_gesture_v3 "$(s_get global use_gesture_version_three)"

  save_kv orig_location_mode "$(s_get secure location_mode)"
  save_kv orig_ui_night_mode "$(s_get secure ui_night_mode)"
  save_kv orig_navigation_mode "$(s_get secure navigation_mode)"
  save_kv orig_lock_show_notifs "$(s_get secure lock_screen_show_notifications)"
  save_kv orig_auto_download "$(s_get secure auto_download)"
  save_kv orig_auto_update "$(s_get secure auto_update)"
  save_kv orig_miui_refresh_rate "$(s_get secure miui_refresh_rate)"
  save_kv orig_user_refresh_rate "$(s_get secure user_refresh_rate)"
  save_kv orig_doze_always_on "$(s_get secure doze_always_on)"

  save_kv orig_peak_refresh_rate "$(s_get system peak_refresh_rate)"
  save_kv orig_min_refresh_rate "$(s_get system min_refresh_rate)"
  save_kv orig_screen_brightness "$(s_get system screen_brightness)"
  save_kv orig_screen_brightness_mode "$(s_get system screen_brightness_mode)"
  save_kv orig_screen_off_timeout "$(s_get system screen_off_timeout)"
  save_kv orig_dtmf_tone "$(s_get system dtmf_tone)"
  save_kv orig_notif_light_pulse "$(s_get system notification_light_pulse)"
  save_kv orig_vibrate_normal "$(s_get system vibrate_in_normal)"
  save_kv orig_vibrate_ring "$(s_get system vibrate_when_ringing)"
  save_kv orig_haptic_feedback "$(s_get system haptic_feedback_enabled)"

  # HyperOS / MIUI specific keys (only restored if originally set)
  save_kv orig_hyperos_save "$(s_get system POWER_SAVE_MODE_OPEN)"
  save_kv orig_hyperos_supersave "$(s_get system power_supersave_mode_open)"
  save_kv orig_hyperos_hide_mode "$(s_get system POWER_SAVE_PRE_HIDE_MODE)"
  save_kv orig_hyperos_balanced "$(s_get system POWER_BALANCED_MODE_OPEN)"
  save_kv orig_hyperos_color_scheme "$(s_get secure color_scheme)"
  save_kv orig_hyperos_face_unlock "$(s_get secure face_unlcok_apply_for_lock)"
  save_kv orig_hyperos_lock_wp_type "$(s_get secure flag_lock_wallpaper_type)"
  save_kv orig_hyperos_wp_fx1 "$(s_get secure wallpaper_effect_type_1)"
  save_kv orig_hyperos_sidebar "$(s_get secure sidebar_bounds)"
  save_kv orig_hyperos_fc_ver "$(s_get secure fastconnect_version_control_flag)"
  save_kv orig_hyperos_fc_scan "$(s_get global is_fastconnect_scan_enable)"
  save_kv orig_hyperos_fc_btoff "$(s_get global miui_disable_fast_connect_bt_off)"
  save_kv orig_hyperos_bt_proc "$(s_get global miui_process_start_by_bt_on)"
  save_kv orig_hyperos_bt_voip "$(s_get global bluetooth_voip_not_black_device)"
  save_kv orig_hyperos_pc_enter "$(s_get secure pc_security_center_super_power_mode_enter_local)"
  save_kv orig_hyperos_s_click "$(s_get system power_center_sound_mode_click)"
  save_kv orig_hyperos_s_del "$(s_get system power_center_sound_mode_delete)"
  save_kv orig_hyperos_s_dial "$(s_get system power_center_sound_mode_dialer)"
  save_kv orig_hyperos_s_lock "$(s_get system power_center_sound_mode_lock)"
  save_kv orig_hyperos_s_ss "$(s_get system power_center_sound_mode_screenshot)"
  save_kv orig_hyperos_w_notif "$(s_get system power_center_wakeup_notification)"
  save_kv orig_hyperos_w_pick "$(s_get system power_center_wakeup_pickup)"

  # Data Saver status
  bg_raw="$(cmd netpolicy get restrict-background 2>/dev/null | tr -d '\r')"
  case "$bg_raw" in
    *enabled*) save_kv orig_restrict_bg "true" ;;
    *) save_kv orig_restrict_bg "false" ;;
  esac

  mv -f "$STATE_ENV.tmp" "$STATE_ENV"
}

apply_cpu_limit() {
  [ "$ENABLE_CPU_LIMIT" = "1" ] || return 0
  : > "$CPU_RECORD"
  for c in "$SYS_CPU_ROOT"/cpu[0-9]*; do
    [ -d "$c" ] || continue
    name="$(basename "$c")"
    idx="${name#cpu}"
    orig_on="1"
    [ -f "$c/online" ] && orig_on="$(cat "$c/online" 2>/dev/null || echo 1)"
    orig_max=""
    hw_max=""
    [ -f "$c/cpufreq/scaling_max_freq" ] && orig_max="$(cat "$c/cpufreq/scaling_max_freq" 2>/dev/null)"
    [ -f "$c/cpufreq/cpuinfo_max_freq" ] && hw_max="$(cat "$c/cpufreq/cpuinfo_max_freq" 2>/dev/null)"
    printf '%s|%s|%s\n' "$name" "$orig_on" "$orig_max" >> "$CPU_RECORD"

    if [ -n "$hw_max" ] && [ -f "$c/cpufreq/scaling_max_freq" ]; then
      target_max=$((hw_max * CPU_MAX_PERCENT / 100))
      # Clamp to lowest available frequency if list exists
      if [ -f "$c/cpufreq/scaling_available_frequencies" ]; then
        chosen=""
        for f in $(cat "$c/cpufreq/scaling_available_frequencies" 2>/dev/null); do
          if [ "$f" -le "$target_max" ]; then
            if [ -z "$chosen" ] || [ "$f" -gt "$chosen" ]; then
              chosen="$f"
            fi
          fi
        done
        [ -n "$chosen" ] && target_max="$chosen"
      fi
      if [ "$DRY_RUN" = "1" ]; then
        echo "DRY:write $c/cpufreq/scaling_max_freq=$target_max" >> "$LOG_FILE"
      else
        chmod 0644 "$c/cpufreq/scaling_max_freq" 2>/dev/null || true
        printf '%s' "$target_max" > "$c/cpufreq/scaling_max_freq" 2>/dev/null || true
      fi
    fi

    for off_idx in $CPU_OFFLINE_CORES; do
      if [ "$idx" = "$off_idx" ] && [ "$idx" != "0" ] && [ -f "$c/online" ]; then
        if [ "$DRY_RUN" = "1" ]; then
          echo "DRY:write $c/online=0" >> "$LOG_FILE"
        else
          printf '0' > "$c/online" 2>/dev/null || true
        fi
      fi
    done
  done
}

restore_cpu_limit() {
  [ -f "$CPU_RECORD" ] || return 0
  while IFS='|' read -r name orig_on orig_max || [ -n "$name" ]; do
    [ -n "$name" ] || continue
    c="$SYS_CPU_ROOT/$name"
    [ -d "$c" ] || continue
    if [ -f "$c/online" ] && [ -n "$orig_on" ]; then
      if [ "$DRY_RUN" = "1" ]; then
        echo "DRY:write $c/online=$orig_on" >> "$LOG_FILE"
      else
        printf '%s' "$orig_on" > "$c/online" 2>/dev/null || true
      fi
    fi
    if [ -f "$c/cpufreq/scaling_max_freq" ] && [ -n "$orig_max" ]; then
      if [ "$DRY_RUN" = "1" ]; then
        echo "DRY:write $c/cpufreq/scaling_max_freq=$orig_max" >> "$LOG_FILE"
      else
        chmod 0644 "$c/cpufreq/scaling_max_freq" 2>/dev/null || true
        printf '%s' "$orig_max" > "$c/cpufreq/scaling_max_freq" 2>/dev/null || true
      fi
    fi
  done < "$CPU_RECORD"
  rm -f "$CPU_RECORD"
}

kill_bg_apps() {
  [ "$ENABLE_KILL_BG_APPS" = "1" ] || return 0
  : > "$KILLED_RECORD"
  : > "$FCM_RECORD"
  # Force-stop installed third-party packages not protected/allowlisted
  for line in $(pm list packages -3 2>/dev/null | tr -d '\r'); do
    pkg="${line#package:}"
    [ -n "$pkg" ] || continue
    if is_protected_pkg "$pkg"; then
      continue
    fi
    printf '%s\n' "$pkg" >> "$FCM_RECORD"
    run_cmd am force-stop "$pkg"
    printf '%s\n' "$pkg" >> "$KILLED_RECORD"
  done
  run_cmd am kill-all
}

disable_bloat_pkgs() {
  [ "$ENABLE_DISABLE_PKGS" = "1" ] || return 0
  [ -f "$DISABLE_FILE" ] || return 0
  : > "$DISABLED_RECORD"
  while IFS= read -r pkg || [ -n "$pkg" ]; do
    pkg="$(echo "$pkg" | sed 's/#.*//;s/[[:space:]]//g')"
    [ -n "$pkg" ] || continue
    if is_protected_pkg "$pkg"; then
      log "SKIP_PROTECTED:$pkg"
      continue
    fi
    if is_pkg_enabled "$pkg"; then
      if run_cmd pm disable-user --user 0 "$pkg"; then
        printf '%s\n' "$pkg" >> "$DISABLED_RECORD"
        log "DISABLED:$pkg"
      fi
    fi
  done < "$DISABLE_FILE"
}

restore_disabled_pkgs() {
  [ -f "$DISABLED_RECORD" ] || return 0
  while IFS= read -r pkg || [ -n "$pkg" ]; do
    [ -n "$pkg" ] || continue
    run_cmd pm enable --user 0 "$pkg"
    log "REENABLED:$pkg"
  done < "$DISABLED_RECORD"
  rm -f "$DISABLED_RECORD"
}

apply_statusbar_lock() {
  [ "$ENABLE_STATUSBAR_LOCK" = "1" ] || return 0
  run_cmd cmd statusbar send-disable-flag recents notification-peek statusbar-expansion
}

restore_statusbar_lock() {
  run_cmd cmd statusbar send-disable-flag none
}

apply_home_swap() {
  [ "$ENABLE_HOME_SWAP" = "1" ] || return 0
  if has_pkg "$REPLICA_PKG"; then
    run_cmd pm enable "$REPLICA_LAUNCHER_CMP"
    run_cmd cmd role add-role-holder --user 0 android.app.role.HOME "$REPLICA_PKG"
    run_cmd am start -W -a android.intent.action.MAIN -c android.intent.category.HOME -n "$REPLICA_LAUNCHER_CMP"
  else
    log "WARN: Companion APK ($REPLICA_PKG) not installed; skipping HOME swap."
  fi
}

restore_home_swap() {
  if [ -n "${orig_home_pkg:-}" ] && [ "$orig_home_pkg" != "$REPLICA_PKG" ] && [ "$orig_home_pkg" != "android" ]; then
    run_cmd cmd role add-role-holder --user 0 android.app.role.HOME "$orig_home_pkg"
  fi
  if has_pkg "$REPLICA_PKG"; then
    run_cmd pm disable "$REPLICA_LAUNCHER_CMP"
  fi
  if [ -n "${orig_home_pkg:-}" ] && [ "$orig_home_pkg" != "android" ]; then
    run_cmd am start -a android.intent.action.MAIN -c android.intent.category.HOME
  fi
}

cmd_on() {
  acquire_lock
  cur="$(get_journal)"
  if [ "$cur" = "ACTIVE" ]; then
    log "Already ACTIVE. Run 'upsmctl off' to exit or 'upsmctl cleanmem' to clean memory."
    exit 0
  fi

  emit_progress 5 "Snapshotting original state"
  set_journal "ENTERING"
  if [ ! -f "$STATE_ENV" ]; then
    snapshot_state
  fi
  . "$STATE_ENV"

  emit_progress 15 "Setting power mode flags"
  s_put_if_exists system POWER_SAVE_MODE_OPEN 1
  s_put_if_exists system power_supersave_mode_open 1
  s_put_if_exists system POWER_SAVE_PRE_HIDE_MODE ultimate
  s_put_if_exists system POWER_BALANCED_MODE_OPEN 0
  s_put_if_exists secure pc_security_center_super_power_mode_enter_local 1
  if [ "$ENABLE_AOSP_LOW_POWER" = "1" ]; then
    run_cmd cmd power set-mode 1 || s_put global low_power 1
    s_put global low_power_sticky 1
  fi
  if [ "$SUPPRESS_AOD" = "1" ]; then
    run_cmd cmd power suppress-ambient-display upsm_replica true
    s_put_if_exists secure doze_always_on 0
  fi

  emit_progress 28 "Applying display & refresh rate policy"
  if [ -n "$TARGET_REFRESH_RATE" ]; then
    s_put system peak_refresh_rate "$TARGET_REFRESH_RATE"
    s_put system min_refresh_rate "$TARGET_REFRESH_RATE"
    s_put_if_exists secure miui_refresh_rate "$TARGET_REFRESH_RATE"
    s_put_if_exists secure user_refresh_rate "$TARGET_REFRESH_RATE"
  fi
  if [ "$SET_BRIGHTNESS" = "1" ]; then
    s_put system screen_brightness_mode 0
    s_put system screen_brightness "$TARGET_BRIGHTNESS"
  fi
  [ -n "$TARGET_TIMEOUT_MS" ] && s_put system screen_off_timeout "$TARGET_TIMEOUT_MS"
  if [ "$DISABLE_ANIMATIONS" = "1" ]; then
    s_put global window_animation_scale 0.0
    s_put global transition_animation_scale 0.0
    s_put global animator_duration_scale 0.0
  fi
  [ "$ENABLE_DARK_MODE" = "1" ] && run_cmd cmd uimode night yes

  emit_progress 40 "Applying audio, vibration & lockscreen policy"
  [ "$DISABLE_DTMF_TONE" = "1" ] && s_put system dtmf_tone 0
  [ "$DISABLE_NOTIF_PULSE" = "1" ] && s_put system notification_light_pulse 0
  if [ "$DISABLE_VIBRATION" = "1" ]; then
    s_put system vibrate_in_normal 0
    s_put system vibrate_when_ringing 0
  fi
  [ "$DISABLE_HAPTIC" = "1" ] && s_put system haptic_feedback_enabled 0
  [ "$HIDE_LOCKSCREEN_NOTIFS" = "1" ] && s_put secure lock_screen_show_notifications 0
  if [ "$DISABLE_AUTO_UPDATES" = "1" ]; then
    s_put_if_exists secure auto_download 0
    s_put_if_exists secure auto_update 0
  fi
  [ "$DISABLE_NET_RECOMMENDATIONS" = "1" ] && s_put global network_recommendations_enabled 0
  # HyperOS extra presentation flags (only applied when device supports them)
  s_put_if_exists secure color_scheme 1
  s_put_if_exists secure face_unlcok_apply_for_lock 0
  s_put_if_exists secure flag_lock_wallpaper_type super_save_power
  s_put_if_exists secure wallpaper_effect_type_1 0
  s_put_if_exists secure sidebar_bounds ""
  s_put_if_exists system power_center_sound_mode_click 0
  s_put_if_exists system power_center_sound_mode_delete 0
  s_put_if_exists system power_center_sound_mode_dialer 1
  s_put_if_exists system power_center_sound_mode_lock 0
  s_put_if_exists system power_center_sound_mode_screenshot 0
  s_put_if_exists system power_center_wakeup_notification 0
  s_put_if_exists system power_center_wakeup_pickup 0

  emit_progress 52 "Turning off radios & background sync"
  if [ "$DISABLE_BLUETOOTH" = "1" ]; then
    set_bt_state disable
    s_put_if_exists secure fastconnect_version_control_flag 0
    s_put_if_exists global is_fastconnect_scan_enable 0
    s_put_if_exists global miui_disable_fast_connect_bt_off 1
    s_put_if_exists global miui_process_start_by_bt_on 0
    s_put_if_exists global bluetooth_voip_not_black_device 0
  fi
  [ "$DISABLE_WIFI" = "1" ] && set_wifi_state disable
  [ "$DISABLE_MOBILE_DATA" = "1" ] && set_data_state disable
  [ "$DISABLE_LOCATION" = "1" ] && set_location_state 0
  [ "$DISABLE_MASTER_SYNC" = "1" ] && set_master_sync false
  [ "$ENABLE_DATA_SAVER" = "1" ] && run_cmd cmd netpolicy set restrict-background true

  emit_progress 64 "Applying Doze & optional CPU cap"
  case "$FORCE_DOZE_MODE" in
    light) run_cmd cmd deviceidle force-idle light ;;
    deep)  run_cmd cmd deviceidle force-idle deep ;;
  esac
  # Ensure companion + allowlisted packages are Doze-whitelisted
  has_pkg "$REPLICA_PKG" && run_cmd cmd deviceidle whitelist +"$REPLICA_PKG"
  if [ -f "$ALLOWLIST_FILE" ]; then
    while IFS= read -r ap || [ -n "$ap" ]; do
      ap="$(echo "$ap" | sed 's/#.*//;s/[[:space:]]//g')"
      [ -n "$ap" ] && has_pkg "$ap" && run_cmd cmd deviceidle whitelist +"$ap"
    done < "$ALLOWLIST_FILE"
  fi
  apply_cpu_limit

  emit_progress 76 "Force-stopping background apps"
  kill_bg_apps

  emit_progress 86 "Disabling non-essential system packages"
  disable_bloat_pkgs

  emit_progress 94 "Swapping HOME role & locking SystemUI"
  if [ "$FORCE_THREE_BUTTON_NAV" = "1" ]; then
    s_put secure navigation_mode 0
    s_put_if_exists global force_fsg_nav_bar 0
    s_put_if_exists global use_gesture_version_three 0
  fi
  apply_statusbar_lock
  apply_home_swap

  set_journal "ACTIVE"
  emit_progress 100 "Ultra Power Saving Mode ACTIVE"
}

cmd_off() {
  acquire_lock
  if [ ! -f "$STATE_ENV" ]; then
    log "WARN: No state.env snapshot found; performing safe emergency unlock only."
    set_journal "EXITING"
    restore_statusbar_lock
    run_cmd cmd power set-mode 0
    run_cmd cmd power suppress-ambient-display upsm_replica false
    run_cmd cmd deviceidle unforce
    restore_disabled_pkgs
    restore_cpu_limit
    if has_pkg "$REPLICA_PKG"; then
      run_cmd pm disable "$REPLICA_LAUNCHER_CMP"
    fi
    set_journal "OFF"
    emit_progress 100 "Emergency unlock complete"
    exit 0
  fi

  set_journal "EXITING"
  . "$STATE_ENV"

  emit_progress 10 "Restoring power mode flags"
  s_put_if_exists system power_supersave_mode_open "${orig_hyperos_supersave:-0}"
  s_put_if_exists system POWER_SAVE_MODE_OPEN "${orig_hyperos_save:-0}"
  s_put_if_exists system POWER_SAVE_PRE_HIDE_MODE "${orig_hyperos_hide_mode:-enhance}"
  s_put_if_exists system POWER_BALANCED_MODE_OPEN "${orig_hyperos_balanced:-0}"
  s_put_if_exists secure pc_security_center_super_power_mode_enter_local "${orig_hyperos_pc_enter:-0}"

  emit_progress 25 "Restoring HOME launcher & SystemUI"
  restore_home_swap
  restore_statusbar_lock
  s_put secure navigation_mode "${orig_navigation_mode:-__UNSET__}"
  s_put_if_exists global force_fsg_nav_bar "${orig_force_fsg_nav:-__UNSET__}"
  s_put_if_exists global use_gesture_version_three "${orig_use_gesture_v3:-__UNSET__}"

  emit_progress 45 "Re-enabling disabled packages"
  restore_disabled_pkgs

  emit_progress 58 "Restoring CPU & Doze"
  restore_cpu_limit
  run_cmd cmd deviceidle unforce
  run_cmd cmd power suppress-ambient-display upsm_replica false
  s_put_if_exists secure doze_always_on "${orig_doze_always_on:-__UNSET__}"

  # Fix HyperOS leak bug: explicitly restore exact pre-UPSM low_power & sticky!
  if [ "${orig_low_power:-0}" = "1" ]; then
    run_cmd cmd power set-mode 1 || s_put global low_power 1
  else
    run_cmd cmd power set-mode 0 || s_put global low_power 0
  fi
  s_put global low_power_sticky "${orig_low_power_sticky:-0}"

  emit_progress 72 "Restoring radios, location, sync & data saver"
  if [ "${orig_bt_on:-0}" = "1" ]; then
    set_bt_state enable
  elif [ "$DISABLE_BLUETOOTH" = "1" ]; then
    set_bt_state disable
  fi
  s_put_if_exists secure fastconnect_version_control_flag "${orig_hyperos_fc_ver:-__UNSET__}"
  s_put_if_exists global is_fastconnect_scan_enable "${orig_hyperos_fc_scan:-__UNSET__}"
  s_put_if_exists global miui_disable_fast_connect_bt_off "${orig_hyperos_fc_btoff:-__UNSET__}"
  s_put_if_exists global miui_process_start_by_bt_on "${orig_hyperos_bt_proc:-__UNSET__}"
  s_put_if_exists global bluetooth_voip_not_black_device "${orig_hyperos_bt_voip:-__UNSET__}"

  if [ "${orig_wifi_on:-0}" != "0" ] && [ "${orig_wifi_on:-__UNSET__}" != "__UNSET__" ]; then
    set_wifi_state enable
  fi
  if [ "${orig_mobile_data:-0}" = "1" ] && [ "$DISABLE_MOBILE_DATA" = "1" ]; then
    set_data_state enable
  fi
  set_location_state "${orig_location_mode:-3}"
  if [ "${orig_master_sync:-__UNSET__}" = "true" ] || [ "${orig_master_sync:-__UNSET__}" = "false" ]; then
    set_master_sync "$orig_master_sync"
  fi
  run_cmd cmd netpolicy set restrict-background "${orig_restrict_bg:-false}"

  emit_progress 88 "Restoring display, animations, sound & vibration"
  s_put system peak_refresh_rate "${orig_peak_refresh_rate:-__UNSET__}"
  s_put system min_refresh_rate "${orig_min_refresh_rate:-__UNSET__}"
  s_put_if_exists secure miui_refresh_rate "${orig_miui_refresh_rate:-__UNSET__}"
  s_put_if_exists secure user_refresh_rate "${orig_user_refresh_rate:-__UNSET__}"
  s_put system screen_brightness "${orig_screen_brightness:-__UNSET__}"
  s_put system screen_brightness_mode "${orig_screen_brightness_mode:-__UNSET__}"
  s_put system screen_off_timeout "${orig_screen_off_timeout:-__UNSET__}"
  s_put global window_animation_scale "${orig_window_anim:-1.0}"
  s_put global transition_animation_scale "${orig_transition_anim:-1.0}"
  s_put global animator_duration_scale "${orig_animator_scale:-1.0}"
  case "${orig_ui_night_mode:-0}" in
    2) run_cmd cmd uimode night yes ;;
    1) run_cmd cmd uimode night no ;;
    *) run_cmd cmd uimode night auto ;;
  esac
  s_put system dtmf_tone "${orig_dtmf_tone:-__UNSET__}"
  s_put system notification_light_pulse "${orig_notif_light_pulse:-__UNSET__}"
  s_put system vibrate_in_normal "${orig_vibrate_normal:-__UNSET__}"
  s_put system vibrate_when_ringing "${orig_vibrate_ring:-__UNSET__}"
  s_put system haptic_feedback_enabled "${orig_haptic_feedback:-__UNSET__}"
  s_put secure lock_screen_show_notifications "${orig_lock_show_notifs:-__UNSET__}"
  s_put_if_exists secure auto_download "${orig_auto_download:-__UNSET__}"
  s_put_if_exists secure auto_update "${orig_auto_update:-__UNSET__}"
  s_put global network_recommendations_enabled "${orig_net_rec:-__UNSET__}"

  # Restore HyperOS presentation flags cleanly
  s_put_if_exists secure color_scheme "${orig_hyperos_color_scheme:-__UNSET__}"
  s_put_if_exists secure face_unlcok_apply_for_lock "${orig_hyperos_face_unlock:-__UNSET__}"
  s_put_if_exists secure flag_lock_wallpaper_type "${orig_hyperos_lock_wp_type:-__UNSET__}"
  s_put_if_exists secure wallpaper_effect_type_1 "${orig_hyperos_wp_fx1:-__UNSET__}"
  if [ "${orig_hyperos_sidebar:-__UNSET__}" != "__UNSET__" ]; then
    s_put secure sidebar_bounds "$orig_hyperos_sidebar"
  fi
  s_put_if_exists system power_center_sound_mode_click "${orig_hyperos_s_click:-__UNSET__}"
  s_put_if_exists system power_center_sound_mode_delete "${orig_hyperos_s_del:-__UNSET__}"
  s_put_if_exists system power_center_sound_mode_dialer "${orig_hyperos_s_dial:-__UNSET__}"
  s_put_if_exists system power_center_sound_mode_lock "${orig_hyperos_s_lock:-__UNSET__}"
  s_put_if_exists system power_center_sound_mode_screenshot "${orig_hyperos_s_ss:-__UNSET__}"
  s_put_if_exists system power_center_wakeup_notification "${orig_hyperos_w_notif:-__UNSET__}"
  s_put_if_exists system power_center_wakeup_pickup "${orig_hyperos_w_pick:-__UNSET__}"

  rm -f "$STATE_ENV" "$KILLED_RECORD" "$FCM_RECORD"
  set_journal "OFF"
  emit_progress 100 "Normal mode restored completely"
}

cmd_reapply_volatile() {
  [ "$(get_journal)" = "ACTIVE" ] || exit 0
  acquire_lock
  apply_statusbar_lock
  case "$FORCE_DOZE_MODE" in
    light) run_cmd cmd deviceidle force-idle light ;;
    deep)  run_cmd cmd deviceidle force-idle deep ;;
  esac
  apply_cpu_limit
  log "Volatile UPSM policies re-applied after boot"
}

cmd_status() {
  st="$(get_journal)"
  echo "state=$st"
  echo "home_role=$(cmd role get-role-holders --user 0 android.app.role.HOME 2>/dev/null | head -n 1)"
  echo "low_power=$(s_get global low_power)"
  echo "low_power_sticky=$(s_get global low_power_sticky)"
  echo "refresh_rate=$(s_get system peak_refresh_rate)"
  echo "timeout_ms=$(s_get system screen_off_timeout)"
  echo "brightness=$(s_get system screen_brightness)"
  echo "bt=$(s_get global bluetooth_on)"
  echo "wifi=$(s_get global wifi_on)"
  echo "location=$(s_get secure location_mode)"
  echo "disabled_by_upsm=$( [ -f "$DISABLED_RECORD" ] && wc -l < "$DISABLED_RECORD" || echo 0 )"
  echo "killed_last_run=$( [ -f "$KILLED_RECORD" ] && wc -l < "$KILLED_RECORD" || echo 0 )"
  echo "backup_exists=$( [ -f "$STATE_ENV" ] && echo yes || echo no )"
}

cmd_allowlist() {
  op="$1"
  shift
  case "$op" in
    set)
      : > "$ALLOWLIST_FILE.tmp"
      for p in "$@"; do
        [ -n "$p" ] && printf '%s\n' "$p" >> "$ALLOWLIST_FILE.tmp"
      done
      mv -f "$ALLOWLIST_FILE.tmp" "$ALLOWLIST_FILE"
      chmod 0644 "$ALLOWLIST_FILE"
      log "Allowlist updated ($# entries)"
      ;;
    add)
      touch "$ALLOWLIST_FILE"
      for p in "$@"; do
        grep -qx "$p" "$ALLOWLIST_FILE" 2>/dev/null || printf '%s\n' "$p" >> "$ALLOWLIST_FILE"
      done
      log "Added to allowlist: $*"
      ;;
    rm)
      [ -f "$ALLOWLIST_FILE" ] || exit 0
      for p in "$@"; do
        grep -vx "$p" "$ALLOWLIST_FILE" > "$ALLOWLIST_FILE.tmp" 2>/dev/null || true
        mv -f "$ALLOWLIST_FILE.tmp" "$ALLOWLIST_FILE"
      done
      log "Removed from allowlist: $*"
      ;;
    *)
      [ -f "$ALLOWLIST_FILE" ] && cat "$ALLOWLIST_FILE"
      ;;
  esac
}

case "${1:-status}" in
  on) cmd_on ;;
  off|recover) cmd_off ;;
  toggle)
    if [ "$(get_journal)" = "ACTIVE" ]; then
      cmd_off
    else
      cmd_on
    fi
    ;;
  cleanmem)
    acquire_lock
    if [ -f "$STATE_ENV" ]; then . "$STATE_ENV"; fi
    kill_bg_apps
    log "CLEANMEM_DONE"
    ;;
  reapply-volatile) cmd_reapply_volatile ;;
  status) cmd_status ;;
  allow-list) cmd_allowlist show ;;
  allow-set) shift; cmd_allowlist set "$@" ;;
  allow-add) shift; cmd_allowlist add "$@" ;;
  allow-rm) shift; cmd_allowlist rm "$@" ;;
  *)
    echo "Usage: upsmctl {on|off|toggle|cleanmem|status|recover|allow-list|allow-set|allow-add|allow-rm}"
    exit 1
    ;;
esac
