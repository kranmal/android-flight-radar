package uk.ketan.radar;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.Calendar;

/** Space Station reminders. The screens work out the passes; this wakes the phone for the next one. */
public class Reminder extends BroadcastReceiver {
    private static final String FIRE = "uk.ketan.radar.STATION";

    /** Replaces the whole list: [{"t": when to remind, "text": what to say}], soonest first. */
    static void set(Context c, String list) {
        prefs(c).edit().putString("reminders", list).apply();
        next(c);
    }

    private static SharedPreferences prefs(Context c) { return c.getSharedPreferences("station", Context.MODE_PRIVATE); }

    private static JSONArray list(Context c) {
        try { return new JSONArray(prefs(c).getString("reminders", "[]")); } catch (JSONException e) { return new JSONArray(); }
    }

    private static void next(Context c) {
        AlarmManager m = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        PendingIntent p = PendingIntent.getBroadcast(c, 5, new Intent(c, Reminder.class).setAction(FIRE), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        m.cancel(p);
        JSONArray a = list(c);
        for (int i = 0; i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i);
            if (o == null || o.optLong("t") <= System.currentTimeMillis()) continue;
            try {
                m.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, o.optLong("t"), p);
            } catch (SecurityException e) {
                // Exact alarms are switched off for this app: a few minutes' slack is still useful.
                m.setWindow(AlarmManager.RTC_WAKEUP, o.optLong("t") - 5 * 60000, 5 * 60000, p);
            }
            return;
        }
    }

    @Override public void onReceive(Context c, Intent i) {
        // Also runs after a restart or an update, which clear alarms.
        if (FIRE.equals(i.getAction())) {
            long now = System.currentTimeMillis();
            JSONArray a = list(c), left = new JSONArray();
            JSONObject due = null;
            for (int k = 0; k < a.length(); k++) {
                JSONObject o = a.optJSONObject(k);
                if (o == null) continue;
                long t = o.optLong("t");
                if (t > now + 5 * 60000) left.put(o);
                else if (t > now - 9 * 60000) due = o;
            }
            prefs(c).edit().putString("reminders", left.toString()).apply();
            if (due != null && !hushed(c)) show(c, due.optString("text"));
        }
        next(c);
    }

    private static boolean hushed(Context c) {
        try {
            JSONObject s = new JSONObject(Engine.get(c).settings());
            Calendar at = Calendar.getInstance();
            return s.optBoolean("quiet") && Core.quiet(at.get(Calendar.HOUR_OF_DAY) * 60 + at.get(Calendar.MINUTE),
                Core.minutes(s.optString("quietFrom"), 22 * 60), Core.minutes(s.optString("quietTo"), 7 * 60));
        } catch (JSONException e) {
            return false;
        }
    }

    private static void show(Context c, String text) {
        Engine.get(c); // Makes sure the notification channel exists.
        Intent open = new Intent(c, MainActivity.class).putExtra("hex", "ISS")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        Notification n = Compat.builder(c, Engine.ALERTS)
            .setSmallIcon(R.drawable.ic_plane)
            .setContentTitle("Space Station passing soon")
            .setContentText(text)
            .setStyle(new Notification.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(c, 6, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE))
            .build();
        Compat.manager(c).notify(90, n);
    }
}
