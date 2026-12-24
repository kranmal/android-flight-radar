package uk.ketan.radar;

import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentSender;
import android.graphics.drawable.Icon;
import android.os.Bundle;
import android.util.Log;

import java.util.List;

/**
 * Calls added after Android 6, reached by name so the app also builds with the old
 * platform library that Linux distributions ship. All are public, supported methods.
 */
final class Compat {
    private Compat() {}

    static void channel(Context c, String id, String name, int importance) {
        try {
            Class<?> k = Class.forName("android.app.NotificationChannel");
            Object ch = k.getConstructor(String.class, CharSequence.class, int.class).newInstance(id, name, importance);
            if (importance >= 4) k.getMethod("enableVibration", boolean.class).invoke(ch, true);
            NotificationManager.class.getMethod("createNotificationChannel", k).invoke(manager(c), ch);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    static Notification.Builder builder(Context c, String channel) {
        Notification.Builder b = new Notification.Builder(c);
        try {
            Notification.Builder.class.getMethod("setChannelId", String.class).invoke(b, channel);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
        return b;
    }

    static void startForegroundService(Context c, Intent i) {
        try {
            Context.class.getMethod("startForegroundService", Intent.class).invoke(c, i);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    static boolean notificationsOn(Context c) {
        try {
            return (Boolean) NotificationManager.class.getMethod("areNotificationsEnabled").invoke(manager(c));
        } catch (Exception e) {
            return true;
        }
    }

    // ---- home screen icon ----

    private static Object shortcuts(Context c) {
        return c.getSystemService("shortcut");
    }

    static boolean canPin(Context c) {
        try {
            Object m = shortcuts(c);
            return m != null && (Boolean) m.getClass().getMethod("isRequestPinShortcutSupported").invoke(m);
        } catch (Exception e) {
            return false;
        }
    }

    static boolean pinned(Context c) {
        try {
            Object m = shortcuts(c);
            return m != null && !((List<?>) m.getClass().getMethod("getPinnedShortcuts").invoke(m)).isEmpty();
        } catch (Exception e) {
            return false;
        }
    }

    /** Android shows its own "Add to home screen" box. The app must be on screen at the time. */
    static boolean pin(Context c) {
        try {
            Intent open = new Intent(c, MainActivity.class).setAction(Intent.ACTION_MAIN);
            Class<?> k = Class.forName("android.content.pm.ShortcutInfo$Builder");
            Object b = k.getConstructor(Context.class, String.class).newInstance(c, "home");
            k.getMethod("setShortLabel", CharSequence.class).invoke(b, c.getString(R.string.app_name));
            k.getMethod("setIcon", Icon.class).invoke(b, Icon.createWithResource(c, R.mipmap.ic_launcher));
            k.getMethod("setIntent", Intent.class).invoke(b, open);
            Object info = k.getMethod("build").invoke(b);
            Object m = shortcuts(c);
            return (Boolean) m.getClass().getMethod("requestPinShortcut", info.getClass(), IntentSender.class).invoke(m, info, null);
        } catch (Exception e) {
            Log.w("Radar", "Could not ask for a home screen icon", e);
            return false;
        }
    }

    /** Offers the widget the same way. */
    static boolean pinWidget(Context c) {
        try {
            AppWidgetManager m = AppWidgetManager.getInstance(c);
            return (Boolean) AppWidgetManager.class.getMethod("requestPinAppWidget", ComponentName.class, Bundle.class, PendingIntent.class)
                .invoke(m, new ComponentName(c, Widget.class), null, null);
        } catch (Exception e) {
            Log.w("Radar", "Could not offer the widget", e);
            return false;
        }
    }

    static NotificationManager manager(Context c) {
        return (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
    }
}
