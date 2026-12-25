package com.upsm.replica;

import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * Shared preferences for the 6-slot allowed apps grid, active flag, and notification suppression.
 */
public final class UpsmPrefs {
    public static final int MAX_SLOTS = 6;
    private static final String PREF_NAME = "upsm_replica_prefs";
    private static final String KEY_ALLOWED_APPS = "allowed_apps_csv";
    private static final String KEY_ACTIVE = "upsm_active";
    private static final String KEY_NOTIF_SUPPRESS = "suppress_non_allowed_notifs";

    private static final List<String> DEFAULT_CANDIDATES = Arrays.asList(
            "com.google.android.dialer",
            "com.android.dialer",
            "com.google.android.apps.messaging",
            "com.android.mms",
            "com.google.android.contacts",
            "com.android.contacts",
            "com.google.android.deskclock",
            "com.android.deskclock"
    );

    private UpsmPrefs() {}

    private static SharedPreferences sp(Context ctx) {
        return ctx.getApplicationContext().getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE);
    }

    public static boolean isActive(Context ctx) {
        return sp(ctx).getBoolean(KEY_ACTIVE, false);
    }

    public static void setActive(Context ctx, boolean active) {
        sp(ctx).edit().putBoolean(KEY_ACTIVE, active).apply();
    }

    public static boolean isNotifSuppressionEnabled(Context ctx) {
        return sp(ctx).getBoolean(KEY_NOTIF_SUPPRESS, true);
    }

    public static void setNotifSuppressionEnabled(Context ctx, boolean enabled) {
        sp(ctx).edit().putBoolean(KEY_NOTIF_SUPPRESS, enabled).apply();
    }

    public static List<String> getAllowedApps(Context ctx) {
        SharedPreferences prefs = sp(ctx);
        String csv = prefs.getString(KEY_ALLOWED_APPS, null);
        if (csv == null) {
            List<String> defaults = detectDefaultApps(ctx);
            setAllowedApps(ctx, defaults);
            return defaults;
        }
        if (csv.trim().isEmpty()) {
            return new ArrayList<>();
        }
        List<String> out = new ArrayList<>();
        PackageManager pm = ctx.getPackageManager();
        for (String item : csv.split(",")) {
            String pkg = item.trim();
            if (!pkg.isEmpty() && isLaunchable(pm, pkg) && !out.contains(pkg)) {
                out.add(pkg);
                if (out.size() >= MAX_SLOTS) break;
            }
        }
        return out;
    }

    public static void setAllowedApps(Context ctx, List<String> apps) {
        Set<String> unique = new LinkedHashSet<>();
        for (String pkg : apps) {
            if (pkg != null && !pkg.trim().isEmpty()) {
                unique.add(pkg.trim());
                if (unique.size() >= MAX_SLOTS) break;
            }
        }
        sp(ctx).edit().putString(KEY_ALLOWED_APPS, String.join(",", unique)).apply();
    }

    public static Set<String> getNotificationSafeSet(Context ctx) {
        Set<String> safe = new LinkedHashSet<>(getAllowedApps(ctx));
        Collections.addAll(safe,
                ctx.getPackageName(),
                "android",
                "com.android.systemui",
                "com.android.phone",
                "com.android.server.telecom",
                "com.android.dialer",
                "com.google.android.dialer",
                "com.android.mms",
                "com.google.android.apps.messaging",
                "com.android.deskclock",
                "com.google.android.deskclock"
        );
        return safe;
    }

    private static List<String> detectDefaultApps(Context ctx) {
        PackageManager pm = ctx.getPackageManager();
        List<String> chosen = new ArrayList<>();
        for (String pkg : DEFAULT_CANDIDATES) {
            if (isLaunchable(pm, pkg) && !chosen.contains(pkg)) {
                chosen.add(pkg);
                if (chosen.size() >= 3) break;
            }
        }
        return chosen;
    }

    private static boolean isLaunchable(PackageManager pm, String pkg) {
        Intent launch = pm.getLaunchIntentForPackage(pkg);
        return launch != null;
    }
}
