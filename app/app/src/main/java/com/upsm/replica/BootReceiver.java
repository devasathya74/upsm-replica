package com.upsm.replica;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Re-syncs the APK's local active flag with the Magisk/KSU engine journal after reboot.
 */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
        final PendingResult pr = goAsync();
        new Thread(() -> {
            try {
                boolean active = RootShell.hasRoot() && RootShell.hasEngine() && RootShell.isEngineActive();
                UpsmPrefs.setActive(context, active);
            } finally {
                pr.finish();
            }
        }).start();
    }
}
