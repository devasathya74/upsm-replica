#!/system/bin/sh
# Builds flashable Magisk / KernelSU / APatch zip from ../module/
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
MOD_DIR="$SCRIPT_DIR/../module"
OUT_ZIP="$SCRIPT_DIR/upsm_replica_magisk_v1.0.zip"

chmod 0755 "$MOD_DIR/customize.sh" "$MOD_DIR/service.sh" "$MOD_DIR/uninstall.sh" \
  "$MOD_DIR/system/bin/upsmctl" "$MOD_DIR/data/upsm_engine.sh"

rm -f "$OUT_ZIP"
(
  cd "$MOD_DIR"
  zip -r9 "$OUT_ZIP" . -x ".*"
)
echo "BUILT=$OUT_ZIP"
sha256sum "$OUT_ZIP"
unzip -t "$OUT_ZIP"
