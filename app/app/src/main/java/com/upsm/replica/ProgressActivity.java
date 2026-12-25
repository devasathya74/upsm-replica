package com.upsm.replica;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;

/**
 * Fullscreen AMOLED transition splash mirroring HyperOS SuperPowerProgressActivity.
 * Streams STEP:<pct>:<label> lines from upsm_engine.sh in real time.
 */
public class ProgressActivity extends Activity {
    public static final String EXTRA_ENTER = "enter_upsm";

    private ProgressBar progressBar;
    private TextView tvTitle;
    private TextView tvStep;
    private boolean started = false;

    public static void start(Context ctx, boolean enter) {
        Intent i = new Intent(ctx, ProgressActivity.class);
        i.putExtra(EXTRA_ENTER, enter);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        ctx.startActivity(i);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_progress);

        progressBar = findViewById(R.id.progress_bar);
        tvTitle = findViewById(R.id.tv_progress_title);
        tvStep = findViewById(R.id.tv_progress_step);

        boolean enter = getIntent().getBooleanExtra(EXTRA_ENTER, true);
        tvTitle.setText(enter ? R.string.entering_title : R.string.exiting_title);
        tvStep.setText(enter ? R.string.progress_starting_enter : R.string.progress_starting_exit);

        if (!started) {
            started = true;
            runEngine(enter);
        }
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        // Ignore back presses while transitioning to prevent half-applied system states.
    }

    private void runEngine(boolean enter) {
        new Thread(() -> {
            if (!RootShell.hasRoot()) {
                runOnUiThread(() -> {
                    Toast.makeText(this, "Root access (su) required", Toast.LENGTH_LONG).show();
                    finish();
                });
                return;
            }
            if (!RootShell.hasEngine()) {
                runOnUiThread(() -> {
                    Toast.makeText(this, "Module engine missing at " + RootShell.ENGINE, Toast.LENGTH_LONG).show();
                    finish();
                });
                return;
            }

            // Always sync the user's current allowed app slots before entering
            if (enter) {
                RootShell.syncAllowlist(UpsmPrefs.getAllowedApps(this));
            }

            String op = enter ? "on" : "off";
            RootShell.Result res = RootShell.execStream("sh " + RootShell.ENGINE + " " + op, line -> {
                if (line.startsWith("STEP:")) {
                    String[] parts = line.split(":", 3);
                    if (parts.length == 3) {
                        int pct;
                        try {
                            pct = Integer.parseInt(parts[1].trim());
                        } catch (NumberFormatException ignored) {
                            pct = 0;
                        }
                        String label = parts[2].trim();
                        int finalPct = pct;
                        runOnUiThread(() -> {
                            progressBar.setProgress(finalPct);
                            tvStep.setText(label);
                        });
                    }
                }
            });

            if (res.ok()) {
                UpsmPrefs.setActive(this, enter);
            }

            runOnUiThread(() -> {
                if (!res.ok()) {
                    Toast.makeText(this, "Engine error (" + res.exitCode + "): " + res.output, Toast.LENGTH_LONG).show();
                } else if (enter) {
                    Intent home = new Intent(this, UltraLauncherActivity.class);
                    home.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
                    startActivity(home);
                }
                finish();
            });
        }).start();
    }
}
