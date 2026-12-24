package uk.ketan.radar;

import android.app.Notification;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.database.sqlite.SQLiteException;
import android.net.Uri;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Fetches aircraft, checks alerts and keeps settings. Shared by the screen and the background watcher. */
final class Engine {
    interface Listener { void onData(String json); }

    static final String ALERTS = "alerts", WATCH = "watch";
    private static final String TAG = "Radar";
    private static final double FETCH_NM = 50;
    private static final int MAX_BYTES = 8 * 1024 * 1024;
    /** adsb.lol allows 500 requests a day without a key, so as a backup it is asked sparingly. */
    private static final long BACKUP_GAP_MS = 3 * 60 * 1000L;

    private static Engine instance;

    static synchronized Engine get(Context c) {
        if (instance == null) instance = new Engine(c.getApplicationContext());
        return instance;
    }

    private final Context app;
    private final SharedPreferences prefs;
    private final Handler worker;
    private final Map<String, Long> fired = new HashMap<String, Long>();
    private final Map<String, JSONObject> routes = new HashMap<String, JSONObject>();
    private JSONObject settings;
    private volatile Listener listener;
    private boolean ui, background;
    private long mainPausedUntil, backupPausedUntil, bulkPausedUntil, singlePausedUntil;
    private final Logbook logbook;
    private final Voice voice;
    private String receiverUrl;
    private volatile String last;
    private int noteId = 100;

    private static final class HttpError extends IOException {
        final int code; final long retryMs;
        HttpError(int code, long retryMs) { super("HTTP " + code); this.code = code; this.retryMs = retryMs; }
    }

    private Engine(Context c) {
        app = c;
        prefs = c.getSharedPreferences("radar", Context.MODE_PRIVATE);
        HandlerThread t = new HandlerThread("radar");
        t.start();
        worker = new Handler(t.getLooper());
        settings = load();
        logbook = new Logbook(app);
        voice = new Voice(app);
        try {
            Names.load(c.getAssets().open("airlines.txt"));
        } catch (IOException e) {
            Log.w(TAG, "Airline list missing", e);
        }
        Compat.channel(app, ALERTS, "Aircraft alerts", 4);
        Compat.channel(app, WATCH, "Watching in the background", 2);
    }

    // ---- settings ----

    private JSONObject load() {
        try {
            JSONObject s = new JSONObject()
                .put("mode", "gps").put("lat", 51.5072).put("lon", -0.1276).put("place", "London")
                .put("units", 0).put("refresh", 10).put("source", "online").put("receiver", "")
                .put("range", 1).put("towns", true).put("pinAsked", false).put("rain", true).put("info", true)
                .put("quiet", false).put("quietFrom", "22:00").put("quietTo", "07:00").put("speak", false)
                .put("headUp", false).put("bands", "111").put("station", false).put("background", false)
                .put("rules", Core.defaultRules()).put("log", new JSONArray());
            String saved = prefs.getString("settings", null);
            if (saved != null) merge(s, new JSONObject(saved));
            return s;
        } catch (JSONException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void merge(JSONObject into, JSONObject from) throws JSONException {
        JSONArray k = from.names();
        for (int i = 0; k != null && i < k.length(); i++) into.put(k.getString(i), from.get(k.getString(i)));
    }

    synchronized String settings() { return settings.toString(); }
    synchronized String mode() { return settings.optString("mode"); }
    synchronized boolean pinAsked() { return settings.optBoolean("pinAsked"); }
    synchronized boolean backgroundWanted() { return settings.optBoolean("background"); }

    synchronized void update(JSONObject change) {
        try {
            merge(settings, change);
        } catch (JSONException e) {
            Log.w(TAG, "Bad setting", e);
        }
        prefs.edit().putString("settings", settings.toString()).apply();
    }

    void setCentre(final double lat, final double lon, final String place) {
        final double moved;
        synchronized (this) {
            moved = Core.distance(settings.optDouble("lat"), settings.optDouble("lon"), lat, lon);
        }
        try {
            JSONObject c = new JSONObject().put("lat", lat).put("lon", lon);
            if (place != null) c.put("place", place);
            update(c);
        } catch (JSONException ignored) { }
        if (moved > 0.3 || place != null) refreshNow();
    }

    // ---- running ----

    void setListener(Listener l) { listener = l; }
    String last() { return last; }

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            cycle();
            worker.removeCallbacks(tick);
            long wait;
            synchronized (Engine.this) {
                if (!ui && !background) return;
                wait = ui ? Math.max(5, settings.optInt("refresh", 10)) * 1000L : 60000L;
            }
            worker.postDelayed(tick, wait);
        }
    };

    void setUi(boolean on) {
        synchronized (this) { ui = on; }
        refreshNow();
    }

    void setBackground(boolean on) {
        synchronized (this) { background = on; }
        refreshNow();
    }

    /** A single check for the widget, whether or not anything else is running. */
    void once(final Runnable done) {
        worker.post(new Runnable() {
            @Override public void run() {
                try { cycle(); } finally { done.run(); }
            }
        });
    }

    /** Sends the logbook to the screen, emptying it first if asked. */
    void logbook(final boolean clear, final Listener to) {
        worker.post(new Runnable() {
            @Override public void run() {
                try {
                    if (clear) logbook.clear();
                    to.onData(logbook.summary(System.currentTimeMillis()).toString());
                } catch (JSONException e) {
                    Log.w(TAG, "Logbook unreadable", e);
                } catch (SQLiteException e) {
                    Log.w(TAG, "Logbook unreadable", e);
                }
            }
        });
    }

    /** The Space Station's orbit. CelesTrak asks for no more than one download per update, so it is kept for 12 hours. */
    void station(final Listener to) {
        worker.post(new Runnable() {
            @Override public void run() {
                String saved = prefs.getString("orbit", null);
                long now = System.currentTimeMillis();
                boolean old = saved == null || now - prefs.getLong("orbitAt", 0) > 12 * 3600000L;
                if (old && now - prefs.getLong("orbitTried", 0) > 10 * 60000) {
                    prefs.edit().putLong("orbitTried", now).apply();
                    for (String u : new String[] {"https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=TLE", "https://api.wheretheiss.at/v1/satellites/25544/tles"}) {
                        try {
                            String[] o = Core.orbit(text(u, null));
                            if (o == null) continue;
                            saved = new JSONObject().put("l1", o[0]).put("l2", o[1]).toString();
                            prefs.edit().putString("orbit", saved).putLong("orbitAt", now).apply();
                            break;
                        } catch (IOException e) {
                            Log.i(TAG, "Orbit unavailable: " + e.getMessage());
                        } catch (JSONException e) {
                            Log.i(TAG, "Orbit unreadable");
                        }
                    }
                }
                to.onData(saved == null ? "{\"error\":true}" : saved);
            }
        });
    }

    synchronized double[] centre() { return new double[] {settings.optDouble("lat"), settings.optDouble("lon")}; }

    void refreshNow() {
        worker.removeCallbacks(tick);
        synchronized (this) { if (!ui && !background) return; }
        worker.postDelayed(tick, 150);
    }

    private void cycle() {
        JSONObject s;
        synchronized (this) {
            try { s = new JSONObject(settings.toString()); } catch (JSONException e) { return; }
        }
        double lat = s.optDouble("lat"), lon = s.optDouble("lon");
        JSONObject out = new JSONObject();
        try {
            out.put("time", System.currentTimeMillis()).put("lat", lat).put("lon", lon);
            try {
                String[] src = new String[1];
                String body = "receiver".equals(s.optString("source")) ? receiver(s.optString("receiver"), src) : online(lat, lon, src);
                List<Core.Plane> planes = Core.parse(body, lat, lon, FETCH_NM);
                // Show positions straight away, then again once any new routes are known.
                if (listener != null) send(out, src[0], planes);
                boolean news = lookUpRoutes(planes);
                alert(s, planes);
                if (listener != null && news) send(out, src[0], planes);
                try {
                    logbook.record(planes, routes, System.currentTimeMillis());
                } catch (SQLiteException e) {
                    Log.w(TAG, "Logbook not saved", e);
                }
                Widget.show(app, planes, routes, s.optInt("units"), System.currentTimeMillis());
                return;
            } catch (HttpError e) {
                out.put("error", e.code == 429 ? "limit" : "feed");
            } catch (IOException e) {
                out.put("error", "receiver".equals(s.optString("source")) ? "receiver" : "offline");
            } catch (JSONException e) {
                out.put("error", "receiver".equals(s.optString("source")) ? "receiver" : "feed");
            }
            deliver(out.toString());
            Widget.failed(app);
        } catch (JSONException e) {
            Log.w(TAG, "Update failed", e);
        }
    }

    private void send(JSONObject out, String source, List<Core.Plane> planes) throws JSONException {
        JSONArray a = new JSONArray();
        for (Core.Plane p : planes) a.put(Core.json(p, routes.get(p.call)));
        synchronized (this) { out.put("log", new JSONArray(settings.optString("log", "[]"))); }
        out.put("source", source).put("planes", a);
        last = out.toString();
        deliver(last);
    }

    private void deliver(String json) {
        Listener l = listener;
        if (l != null) l.onData(json);
    }

    // ---- network ----

    private String online(double lat, double lon, String[] src) throws IOException {
        // Two decimals is about 1 km: enough for a 50 nm circle without sending an exact address.
        String la = String.format(Locale.US, "%.2f", lat), lo = String.format(Locale.US, "%.2f", lon);
        long now = System.currentTimeMillis();
        IOException problem = null;
        if (now >= mainPausedUntil) {
            try {
                String b = text("https://opendata.adsb.fi/api/v3/lat/" + la + "/lon/" + lo + "/dist/50", null);
                src[0] = "adsb.fi";
                return b;
            } catch (HttpError e) {
                mainPausedUntil = now + Math.max(e.retryMs, 60000);
                problem = e;
            } catch (IOException e) {
                problem = e;
            }
        }
        if (now >= backupPausedUntil) {
            backupPausedUntil = now + BACKUP_GAP_MS;
            try {
                String b = text("https://api.adsb.lol/v2/point/" + la + "/" + lo + "/50", null);
                src[0] = "adsb.lol";
                return b;
            } catch (HttpError e) {
                backupPausedUntil = now + Math.max(e.retryMs, BACKUP_GAP_MS);
                if (problem == null) problem = e;
            } catch (IOException e) {
                if (problem == null) problem = e;
            }
        }
        throw problem != null ? problem : new HttpError(429, 0);
    }

    private String receiver(String typed, String[] src) throws IOException {
        List<String> urls = Core.receiverUrls(typed);
        if (urls.isEmpty()) throw new IOException("No receiver address");
        src[0] = "your receiver";
        if (receiverUrl != null && urls.contains(receiverUrl)) return text(receiverUrl, null);
        IOException problem = null;
        for (String u : urls) {
            try {
                String b = text(u, null);
                if (!b.contains("\"aircraft\"")) continue;
                receiverUrl = u;
                return b;
            } catch (IOException e) {
                problem = e;
            }
        }
        throw problem != null && !(problem instanceof HttpError) ? problem : new IOException("No aircraft data at that address");
    }

    /** Asks for routes of flights not seen before. Returns true if anything new came back. */
    private boolean lookUpRoutes(List<Core.Plane> planes) throws JSONException {
        JSONArray ask = new JSONArray();
        List<String> names = new ArrayList<String>();
        for (Core.Plane p : planes) {
            if (Names.airline(p.call).isEmpty() && !p.call.matches("[A-Z]{3}\\d.*")) continue;
            if (routes.containsKey(p.call) || names.contains(p.call) || ask.length() >= 100) continue;
            names.add(p.call);
            ask.put(new JSONObject().put("callsign", p.call).put("lat", p.lat).put("lng", p.lon));
        }
        if (names.isEmpty()) return false;
        if (routes.size() > 2000) routes.clear();
        long now = System.currentTimeMillis();
        if (now >= bulkPausedUntil) try {
            JSONArray got = new JSONArray(text("https://api.adsb.lol/api/0/routeset", new JSONObject().put("planes", ask).toString()));
            // Remember the question even if there is no answer, so it is asked once and not every few seconds.
            for (String c : names) routes.put(c, new JSONObject());
            for (int i = 0; i < got.length(); i++) {
                JSONObject r = got.optJSONObject(i);
                if (r != null) routes.put(r.optString("callsign"), r);
            }
            return true;
        } catch (IOException e) {
            Log.i(TAG, "Routes unavailable: " + e.getMessage());
        } catch (JSONException e) {
            Log.i(TAG, "Routes unreadable");
        }
        if (now >= bulkPausedUntil) bulkPausedUntil = now + 10 * 60000;
        return singleRoutes(names, now);
    }

    /** Backup: the same routes one file at a time, nearest aircraft first. */
    private boolean singleRoutes(List<String> names, long now) {
        if (now < singlePausedUntil) return false;
        boolean any = false;
        for (String c : names.subList(0, Math.min(8, names.size()))) {
            try {
                routes.put(c, new JSONObject(text("https://vrs-standing-data.adsb.lol/routes/" + c.substring(0, 2) + "/" + Uri.encode(c) + ".json", null)));
                any = true;
            } catch (HttpError e) {
                if (e.code == 404) { routes.put(c, new JSONObject()); continue; }
                singlePausedUntil = now + 5 * 60000;
                break;
            } catch (IOException e) {
                singlePausedUntil = now + 60000;
                break;
            } catch (JSONException e) {
                routes.put(c, new JSONObject());
            }
        }
        return any;
    }

    private static String text(String url, String post) throws IOException {
        return new String(http(url, post), "UTF-8");
    }

    static byte[] http(String url, String post) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        try {
            c.setConnectTimeout(8000);
            c.setReadTimeout(10000);
            c.setRequestProperty("User-Agent", "FlightRadarHobbyApp/1.0 (Android; personal use)");
            c.setRequestProperty("Accept", "application/json, image/png");
            if (post != null) {
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type", "application/json");
                OutputStream o = c.getOutputStream();
                o.write(post.getBytes("UTF-8"));
                o.close();
            }
            int code = c.getResponseCode();
            if (code != 200) {
                long retry = 0;
                try { retry = Long.parseLong(c.getHeaderField("Retry-After")) * 1000; } catch (NumberFormatException ignored) { }
                throw new HttpError(code, Math.min(retry, 24 * 3600 * 1000L));
            }
            InputStream in = c.getInputStream();
            ByteArrayOutputStream b = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            for (int n; (n = in.read(buf)) > 0; ) {
                b.write(buf, 0, n);
                if (b.size() > MAX_BYTES) throw new IOException("Response too large");
            }
            return b.toByteArray();
        } finally {
            c.disconnect();
        }
    }

    // ---- alerts ----

    private void alert(JSONObject s, List<Core.Plane> planes) throws JSONException {
        JSONArray rules = s.optJSONArray("rules");
        if (rules == null) return;
        long now = System.currentTimeMillis();
        List<Core.Hit> hits = Core.check(rules, planes, fired, now);
        if (hits.isEmpty()) return;
        String clock = new SimpleDateFormat("HH:mm", Locale.UK).format(new Date(now));
        Calendar at = Calendar.getInstance();
        // In quiet hours alerts are still listed in the app, but nothing buzzes or speaks.
        boolean hush = s.optBoolean("quiet") && Core.quiet(at.get(Calendar.HOUR_OF_DAY) * 60 + at.get(Calendar.MINUTE),
            Core.minutes(s.optString("quietFrom"), 22 * 60), Core.minutes(s.optString("quietTo"), 7 * 60));
        int spoken = 0;
        JSONArray log = new JSONArray();
        for (Core.Hit h : hits) {
            log.put(new JSONObject().put("t", now).put("time", clock).put("name", h.plane.name()).put("what", h.rule.optString("name")).put("type", h.plane.type()));
            if (hush) continue;
            notifyHit(h, s.optInt("units"));
            if (s.optBoolean("speak") && spoken++ < 2) voice.say(Core.speech(h.rule, h.plane, Core.leg(routes.get(h.plane.call), h.plane), s.optInt("units")));
        }
        synchronized (this) {
            JSONArray old = settings.optJSONArray("log");
            for (int i = 0; old != null && i < old.length() && log.length() < 30; i++) log.put(old.get(i));
        }
        update(new JSONObject().put("log", log));
    }

    private void notifyHit(Core.Hit h, int units) {
        Core.Plane p = h.plane;
        String airline = Names.airline(p.call);
        noteId = noteId >= 119 ? 100 : noteId + 1;
        Intent i = new Intent(app, MainActivity.class).putExtra("hex", p.hex)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        Notification n = Compat.builder(app, ALERTS)
            .setSmallIcon(R.drawable.ic_plane)
            .setColor(0xFFFF9A3D)
            .setContentTitle(h.rule.optString("name") + ": " + p.name())
            .setContentText((airline.isEmpty() ? "" : airline + ", ") + p.type() + ", " + Core.where(p, units))
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(app, noteId, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE))
            .build();
        Compat.manager(app).notify(noteId, n);
    }
}
