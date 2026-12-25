#!/system/bin/sh
# Boot-time safety watchdog for UPSM Replica.
# Waits for boot_completed, then recovers cleanly if the device crashed/rebooted
# mid-transition (ENTERING or EXITING). If ACTIVE, re-applies volatile runtime locks.

ENGINE="/data/adb/upsm_replica/upsm_engine.sh"
STATE_FILE="/data/adb/upsm_replica/state/journal.state"

# Wait for Android boot completion
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 120 ]; do
  sleep 2
  i=$((i + 1))
done
sleep 5

[ -x "$ENGINE" ] || exit 0
[ -f "$STATE_FILE" ] || exit 0

STATE="$(cat "$STATE_FILE" 2>/dev/null)"
case "$STATE" in
  ENTERING|EXITING)
    sh "$ENGINE" recover >> /data/adb/upsm_replica/state/upsm.log 2>&1
    ;;
  ACTIVE)
    # Re-apply volatile statusbar lock / optional CPU cap after reboot
    sh "$ENGINE" reapply-volatile >> /data/adb/upsm_replica/state/upsm.log 2>&1
    ;;
esac

exit 0
