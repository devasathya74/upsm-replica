package com.upsm.replica;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.provider.Settings;
import android.widget.Button;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;

/**
 * Normal-mode control dashboard for UPSM Replica (Root check, Engine check, Enter/Exit, Edit slots, Notification Access).
 */
public class MainActivity extends Activity {
    private TextView tvStatus;
    private TextView tvRootInfo;
    private Button btnToggle;
    private Switch swNotifSuppress;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);

        tvStatus = findViewById(R.id.tv_main_status);
        tvRootInfo = findViewById(R.id.tv_root_info);
        btnToggle = findViewById(R.id.btn_toggle_upsm);
        btnToggle.setEnabled(false);
        Button btnEditApps = findViewById(R.id.btn_edit_apps);
        Button btnNotifAccess = findViewById(R.id.btn_notif_access);
        swNotifSuppress = findViewById(R.id.sw_notif_suppress);

        swNotifSuppress.setChecked(UpsmPrefs.isNotifSuppressionEnabled(this));
        swNotifSuppress.setOnCheckedChangeListener((buttonView, isChecked) ->
                UpsmPrefs.setNotifSuppressionEnabled(this, isChecked));

        btnToggle.setOnClickListener(v -> {
            boolean nextEnter = !UpsmPrefs.isActive(this);
            ProgressActivity.start(this, nextEnter);
        });

        btnEditApps.setOnClickListener(v ->
                startActivity(new Intent(this, AppSelectActivity.class)));

        btnNotifAccess.setOnClickListener(v -> {
            try {
                startActivity(new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS));
            } catch (Exception e) {
                Toast.makeText(this, "Open Notification Access in Settings", Toast.LENGTH_SHORT).show();
            }
        });
    }

    @Override
    protected void onResume() {
        super.onResume();
        refreshEnvironment();
    }

    private void refreshEnvironment() {
        tvStatus.setText(UpsmPrefs.isActive(this)
                ? getString(R.string.status_active)
                : getString(R.string.status_inactive));
        btnToggle.setText(UpsmPrefs.isActive(this)
                ? getString(R.string.btn_exit_upsm)
                : getString(R.string.btn_enter_upsm));

        new Thread(() -> {
            boolean root = RootShell.hasRoot();
            boolean engine = root && RootShell.hasEngine();
            boolean engineActive = engine && RootShell.isEngineActive();
            if (engine) {
                UpsmPrefs.setActive(MainActivity.this, engineActive);
            }
            runOnUiThread(() -> {
                String info = "Root: " + (root ? "OK (uid=0)" : "Missing")
                        + "\nEngine: " + (engine ? "Installed" : "Flash Magisk/KSU module")
                        + "\nSlots configured: " + UpsmPrefs.getAllowedApps(MainActivity.this).size() + "/" + UpsmPrefs.MAX_SLOTS;
                tvRootInfo.setText(info);
                tvStatus.setText(engineActive
                        ? getString(R.string.status_active)
                        : getString(R.string.status_inactive));
                btnToggle.setText(engineActive
                        ? getString(R.string.btn_exit_upsm)
                        : getString(R.string.btn_enter_upsm));
                btnToggle.setEnabled(root && engine);
            });
        }).start();
    }
}
