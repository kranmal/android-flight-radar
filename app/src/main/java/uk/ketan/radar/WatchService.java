package uk.ketan.radar;

import android.app.Notification;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.IBinder;
import android.os.PowerManager;
import android.util.Log;

import org.json.JSONException;
import org.json.JSONObject;

/** Keeps checking for alerts once a minute while the app is closed. Android shows its notification throughout. */
public class WatchService extends Service {
    private static final String STOP = "stop";
    private PowerManager.WakeLock lock;

    static void set(Context c, boolean on) {
        Intent i = new Intent(c, WatchService.class);
        if (on) Compat.startForegroundService(c, i); else c.stopService(i);
    }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        try {
            startForeground(1, note());
        } catch (RuntimeException e) {
            Log.w("Radar", "Android refused the background watcher", e);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (intent != null && STOP.equals(intent.getAction())) {
            try { Engine.get(this).update(new JSONObject().put("background", false)); } catch (JSONException ignored) { }
            stopSelf();
            return START_NOT_STICKY;
        }
        if (lock == null) {
            lock = ((PowerManager) getSystemService(POWER_SERVICE)).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "radar:watch");
            lock.acquire();
        }
        Engine.get(this).setBackground(true);
        return START_STICKY;
    }

    private Notification note() {
        PendingIntent open = PendingIntent.getActivity(this, 1, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this, 2, new Intent(this, WatchService.class).setAction(STOP), PendingIntent.FLAG_IMMUTABLE);
        return Compat.builder(this, Engine.WATCH)
            .setSmallIcon(R.drawable.ic_plane)
            .setContentTitle("Watching for aircraft")
            .setContentText("Checking your alerts every minute")
            .setContentIntent(open)
            .addAction(new Notification.Action.Builder(null, "Stop", stop).build())
            .setOngoing(true)
            .build();
    }

    @Override public void onDestroy() {
        Engine.get(this).setBackground(false);
        if (lock != null && lock.isHeld()) lock.release();
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent i) { return null; }
}
