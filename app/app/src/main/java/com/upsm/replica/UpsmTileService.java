package com.upsm.replica;

import android.app.PendingIntent;
import android.content.Intent;
import android.os.Build;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/**
 * Quick Settings Tile mirroring HyperOS SuperPowerTileService.
 * Uses PendingIntent overload on Android 14+ (API 34) so QS shade collapses cleanly.
 */
public class UpsmTileService extends TileService {
    @Override
    public void onStartListening() {
        super.onStartListening();
        updateTile(UpsmPrefs.isActive(this));
    }

    @Override
    public void onClick() {
        super.onClick();
        boolean enter = !UpsmPrefs.isActive(this);
        Intent intent = new Intent(this, ProgressActivity.class);
        intent.putExtra(ProgressActivity.EXTRA_ENTER, enter);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);

        if (Build.VERSION.SDK_INT >= 34) {
            PendingIntent pi = PendingIntent.getActivity(
                    this, 1001, intent,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
            );
            startActivityAndCollapse(pi);
        } else {
            startLegacy(intent);
        }
    }

    @SuppressWarnings("deprecation")
    private void startLegacy(Intent intent) {
        startActivityAndCollapse(intent);
    }

    private void updateTile(boolean active) {
        Tile tile = getQsTile();
        if (tile == null) return;
        tile.setState(active ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        tile.setLabel(getString(R.string.tile_label));
        tile.updateTile();
    }
}
