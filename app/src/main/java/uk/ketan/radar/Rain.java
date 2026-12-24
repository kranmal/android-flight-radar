package uk.ketan.radar;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Base64;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.Map;

/** Rain radar from RainViewer: joins map tiles into one square around the centre and recolours it. */
final class Rain {
    interface Listener { void onRain(String json); }

    private static final String INDEX = "https://api.rainviewer.com/public/weather-maps.json";
    private static final int KEEP = 26;

    private final Handler worker;
    /** Finished pictures by frame and place, oldest dropped first. */
    private final Map<String, JSONObject> done = new LinkedHashMap<String, JSONObject>() {
        @Override protected boolean removeEldestEntry(Map.Entry<String, JSONObject> e) { return size() > KEEP; }
    };
    private JSONObject index;
    private long indexAt;
    private volatile int wanted;

    Rain() {
        HandlerThread t = new HandlerThread("rain");
        t.start();
        worker = new Handler(t.getLooper());
    }

    /** Sends the newest picture, and with past set, the rest of the last two hours too. */
    void ask(final double lat, final double lon, final boolean past, final Listener out) {
        final int ticket = ++wanted;
        worker.post(new Runnable() {
            @Override public void run() {
                if (ticket != wanted) return;
                try {
                    work(ticket, lat, lon, past, out);
                } catch (IOException e) {
                    Log.i("Radar", "Rain unavailable: " + e.getMessage());
                    out.onRain("{\"error\":true}");
                } catch (JSONException e) {
                    Log.i("Radar", "Rain unreadable");
                    out.onRain("{\"error\":true}");
                }
            }
        });
    }

    private void work(int ticket, double lat, double lon, boolean past, Listener out) throws IOException, JSONException {
        long now = System.currentTimeMillis();
        if (index == null || now - indexAt > 2 * 60000) {
            index = new JSONObject(new String(Engine.http(INDEX, null), "UTF-8"));
            indexAt = now;
        }
        String host = index.getString("host");
        if (!host.startsWith("https://")) throw new IOException("Unexpected host");
        JSONArray frames = index.getJSONObject("radar").getJSONArray("past");
        if (frames.length() == 0) throw new IOException("No frames");
        JSONArray times = new JSONArray();
        for (int i = 0; i < frames.length(); i++) times.put(frames.getJSONObject(i).getLong("time") * 1000);
        out.onRain(new JSONObject().put("times", times).put("lat", lat).put("lon", lon).toString());

        Core.Patch area = new Core.Patch(lat, lon);
        for (int i = frames.length() - 1; i >= 0; i--) {
            if (ticket != wanted) return;
            JSONObject f = frames.getJSONObject(i);
            String key = f.getString("path") + "/" + area.left + "/" + area.top;
            JSONObject pic = done.get(key);
            if (pic == null) {
                pic = draw(host + f.getString("path"), area).put("time", f.getLong("time") * 1000).put("lat", lat).put("lon", lon);
                done.put(key, pic);
            }
            out.onRain(pic.toString());
            if (!past) return;
        }
    }

    private static JSONObject draw(String base, Core.Patch a) throws IOException, JSONException {
        Bitmap all = Bitmap.createBitmap(a.size, a.size, Bitmap.Config.ARGB_8888);
        int[] px = new int[Core.TILE * Core.TILE];
        boolean wet = false;
        for (int ty = (int) Math.floor(a.top / (double) Core.TILE); ty * Core.TILE < a.top + a.size; ty++) {
            if (ty < 0 || ty >= Core.TILES) continue;
            for (int tx = (int) Math.floor(a.left / (double) Core.TILE); tx * Core.TILE < a.left + a.size; tx++) {
                byte[] png = Engine.http(base + "/" + Core.TILE + "/" + Core.ZOOM + "/" + (tx + Core.TILES) % Core.TILES + "/" + ty + "/2/0_0.png", null);
                BitmapFactory.Options o = new BitmapFactory.Options();
                o.inScaled = false;
                Bitmap t = BitmapFactory.decodeByteArray(png, 0, png.length, o);
                if (t == null || t.getWidth() != Core.TILE || t.getHeight() != Core.TILE) throw new IOException("Bad tile");
                t.getPixels(px, 0, Core.TILE, 0, 0, Core.TILE, Core.TILE);
                t.recycle();
                Core.recolour(px);
                // The part of this tile that falls inside the square.
                int x = tx * Core.TILE - a.left, y = ty * Core.TILE - a.top;
                int x0 = Math.max(0, -x), y0 = Math.max(0, -y);
                int w = Math.min(Core.TILE, a.size - x) - x0, h = Math.min(Core.TILE, a.size - y) - y0;
                if (w <= 0 || h <= 0) continue;
                all.setPixels(px, y0 * Core.TILE + x0, Core.TILE, x + x0, y + y0, w, h);
                for (int j = y0; !wet && j < y0 + h; j++) for (int i = x0; i < x0 + w; i++) if (px[j * Core.TILE + i] != 0) { wet = true; break; }
            }
        }
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        all.compress(Bitmap.CompressFormat.PNG, 100, b);
        all.recycle();
        return new JSONObject().put("wet", wet).put("url", "data:image/png;base64," + Base64.encodeToString(b.toByteArray(), Base64.NO_WRAP));
    }
}
