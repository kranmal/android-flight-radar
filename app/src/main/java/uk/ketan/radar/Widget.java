package uk.ketan.radar;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Home screen widget: the nearest aircraft and the next one due overhead. */
public class Widget extends AppWidgetProvider {
    private static final String REFRESH = "uk.ketan.radar.REFRESH";

    @Override public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
        fetch(c);
    }

    @Override public void onReceive(Context c, Intent i) {
        super.onReceive(c, i);
        if (REFRESH.equals(i.getAction())) {
            RemoteViews v = base(c);
            v.setTextViewText(R.id.w_time, "Updating");
            manager(c).partiallyUpdateAppWidget(ids(c), v);
            fetch(c);
        }
    }

    private void fetch(Context c) {
        final PendingResult hold = goAsync();
        Engine.get(c).once(new Runnable() { @Override public void run() { hold.finish(); } });
    }

    private static AppWidgetManager manager(Context c) { return AppWidgetManager.getInstance(c); }
    private static int[] ids(Context c) { return manager(c).getAppWidgetIds(new ComponentName(c, Widget.class)); }
    static boolean inUse(Context c) { return ids(c).length > 0; }

    private static RemoteViews base(Context c) {
        RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget);
        v.setOnClickPendingIntent(R.id.w_refresh, PendingIntent.getBroadcast(c, 3,
            new Intent(c, Widget.class).setAction(REFRESH), PendingIntent.FLAG_IMMUTABLE));
        return v;
    }

    private static String clock(long t) { return new SimpleDateFormat("HH:mm", Locale.UK).format(new Date(t)); }

    static void show(Context c, List<Core.Plane> planes, Map<String, JSONObject> routes, int units, long now) {
        int[] ids = ids(c);
        if (ids.length == 0) return;
        RemoteViews v = base(c);
        Intent open = new Intent(c, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if (planes.isEmpty()) {
            v.setTextViewText(R.id.w_name, "Clear skies");
            v.setTextViewText(R.id.w_what, "Nothing within 50 nm");
            v.setTextViewText(R.id.w_where, "");
            v.setViewVisibility(R.id.w_next, View.GONE);
        } else {
            Core.Plane p = planes.get(0);
            String airline = Names.airline(p.call);
            open.putExtra("hex", p.hex);
            v.setTextViewText(R.id.w_name, p.name());
            v.setTextViewText(R.id.w_what, airline.isEmpty() ? p.type() : airline + ", " + p.type());
            v.setTextViewText(R.id.w_where, Core.where(p, units));
            Core.Plane n = Core.nextOver(planes);
            v.setViewVisibility(R.id.w_next, View.VISIBLE);
            // A clock time stays right even when the widget has not been refreshed for a while.
            v.setTextViewText(R.id.w_next, n == null ? "Nothing due overhead"
                : "Overhead about " + clock(now + Math.round(n.cpaMin * 60000)) + ": " + (Names.airline(n.call).isEmpty() ? n.name() : Names.airline(n.call) + " " + n.name()));
        }
        v.setTextViewText(R.id.w_time, clock(now));
        v.setOnClickPendingIntent(R.id.w_body, PendingIntent.getActivity(c, 4, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        manager(c).updateAppWidget(ids, v);
    }

    static void failed(Context c) {
        if (!inUse(c)) return;
        RemoteViews v = base(c);
        v.setTextViewText(R.id.w_time, "No update");
        manager(c).partiallyUpdateAppWidget(ids(c), v);
    }
}
