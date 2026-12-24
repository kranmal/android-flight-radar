package uk.ketan.radar;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Plain checks with no test library. build.sh runs them before every build. */
public class CoreCheck {
    static int n;
    static void ok(String what, boolean pass) {
        n++;
        if (!pass) throw new AssertionError(what);
    }
    static void near(String what, double got, double want, double tol) { ok(what + " got " + got, Math.abs(got - want) <= tol); }

    public static void main(String[] x) throws Exception {
        double la = 51.5, lo = -0.12;
        near("Heathrow to Edinburgh nm", Core.distance(51.4775, -0.4614, 55.95, -3.3725), 288, 2);
        near("due east", Core.bearing(0, 0, 0, 1), 90, 0.01);
        near("due south", Core.bearing(1, 0, 0, 0), 180, 0.01);
        near("elevation", Core.elevation(3900, 5.1), 7.2, 0.2);
        ok("below horizon far away", Core.elevation(1000, 100) < 0);
        ok("compass wrap", Core.compass(350).equals("north") && Core.compass(140).equals("south-east"));

        String feed = "{\"ac\":["
            + "{\"hex\":\"aaa\",\"flight\":\"EXS47K  \",\"r\":\"G-ABCD\",\"t\":\"B738\",\"lat\":51.4,\"lon\":-0.12,\"alt_baro\":3900,\"gs\":180,\"track\":0,\"baro_rate\":-850,\"squawk\":\"4671\"},"
            + "{\"hex\":\"bbb\",\"lat\":51.6,\"lon\":-0.07,\"alt_baro\":\"ground\"},"
            + "{\"hex\":\"ccc\",\"flight\":null,\"t\":null,\"lat\":51.6,\"lon\":-0.12,\"alt_baro\":null,\"track\":0,\"gs\":100},"
            + "{\"hex\":\"ddd\",\"alt_baro\":100},"
            + "{\"hex\":\"eee\",\"lat\":51.55,\"lon\":-0.07,\"seen_pos\":90},"
            + "{\"hex\":\"fff\",\"flight\":\"UAE19\",\"t\":\"A388\",\"lat\":51.3,\"lon\":-0.36,\"alt_baro\":9800,\"dbFlags\":1,\"squawk\":\"7700\"},"
            + "{\"hex\":\"999\",\"lat\":55.9,\"lon\":-3.2,\"alt_baro\":30000}]}";
        List<Core.Plane> ps = Core.parse(feed, la, lo, 50);
        ok("skips ground, stale, no position, too far: " + ps.size(), ps.size() == 3);
        Core.Plane a = ps.get(0).hex.equals("aaa") ? ps.get(0) : ps.get(1);
        ok("trims callsign", a.call.equals("EXS47K"));
        near("closest approach miss", a.cpaNm, 0, 0.05);
        near("closest approach minutes", a.cpaMin, 2.0, 0.05);
        Core.Plane c = ps.get(0).hex.equals("ccc") ? ps.get(0) : ps.get(1);
        ok("null fields", c.alt == null && c.name().equals("CCC") && c.type().equals("Unknown type"));
        ok("moving away", Double.isNaN(c.cpaMin));
        ok("json without altitude", !Core.json(c, null).has("alt"));
        ok("receiver shape", Core.parse(feed.replace("\"ac\"", "\"aircraft\""), la, lo, 50).size() == 3);
        try { Core.parse("{}", la, lo, 50); ok("rejects junk", false); } catch (org.json.JSONException e) { ok("rejects junk", true); }

        Map<String, Long> fired = new HashMap<String, Long>();
        JSONArray rules = Core.defaultRules();
        List<Core.Hit> h = Core.check(rules, ps, fired, 1000);
        ok("one hit for the A380, emergency first", h.size() == 1 && h.get(0).rule.optString("id").equals("sos"));
        ok("quiet afterwards", Core.check(rules, ps, fired, 2000).isEmpty());
        ok("fires again later", Core.check(rules, ps, fired, 2000 + Core.COOLDOWN_MS + 1).size() == 1);
        JSONObject r = new JSONObject().put("on", true).put("nm", 50).put("kind", "type").put("value", "a380");
        ok("friendly type name", Core.matches(r, ps.get(2)) && !Core.matches(r, a));
        r.put("kind", "flight").put("value", "g abcd");
        ok("registration without hyphen", Core.matches(r, a));
        r.put("value", "");
        ok("empty value never matches", !Core.matches(r, c));

        JSONObject lcy = new JSONObject().put("iata", "LCY").put("location", "London").put("lat", 51.505).put("lon", 0.055);
        JSONObject pmi = new JSONObject().put("iata", "PMI").put("location", "Palma").put("lat", 39.55).put("lon", 2.73);
        JSONObject route = new JSONObject().put("plausible", true).put("_airports", new JSONArray().put(lcy).put(pmi).put(lcy));
        JSONObject leg = Core.leg(route, a);
        ok("inbound leg chosen from heading", leg.getString("from").equals("PMI") && leg.getDouble("done") > 0.98);
        ok("implausible route dropped", Core.leg(route.put("plausible", false), a) == null);
        ok("unknown route", Core.leg(new JSONObject("{\"airport_codes\":\"unknown\",\"_airports\":[]}"), a) == null);

        JSONObject far = new JSONObject().put("iata", "JFK").put("lat", 40.6).put("lon", -73.8);
        JSONObject farther = new JSONObject().put("iata", "MIA").put("lat", 25.8).put("lon", -80.3);
        ok("wrong single route dropped", Core.leg(new JSONObject().put("_airports", new JSONArray().put(far).put(farther)), a) == null);
        ok("right single route kept", Core.leg(new JSONObject().put("_airports", new JSONArray().put(pmi).put(lcy)), a) != null);

        Core.Patch z = new Core.Patch(la, lo);
        near("rain square is 100 nm wide", z.size * 360.0 * 60 * Math.cos(Math.toRadians(la)) / 65536, 100, 0.3);
        near("rain centre x tile", (z.left + z.size / 2.0) / 512, 63.957, 0.01);
        near("rain centre y tile", (z.top + z.size / 2.0) / 512, 42.567, 0.01);
        int[] c4 = {0xff00a3e0, 0xff005588, 0xffff4400, 0x96cec087, 0, 0xffffee00};
        int[] want = {1, 2, 3, 0, 0, 2};
        for (int i = 0; i < c4.length; i++) ok("rain colour " + i, Core.rainLevel(c4[i]) == want[i]);
        Core.recolour(c4);
        ok("recoloured", c4[0] == 0xFF514DA6 && c4[2] == 0xFFF0A6EE && c4[3] == 0);

        ok("airline", Names.airline("EXS47K").equals("Jet2") && Names.airline("GCLTZ").isEmpty() && Names.airline("").isEmpty());
        Names.load(new java.io.FileInputStream("app/src/main/assets/airlines.txt"));
        ok("long airline list", !Names.airline("AAY123").isEmpty() && Names.airline("XQZ1").isEmpty());
        ok("our own names win", Names.airline("EXS47K").equals("Jet2") && Names.airline("AWC8").equals("Titan Airways"));
        r = new JSONObject().put("on", true).put("nm", 50).put("kind", "airline").put("value", "emirates");
        ok("airline alert", Core.matches(r, ps.get(2)) && !Core.matches(r, a) && !Core.matches(r, c));
        ok("airline code alert", Core.matches(r.put("value", "exs"), a));
        ok("quiet past midnight", Core.quiet(23 * 60, 1320, 420) && Core.quiet(60, 1320, 420) && !Core.quiet(720, 1320, 420));
        ok("quiet in the day", Core.quiet(720, 600, 780) && !Core.quiet(780, 600, 780));
        ok("times", Core.minutes("22:30", 0) == 1350 && Core.minutes("25:00", 7) == 7 && Core.minutes("", 7) == 7);
        ok("next overhead", Core.nextOver(ps) == a);
        route.put("plausible", true);
        String say = Core.speech(new JSONObject().put("kind", "low"), a, Core.leg(route, a), 0);
        ok("speech: " + say, say.equals("Jet2 from Palma to London, Boeing 737-800, passing overhead in 2 minutes."));
        say = Core.speech(new JSONObject().put("kind", "squawk"), ps.get(2), null, 1);
        ok("speech: " + say, say.equals("Emergency code. Emirates, Airbus A380, 17 miles to the south-west."));
        String l1 = "1 25544U 98067A   26358.51041667  .00016717  00000-0  30305-3 0  9990", l2 = "2 25544  51.6312 105.4321 0004321 130.5360 325.0288 15.49578412544326";
        ok("orbit as text", Core.orbit("ISS (ZARYA)             \r\n" + l1 + "\r\n" + l2 + "\r\n") != null);
        ok("orbit as json", Core.orbit("{\"header\":\"ISS (ZARYA)\",\"line1\":\"" + l1 + "\",\"line2\":\"" + l2 + "\"}")[1].equals(l2));
        ok("damaged orbit refused", Core.orbit(l1.replace("26358", "26368") + "\n" + l2) == null);
        ok("receiver address", Core.receiverUrls("192.168.1.5").get(0).equals("http://192.168.1.5/tar1090/data/aircraft.json"));
        ok("receiver port kept", Core.receiverUrls("http://pi:8080/").size() == 3);
        ok("notification text", Core.where(a, 0).equals("6.0 nm south at 3,900 ft"));
        System.out.println(n + " checks passed");
    }
}
