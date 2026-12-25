package com.upsm.replica;

import android.os.IBinder;
import java.lang.reflect.Method;

/**
 * Invoked via `CLASSPATH=<apk> app_process /system/bin com.upsm.replica.RootSyncHelper [true|false|get]`
 * as root by upsm_engine.sh. Avoids fragile binder transaction codes across Android 10-16.
 */
public final class RootSyncHelper {
    private RootSyncHelper() {}

    public static void main(String[] args) {
        try {
            String op = (args != null && args.length > 0) ? args[0].trim().toLowerCase() : "get";
            Class<?> smClass = Class.forName("android.os.ServiceManager");
            Method getService = smClass.getMethod("getService", String.class);
            IBinder binder = (IBinder) getService.invoke(null, "content");
            if (binder == null) {
                System.err.println("content service binder is null");
                System.exit(2);
            }

            Class<?> stubClass = Class.forName("android.content.IContentService$Stub");
            Method asInterface = stubClass.getMethod("asInterface", IBinder.class);
            Object service = asInterface.invoke(null, binder);
            Class<?> iface = service.getClass();

            if ("get".equals(op)) {
                Method getter = findMethod(iface, "getMasterSyncAutomaticallyAsUser", int.class);
                Object val;
                if (getter != null) {
                    val = getter.invoke(service, 0);
                } else {
                    getter = iface.getMethod("getMasterSyncAutomatically");
                    val = getter.invoke(service);
                }
                System.out.println(Boolean.TRUE.equals(val) ? "true" : "false");
            } else {
                boolean enable = "true".equals(op) || "1".equals(op);
                Method setter = findMethod(iface, "setMasterSyncAutomaticallyAsUser", boolean.class, int.class);
                if (setter != null) {
                    setter.invoke(service, enable, 0);
                } else {
                    setter = iface.getMethod("setMasterSyncAutomatically", boolean.class);
                    setter.invoke(service, enable);
                }
                System.out.println("ok:" + enable);
            }
        } catch (Throwable t) {
            System.err.println("RootSyncHelper error: " + t.getMessage());
            System.exit(1);
        }
    }

    private static Method findMethod(Class<?> cls, String name, Class<?>... types) {
        try {
            return cls.getMethod(name, types);
        } catch (NoSuchMethodException e) {
            return null;
        }
    }
}
