package uk.ketan.radar;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Everything that is plain maths and parsing. No Android classes, so it runs in ordinary unit tests. */
final class Core {
    private Core() {}

    static final double EARTH_NM = 3440.065;
    static final double FT_PER_NM = 6076.12;
    static final long COOLDOWN_MS = 30 * 60 * 1000L;

    static final class Plane {
        String hex = "", call = "", reg = "", code = "", desc = "", squawk = "";
        double lat, lon, nm, brg;
        double hdg = Double.NaN, kt = Double.NaN;
        Integer alt, rate;
        boolean special;
        /** Closest approach: distance in nm and minutes from now. Minutes is NaN when it is moving away. */
        double cpaNm = Double.NaN, cpaMin = Double.NaN;

        String name() {
            return !call.isEmpty() ? call : !reg.isEmpty() ? reg : hex.toUpperCase(Locale.UK);
        }
        String type() { return Names.type(code, desc); }
    }

    // ---- geometry ----

    static double distance(double lat1, double lon1, double lat2, double lon2) {
        double a = Math.toRadians(lat1), b = Math.toRadians(lat2);
        double dl = Math.toRadians(lon2 - lon1);
        double s = Math.pow(Math.sin((b - a) / 2), 2) + Math.cos(a) * Math.cos(b) * Math.pow(Math.sin(dl / 2), 2);
        return 2 * EARTH_NM * Math.asin(Math.min(1, Math.sqrt(s)));
    }

    static double bearing(double lat1, double lon1, double lat2, double lon2) {
        double a = Math.toRadians(lat1), b = Math.toRadians(lat2);
        double dl = Math.toRadians(lon2 - lon1);
        double y = Math.sin(dl) * Math.cos(b);
        double x = Math.cos(a) * Math.sin(b) - Math.sin(a) * Math.cos(b) * Math.cos(dl);
        return (Math.toDegrees(Math.atan2(y, x)) + 360) % 360;
    }

    /** Degrees above the horizon, allowing for the curve of the earth. */
    static double elevation(double altFt, double nm) {
        double up = altFt / FT_PER_NM - nm * nm / (2 * EARTH_NM);
        return Math.toDegrees(Math.atan2(up, Math.max(nm, 0.01)));
    }

    static void closest(Plane p) {
        if (Double.isNaN(p.hdg) || Double.isNaN(p.kt) || p.kt < 30) return;
        double b = Math.toRadians(p.brg), h = Math.toRadians(p.hdg), v = p.kt / 60;
        double x = p.nm * Math.sin(b), y = p.nm * Math.cos(b);
        double vx = v * Math.sin(h), vy = v * Math.cos(h);
        double t = -(x * vx + y * vy) / (v * v);
        if (t <= 0) return;
        p.cpaMin = t;
        p.cpaNm = Math.hypot(x + vx * t, y + vy * t);
    }

    static String compass(double brg) {
        String[] n = {"north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"};
        return n[(int) Math.round(brg / 45) % 8];
    }

    // ---- feed ----

    /** Reads both shapes in use: {"ac":[..]} from the online feeds, {"aircraft":[..]} from home receivers. */
    static List<Plane> parse(String body, double lat, double lon, double maxNm) throws JSONException {
        JSONObject o = new JSONObject(body);
        JSONArray a = o.optJSONArray("ac");
        if (a == null) a = o.optJSONArray("aircraft");
        if (a == null) throw new JSONException("No aircraft list in the response");
        List<Plane> out = new ArrayList<Plane>();
        for (int i = 0; i < a.length(); i++) {
            JSONObject j = a.optJSONObject(i);
            if (j == null) continue;
            double la = num(j, "lat"), lo = num(j, "lon");
            if (Double.isNaN(la) || Double.isNaN(lo)) continue;
            if ("ground".equals(j.opt("alt_baro"))) continue;
            double age = num(j, "seen_pos");
            if (age > 60) continue;
            Plane p = new Plane();
            p.hex = str(j, "hex");
            if (p.hex.isEmpty()) continue;
            p.call = str(j, "flight");
            if (p.call.length() > 10) p.call = p.call.substring(0, 10);
            p.reg = str(j, "r");
            p.code = str(j, "t").toUpperCase(Locale.UK);
            p.desc = str(j, "desc");
            p.squawk = str(j, "squawk");
            p.lat = la;
            p.lon = lo;
            p.nm = distance(lat, lon, la, lo);
            if (p.nm > maxNm) continue;
            p.brg = bearing(lat, lon, la, lo);
            double alt = num(j, "alt_baro");
            if (Double.isNaN(alt)) alt = num(j, "alt_geom");
            if (!Double.isNaN(alt)) p.alt = (int) Math.round(alt);
            p.hdg = num(j, "track");
            if (Double.isNaN(p.hdg)) p.hdg = num(j, "true_heading");
            p.kt = num(j, "gs");
            double r = num(j, "baro_rate");
            if (Double.isNaN(r)) r = num(j, "geom_rate");
            if (!Double.isNaN(r)) p.rate = (int) Math.round(r);
            p.special = (j.optInt("dbFlags", 0) & 3) != 0;
            closest(p);
            out.add(p);
        }
        Collections.sort(out, new Comparator<Plane>() {
            @Override public int compare(Plane x, Plane y) { return Double.compare(x.nm, y.nm); }
        });
        return out;
    }

    private static double num(JSONObject j, String k) {
        Object v = j.opt(k);
        return v instanceof Number ? ((Number) v).doubleValue() : Double.NaN;
    }

    private static String str(JSONObject j, String k) {
        Object v = j.opt(k);
        if (!(v instanceof String)) return "";
        String s = ((String) v).trim();
        return s.length() > 60 ? s.substring(0, 60) : s;
    }

    static JSONObject json(Plane p, JSONObject route) throws JSONException {
        JSONObject o = new JSONObject();
        o.put("hex", p.hex).put("name", p.name()).put("call", p.call).put("reg", p.reg).put("code", p.code);
        o.put("type", p.type()).put("airline", Names.airline(p.call)).put("squawk", p.squawk).put("special", p.special);
        o.put("lat", p.lat).put("lon", p.lon).put("nm", p.nm).put("brg", p.brg).put("look", compass(p.brg));
        if (p.alt != null) o.put("alt", p.alt.intValue()).put("elev", elevation(p.alt, p.nm));
        if (p.rate != null) o.put("rate", p.rate.intValue());
        if (!Double.isNaN(p.hdg)) o.put("hdg", p.hdg);
        if (!Double.isNaN(p.kt)) o.put("kt", p.kt);
        if (!Double.isNaN(p.cpaMin)) o.put("cpaMin", p.cpaMin).put("cpaNm", p.cpaNm);
        JSONObject leg = leg(route, p);
        if (leg != null) o.put("route", leg);
        return o;
    }

    /** Picks the leg of a route the aircraft is actually flying, or null if none is believable. */
    static JSONObject leg(JSONObject route, Plane p) throws JSONException {
        if (route == null || !route.optBoolean("plausible", true)) return null;
        JSONArray a = route.optJSONArray("_airports");
        if (a == null) return null;
        JSONObject best = null;
        double bestScore = Double.MAX_VALUE;
        for (int i = 0; i + 1 < a.length(); i++) {
            JSONObject f = a.optJSONObject(i), t = a.optJSONObject(i + 1);
            if (f == null || t == null) continue;
            double fa = num(f, "lat"), fo = num(f, "lon"), ta = num(t, "lat"), to = num(t, "lon");
            if (Double.isNaN(fa + fo + ta + to)) continue;
            double done = distance(fa, fo, p.lat, p.lon), left = distance(p.lat, p.lon, ta, to);
            double direct = Math.max(1, distance(fa, fo, ta, to));
            double score = (done + left - direct) / direct;
            // Single look-ups carry no verdict of their own, so a long way off the line means a wrong route.
            if (!route.has("plausible") && score > 0.35) continue;
            if (!Double.isNaN(p.hdg)) {
                double off = Math.abs((bearing(p.lat, p.lon, ta, to) - p.hdg + 540) % 360 - 180);
                score += off / 180;
            }
            if (score < bestScore) {
                bestScore = score;
                best = new JSONObject().put("from", code(f)).put("fromCity", city(f)).put("to", code(t)).put("toCity", city(t))
                    .put("done", done / Math.max(1, done + left));
            }
        }
        return best;
    }

    private static String code(JSONObject a) {
        String s = str(a, "iata");
        return s.isEmpty() ? str(a, "icao") : s;
    }

    private static String city(JSONObject a) {
        String s = str(a, "location");
        return s.isEmpty() ? str(a, "name") : s;
    }

    // ---- Space Station ----

    /** Finds the station's two orbit lines in either source's reply, checking each line's own check digit. */
    static String[] orbit(String body) {
        String one = null, two = null;
        for (String l : body.replace("\\n", "\n").split("[\\r\\n\"]+")) {
            l = l.trim();
            if (l.length() != 69 || !checks(l)) continue;
            if (l.startsWith("1 25544")) one = l;
            if (l.startsWith("2 25544")) two = l;
        }
        return one == null || two == null ? null : new String[] {one, two};
    }

    private static boolean checks(String l) {
        int sum = 0;
        for (int i = 0; i < 68; i++) {
            char c = l.charAt(i);
            sum += c >= '0' && c <= '9' ? c - '0' : c == '-' ? 1 : 0;
        }
        return l.charAt(68) - '0' == sum % 10;
    }

    // ---- rain ----

    static final int ZOOM = 7, TILES = 1 << ZOOM, TILE = 512;
    static final double RAIN_NM = 50;

    /** The square of map pixels that reaches RAIN_NM either side of a point. */
    static final class Patch {
        final int left, top, size;
        Patch(double lat, double lon) {
            double world = (double) TILES * TILE, r = Math.toRadians(lat);
            double x = (lon + 180) / 360 * world;
            double y = (1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2 * world;
            double half = RAIN_NM / (360 * 60 * Math.cos(r)) * world;
            size = (int) Math.round(half * 2);
            left = (int) Math.round(x - half);
            top = (int) Math.round(y - half);
        }
    }

    /** RainViewer's Universal Blue scale: colour, then 1 light (from 15 dBZ), 2 steady (30) or 3 heavy (40). */
    private static final int[][] SCALE = {
        {0x88ddee, 1}, {0x00a3e0, 1}, {0x0077aa, 1}, {0x005588, 2}, {0xffee00, 2}, {0xffaa00, 3},
        {0xff4400, 3}, {0xc10000, 3}, {0xffaaff, 3}, {0xff77ff, 3}, {0xffffff, 3}};
    /** Purple to pink, so rain never looks like an aircraft's altitude colour. */
    private static final int[] SHADES = {0, 0xFF514DA6, 0xFF8F62D6, 0xFFF0A6EE};

    static int rainLevel(int argb) {
        // Fainter than this is mostly mist and clutter that never reaches the ground.
        if ((argb >>> 24) < 200) return 0;
        int best = Integer.MAX_VALUE, level = 0;
        for (int[] s : SCALE) {
            int r = (argb >> 16 & 255) - (s[0] >> 16 & 255), g = (argb >> 8 & 255) - (s[0] >> 8 & 255), b = (argb & 255) - (s[0] & 255);
            int d = r * r + g * g + b * b;
            if (d < best) { best = d; level = s[1]; }
        }
        return level;
    }

    static void recolour(int[] px) {
        int was = 0, now = 0;
        for (int i = 0; i < px.length; i++) {
            if (px[i] != was) { was = px[i]; now = SHADES[rainLevel(was)]; }
            px[i] = now;
        }
    }

    // ---- alerts ----

    static JSONArray defaultRules() throws JSONException {
        return new JSONArray()
            .put(new JSONObject().put("id", "low").put("name", "Low overhead").put("kind", "low").put("alt", 5000).put("nm", 3).put("on", true))
            .put(new JSONObject().put("id", "a380").put("name", "Airbus A380").put("kind", "type").put("value", "A388").put("nm", 25).put("on", true))
            .put(new JSONObject().put("id", "mil").put("name", "Military and rare types").put("kind", "special").put("nm", 50).put("on", false))
            .put(new JSONObject().put("id", "sos").put("name", "Emergency squawk").put("kind", "squawk").put("nm", 50).put("on", true));
    }

    static boolean matches(JSONObject r, Plane p) {
        if (!r.optBoolean("on") || p.nm > r.optDouble("nm", 25)) return false;
        String kind = r.optString("kind"), v = squash(r.optString("value"));
        if ("low".equals(kind)) return p.alt != null && p.alt <= r.optInt("alt", 5000);
        if ("special".equals(kind)) return p.special;
        if ("squawk".equals(kind)) return p.squawk.equals("7500") || p.squawk.equals("7600") || p.squawk.equals("7700");
        if (v.isEmpty()) return false;
        if ("type".equals(kind)) return v.equals(squash(p.code)) || squash(p.type()).contains(v);
        if ("airline".equals(kind)) return squash(Names.airline(p.call)).contains(v) || (v.length() == 3 && !Names.airline(p.call).isEmpty() && p.call.startsWith(v));
        if ("flight".equals(kind)) return v.equals(squash(p.call)) || v.equals(squash(p.reg));
        return false;
    }

    private static String squash(String s) {
        return s.toUpperCase(Locale.UK).replaceAll("[^A-Z0-9]", "");
    }

    static final class Hit {
        final JSONObject rule;
        final Plane plane;
        Hit(JSONObject r, Plane p) { rule = r; plane = p; }
    }

    /** One hit per aircraft at most, and the same aircraft stays quiet for a while afterwards. */
    static List<Hit> check(JSONArray rules, List<Plane> planes, Map<String, Long> fired, long now) {
        List<Hit> hits = new ArrayList<Hit>();
        for (Plane p : planes) {
            Hit h = null;
            for (int i = 0; i < rules.length(); i++) {
                JSONObject r = rules.optJSONObject(i);
                if (r == null || !matches(r, p)) continue;
                String key = r.optString("id") + "/" + p.hex;
                Long last = fired.get(key);
                fired.put(key, now);
                boolean fresh = last == null || now - last > COOLDOWN_MS;
                if (fresh && (h == null || "squawk".equals(r.optString("kind")))) h = new Hit(r, p);
            }
            if (h != null) hits.add(h);
        }
        return hits;
    }

    /** True between two times of day in minutes, including a stretch that runs past midnight. */
    static boolean quiet(int now, int from, int to) {
        return from <= to ? now >= from && now < to : now >= from || now < to;
    }

    /** "22:30" to 1350. Anything unreadable gives the fallback. */
    static int minutes(String hhmm, int fallback) {
        return hhmm.matches("([01]\\d|2[0-3]):[0-5]\\d") ? Integer.parseInt(hhmm.substring(0, 2)) * 60 + Integer.parseInt(hhmm.substring(3)) : fallback;
    }

    /** Soonest to pass within 2 nm in the next 15 minutes. */
    static Plane nextOver(List<Plane> planes) {
        Plane best = null;
        for (Plane p : planes) {
            if (Double.isNaN(p.cpaMin) || p.cpaMin > 15 || p.cpaNm > 2) continue;
            if (best == null || p.cpaMin < best.cpaMin) best = p;
        }
        return best;
    }

    // ---- wording for notifications ----

    /** What the voice says, such as "Jet2 from Palma, Boeing 737-800, passing overhead in 2 minutes." */
    static String speech(JSONObject rule, Plane p, JSONObject leg, int units) {
        StringBuilder b = new StringBuilder();
        if ("squawk".equals(rule.optString("kind"))) b.append("Emergency code. ");
        String airline = Names.airline(p.call);
        b.append(airline.isEmpty() ? p.type() : airline);
        if (leg != null) b.append(" from ").append(leg.optString("fromCity")).append(" to ").append(leg.optString("toCity"));
        if (!airline.isEmpty()) b.append(", ").append(p.type());
        if (!Double.isNaN(p.cpaMin) && p.cpaMin <= 10 && p.cpaNm <= 2) {
            long m = Math.round(p.cpaMin);
            return b.append(m < 1 ? ", passing overhead now." : ", passing overhead in " + m + (m == 1 ? " minute." : " minutes.")).toString();
        }
        double d = units == 1 ? p.nm * 1.15078 : units == 2 ? p.nm * 1.852 : p.nm;
        long n = Math.max(1, Math.round(d));
        String unit = units == 1 ? "mile" : units == 2 ? "kilometre" : "nautical mile";
        return b.append(", ").append(n).append(' ').append(unit).append(n == 1 ? "" : "s").append(" to the ").append(compass(p.brg)).append('.').toString();
    }

    static String where(Plane p, int units) {
        double d = units == 1 ? p.nm * 1.15078 : units == 2 ? p.nm * 1.852 : p.nm;
        String s = String.format(Locale.UK, "%.1f %s %s", d, units == 1 ? "mi" : units == 2 ? "km" : "nm", compass(p.brg));
        if (p.alt == null) return s;
        return s + (units == 2
            ? String.format(Locale.UK, " at %,d m", Math.round(p.alt * 0.3048))
            : String.format(Locale.UK, " at %,d ft", p.alt));
    }

    /** Turns "192.168.1.50" into the addresses the common receiver programs use. */
    static List<String> receiverUrls(String typed) {
        List<String> out = new ArrayList<String>();
        String s = typed.trim();
        if (s.isEmpty()) return out;
        if (!s.matches("(?i)https?://.*")) s = "http://" + s;
        while (s.endsWith("/")) s = s.substring(0, s.length() - 1);
        if (s.endsWith(".json")) { out.add(s); return out; }
        out.add(s + "/tar1090/data/aircraft.json");
        out.add(s + "/data/aircraft.json");
        out.add(s + "/skyaware/data/aircraft.json");
        if (!s.matches("(?i)https?://[^/]+:\\d+.*")) out.add(s + ":8080/data/aircraft.json");
        return out;
    }
}
