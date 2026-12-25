package com.upsm.replica;

import android.app.Notification;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import java.util.Set;

/**
 * Mirrors HyperOS `enter k` (SuperPowerNotificationReceiver):
 * Cancels dismissable notifications from non-allowed apps while UPSM is active,
 * leaving incoming calls, alarms, SMS, and user-selected slots untouched.
 */
public class UpsmNotificationListener extends NotificationListenerService {
    @Override
    public void onNotificationPosted(StatusBarNotification sbn) {
        if (sbn == null) return;
        if (!UpsmPrefs.isActive(this) || !UpsmPrefs.isNotifSuppressionEnabled(this)) return;

        String pkg = sbn.getPackageName();
        if (pkg == null) return;

        Notification n = sbn.getNotification();
        if (n != null && n.category != null) {
            if (Notification.CATEGORY_CALL.equals(n.category)
                    || Notification.CATEGORY_ALARM.equals(n.category)
                    || Notification.CATEGORY_MESSAGE.equals(n.category)
                    || Notification.CATEGORY_SYSTEM.equals(n.category)) {
                return;
            }
        }

        Set<String> safe = UpsmPrefs.getNotificationSafeSet(this);
        if (!safe.contains(pkg) && sbn.isClearable()) {
            cancelNotification(sbn.getKey());
        }
    }
}
