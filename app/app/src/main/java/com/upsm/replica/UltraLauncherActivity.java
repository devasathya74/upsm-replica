package com.upsm.replica;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.graphics.drawable.Drawable;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Bundle;
import android.view.LayoutInflater;
import android.view.View;
import android.widget.GridLayout;
import android.widget.ImageView;
import android.widget.TextView;
import android.widget.Toast;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/**
 * Minimal pure-AMOLED HOME launcher mirroring HyperOS SuperPowerLauncherActivity:
 * - Pure #000000 black background (zero OLED power on empty pixels)
 * - Giant clock, date, battery % + standby estimate
 * - 3x2 (6 slot) editable app grid + "+ Add" button
 * - Top-right Exit button + bottom Clean Memory pill
 * - Hardware Back blocked (just like HyperOS HOME activity)
 */
public class UltraLauncherActivity extends Activity {
    private TextView tvClock;
    private TextView tvDate;
    private TextView tvBattery;
    private TextView tvEstimate;
    private GridLayout gridApps;

    private final BroadcastReceiver stateReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            String action = intent.getAction();
            if (Intent.ACTION_TIME_TICK.equals(action) || Intent.ACTION_TIME_CHANGED.equals(action)) {
                updateClock();
            } else if (Intent.ACTION_BATTERY_CHANGED.equals(action)) {
                updateBattery(intent);
            }
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_ultra_launcher);

        tvClock = findViewById(R.id.tv_clock);
        tvDate = findViewById(R.id.tv_date);
        tvBattery = findViewById(R.id.tv_battery);
        tvEstimate = findViewById(R.id.tv_estimate);
        gridApps = findViewById(R.id.grid_apps);

        View btnExit = findViewById(R.id.btn_exit_upsm);
        btnExit.setOnClickListener(v -> ProgressActivity.start(this, false));

        View btnClean = findViewById(R.id.btn_clean_memory);
        btnClean.setOnClickListener(v -> cleanMemory());
    }

    @Override
    protected void onResume() {
        super.onResume();
        updateClock();
        Intent sticky;
        if (Build.VERSION.SDK_INT >= 33) {
            sticky = registerReceiver(stateReceiver, buildFilter(), Context.RECEIVER_NOT_EXPORTED);
        } else {
            sticky = registerReceiver(stateReceiver, buildFilter());
        }
        if (sticky != null) {
            updateBattery(sticky);
        }
        renderSlots();
    }

    @Override
    protected void onPause() {
        try {
            unregisterReceiver(stateReceiver);
        } catch (IllegalArgumentException ignored) {}
        super.onPause();
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        // HOME launcher stays pinned until user taps Exit.
    }

    private IntentFilter buildFilter() {
        IntentFilter filter = new IntentFilter();
        filter.addAction(Intent.ACTION_TIME_TICK);
        filter.addAction(Intent.ACTION_TIME_CHANGED);
        filter.addAction(Intent.ACTION_BATTERY_CHANGED);
        return filter;
    }

    private void updateClock() {
        Date now = new Date();
        tvClock.setText(new SimpleDateFormat("HH:mm", Locale.getDefault()).format(now));
        tvDate.setText(new SimpleDateFormat("EEE, d MMM", Locale.getDefault()).format(now));
    }

    private void updateBattery(Intent intent) {
        int level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
        int scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
        if (level < 0 || scale <= 0) return;
        int pct = (int) ((level * 100f) / scale);
        tvBattery.setText(pct + "%");

        // Conservative ultra-standby estimate (approx 0.65h per 1% at ~1.5%/hr ultra idle)
        int totalMinutes = (int) Math.round(pct * 39.0);
        int hours = totalMinutes / 60;
        int mins = totalMinutes % 60;
        tvEstimate.setText(String.format(Locale.getDefault(), "~%dh %dm left", hours, mins));
    }

    private void renderSlots() {
        gridApps.removeAllViews();
        LayoutInflater inflater = LayoutInflater.from(this);
        PackageManager pm = getPackageManager();
        List<String> apps = UpsmPrefs.getAllowedApps(this);

        for (String pkg : apps) {
            View slot = inflater.inflate(R.layout.item_app_slot, gridApps, false);
            ImageView icon = slot.findViewById(R.id.iv_slot_icon);
            TextView label = slot.findViewById(R.id.tv_slot_label);

            try {
                ApplicationInfo info = pm.getApplicationInfo(pkg, 0);
                Drawable d = pm.getApplicationIcon(info);
                icon.setImageDrawable(d);
                label.setText(pm.getApplicationLabel(info));
            } catch (PackageManager.NameNotFoundException e) {
                continue;
            }

            slot.setOnClickListener(v -> launchApp(pkg));
            slot.setOnLongClickListener(v -> {
                startActivity(new Intent(this, AppSelectActivity.class));
                return true;
            });
            gridApps.addView(slot);
        }

        // Fill remaining capacity with "+ Add" tile (up to MAX_SLOTS = 6)
        if (apps.size() < UpsmPrefs.MAX_SLOTS) {
            View addSlot = inflater.inflate(R.layout.item_app_slot, gridApps, false);
            ImageView icon = addSlot.findViewById(R.id.iv_slot_icon);
            TextView label = addSlot.findViewById(R.id.tv_slot_label);
            icon.setImageResource(R.drawable.ic_add_slot);
            label.setText(R.string.slot_add);
            addSlot.setOnClickListener(v -> startActivity(new Intent(this, AppSelectActivity.class)));
            gridApps.addView(addSlot);
        }
    }

    private void launchApp(String pkg) {
        Intent launch = getPackageManager().getLaunchIntentForPackage(pkg);
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(launch);
        } else {
            Toast.makeText(this, "Cannot launch " + pkg, Toast.LENGTH_SHORT).show();
        }
    }

    private void cleanMemory() {
        new Thread(() -> {
            RootShell.syncAllowlist(UpsmPrefs.getAllowedApps(this));
            RootShell.Result r = RootShell.exec("sh " + RootShell.ENGINE + " cleanmem");
            runOnUiThread(() -> Toast.makeText(
                    this,
                    r.ok() ? "Background apps cleared" : "Clean failed: " + r.output,
                    Toast.LENGTH_SHORT
            ).show());
        }).start();
    }
}
