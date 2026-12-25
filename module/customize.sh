#!/system/bin/sh
# Magisk / KernelSU / APatch installer script for UPSM Replica

SKIPUNZIP=0
DATA_DIR="/data/adb/upsm_replica"
STATE_DIR="$DATA_DIR/state"

ui_print "*********************************************"
ui_print "  UPSM Replica (HyperOS 3.0 Clone) v1.0.0   "
ui_print "  Supports Magisk / KernelSU / APatch       "
ui_print "*********************************************"

mkdir -p "$DATA_DIR" "$STATE_DIR"

# Install engine (always update engine script)
cp -f "$MODPATH/data/upsm_engine.sh" "$DATA_DIR/upsm_engine.sh"
chmod 0755 "$DATA_DIR/upsm_engine.sh"
chmod 0755 "$MODPATH/system/bin/upsmctl"
chmod 0755 "$MODPATH/service.sh"
chmod 0755 "$MODPATH/uninstall.sh"

# Preserve user-customized config/allowlist/disable list across upgrades
if [ ! -f "$DATA_DIR/config.conf" ]; then
  cp -f "$MODPATH/data/default_config.conf" "$DATA_DIR/config.conf"
  ui_print "- Installed default config: $DATA_DIR/config.conf"
else
  ui_print "- Keeping existing config: $DATA_DIR/config.conf"
fi

if [ ! -f "$DATA_DIR/disable_pkgs.txt" ]; then
  cp -f "$MODPATH/data/default_disable_pkgs.txt" "$DATA_DIR/disable_pkgs.txt"
  ui_print "- Installed default disable list: $DATA_DIR/disable_pkgs.txt"
else
  ui_print "- Keeping existing disable list: $DATA_DIR/disable_pkgs.txt"
fi

if [ ! -f "$DATA_DIR/allowlist.txt" ]; then
  cat << 'EOF' > "$DATA_DIR/allowlist.txt"
com.android.dialer
com.google.android.dialer
com.android.contacts
com.google.android.contacts
com.android.mms
com.google.android.apps.messaging
com.android.deskclock
com.google.android.deskclock
com.android.camera
com.android.camera2
EOF
  ui_print "- Created default allowlist: $DATA_DIR/allowlist.txt"
fi

chmod 0644 "$DATA_DIR/config.conf" "$DATA_DIR/disable_pkgs.txt" "$DATA_DIR/allowlist.txt"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/system/bin/upsmctl" 0 2000 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

ui_print "- Done! After reboot run: su -c 'upsmctl status'"
