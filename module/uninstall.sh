#!/system/bin/sh
# Guaranteed rollback when UPSM Replica Magisk/KSU/APatch module is removed.

ENGINE="/data/adb/upsm_replica/upsm_engine.sh"
if [ -x "$ENGINE" ]; then
  sh "$ENGINE" off >> /data/adb/upsm_replica/state/upsm.log 2>&1 || sh "$ENGINE" recover >> /data/adb/upsm_replica/state/upsm.log 2>&1
fi

rm -rf /data/adb/upsm_replica
exit 0
