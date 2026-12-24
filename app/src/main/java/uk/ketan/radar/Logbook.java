package uk.ketan.radar;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Remembers every aircraft that came close. Stored only on the phone. */
final class Logbook extends SQLiteOpenHelper {
    /** How close counts as passing over. */
    static final double NEAR_NM = 5;
    /** The same aircraft within this time is one visit, not two. */
    private static final long VISIT_MS = 60 * 60 * 1000L;

    static final String CREATE = "CREATE TABLE seen (id INTEGER PRIMARY KEY, hex TEXT, day TEXT, first INTEGER, last INTEGER, name TEXT, airline TEXT,"
        + " code TEXT, type TEXT, route TEXT, nm REAL, alt INTEGER, new_type INTEGER, new_airline INTEGER)";
    static final String INDEX = "CREATE INDEX seen_hex ON seen (hex, last)";
    static final String VISIT = "SELECT id, nm FROM seen WHERE hex = ? AND last > ? ORDER BY last DESC LIMIT 1";
    static final String TOTALS = "SELECT COUNT(*), COUNT(DISTINCT NULLIF(code, '')), COUNT(DISTINCT NULLIF(airline, '')), COALESCE(SUM(day = ?), 0) FROM seen";
    static final String RAREST = "SELECT type, COUNT(*) n, MAX(last), name, airline FROM seen WHERE code <> '' GROUP BY code ORDER BY n, MAX(last) DESC LIMIT 1";
    static final String TOP = "SELECT type, COUNT(*) n FROM seen WHERE code <> '' GROUP BY code ORDER BY n DESC, type LIMIT 6";
    static final String RECENT = "SELECT last, name, airline, type, route, nm, alt, new_type, new_airline FROM seen ORDER BY last DESC LIMIT 60";

    Logbook(Context c) { super(c, "logbook.db", null, 1); }

    @Override public void onCreate(SQLiteDatabase d) {
        d.execSQL(CREATE);
        d.execSQL(INDEX);
    }

    @Override public void onUpgrade(SQLiteDatabase d, int from, int to) { }

    private static String day(long t) { return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date(t)); }

    void record(List<Core.Plane> planes, Map<String, JSONObject> routes, long now) throws JSONException {
        SQLiteDatabase d = getWritableDatabase();
        d.beginTransaction();
        try {
            for (Core.Plane p : planes) {
                if (p.nm > NEAR_NM) break; // Sorted nearest first.
                ContentValues v = new ContentValues();
                v.put("last", now);
                JSONObject leg = Core.leg(routes.get(p.call), p);
                if (leg != null) v.put("route", leg.optString("fromCity") + " to " + leg.optString("toCity"));
                Cursor c = d.rawQuery(VISIT, new String[] {p.hex, String.valueOf(now - VISIT_MS)});
                try {
                    if (c.moveToFirst()) {
                        if (p.nm < c.getDouble(1)) {
                            v.put("nm", p.nm);
                            v.put("alt", p.alt);
                        }
                        if (!p.call.isEmpty()) {
                            v.put("name", p.call);
                            v.put("airline", Names.airline(p.call));
                        }
                        d.update("seen", v, "id = " + c.getLong(0), null);
                        continue;
                    }
                } finally {
                    c.close();
                }
                String airline = Names.airline(p.call);
                v.put("hex", p.hex);
                v.put("day", day(now));
                v.put("first", now);
                v.put("name", p.name());
                v.put("airline", airline);
                v.put("code", p.code);
                v.put("type", p.type());
                v.put("nm", p.nm);
                v.put("alt", p.alt);
                v.put("new_type", !p.code.isEmpty() && none(d, "code", p.code) ? 1 : 0);
                v.put("new_airline", !airline.isEmpty() && none(d, "airline", airline) ? 1 : 0);
                d.insert("seen", null, v);
            }
            d.setTransactionSuccessful();
        } finally {
            d.endTransaction();
        }
    }

    private static boolean none(SQLiteDatabase d, String column, String value) {
        Cursor c = d.rawQuery("SELECT 1 FROM seen WHERE " + column + " = ? LIMIT 1", new String[] {value});
        try { return !c.moveToFirst(); } finally { c.close(); }
    }

    JSONObject summary(long now) throws JSONException {
        SQLiteDatabase d = getReadableDatabase();
        JSONObject o = new JSONObject();
        Cursor c = d.rawQuery(TOTALS, new String[] {day(now)});
        try {
            if (c.moveToFirst()) o.put("total", c.getInt(0)).put("types", c.getInt(1)).put("airlines", c.getInt(2)).put("today", c.getInt(3));
        } finally { c.close(); }

        JSONArray days = new JSONArray();
        java.util.Calendar cal = java.util.Calendar.getInstance();
        cal.setTimeInMillis(now);
        cal.add(java.util.Calendar.DAY_OF_MONTH, -6);
        for (int i = 0; i < 7; i++) {
            long t = cal.getTimeInMillis();
            c = d.rawQuery("SELECT COUNT(*) FROM seen WHERE day = ?", new String[] {day(t)});
            try {
                c.moveToFirst();
                days.put(new JSONObject().put("d", new SimpleDateFormat("EEE", Locale.UK).format(new Date(t))).put("n", c.getInt(0)));
            } finally { c.close(); }
            cal.add(java.util.Calendar.DAY_OF_MONTH, 1);
        }
        o.put("days", days);

        c = d.rawQuery(RAREST, null);
        try {
            if (c.moveToFirst()) o.put("rare", new JSONObject().put("type", c.getString(0)).put("n", c.getInt(1)).put("t", c.getLong(2)).put("name", c.getString(3)).put("airline", c.getString(4)));
        } finally { c.close(); }

        JSONArray top = new JSONArray();
        c = d.rawQuery(TOP, null);
        try {
            while (c.moveToNext()) top.put(new JSONObject().put("type", c.getString(0)).put("n", c.getInt(1)));
        } finally { c.close(); }
        o.put("top", top);

        JSONArray recent = new JSONArray();
        c = d.rawQuery(RECENT, null);
        try {
            while (c.moveToNext()) {
                JSONObject r = new JSONObject().put("t", c.getLong(0)).put("name", c.getString(1)).put("airline", c.getString(2)).put("type", c.getString(3))
                    .put("route", c.isNull(4) ? "" : c.getString(4)).put("nm", c.getDouble(5)).put("newType", c.getInt(7) == 1).put("newAirline", c.getInt(8) == 1);
                if (!c.isNull(6)) r.put("alt", c.getInt(6));
                recent.put(r);
            }
        } finally { c.close(); }
        return o.put("recent", recent);
    }

    void clear() { getWritableDatabase().delete("seen", null, null); }
}
