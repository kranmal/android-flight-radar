package uk.ketan.radar;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.location.Address;
import android.location.Geocoder;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.util.Log;
import android.view.View;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.util.List;
import java.util.Locale;

/** Hosts the screens (assets/index.html) and gives them live data, location and notifications. */
public class MainActivity extends Activity implements LocationListener, Engine.Listener {
    private static final int ASK_LOCATION = 1, ASK_NOTIFY = 2;
    private static final String NOTIFY = "android.permission.POST_NOTIFICATIONS";

    private WebView web;
    private Engine engine;
    private final Rain rain = new Rain();
    private Compass compass;
    private boolean compassWanted;
    private boolean ready, desk;
    private String openHex;
    private double namedLat = Double.NaN, namedLon = Double.NaN;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        engine = Engine.get(this);
        openHex = getIntent().getStringExtra("hex");
        compass = new Compass(this, new Compass.Listener() {
            @Override public void onTurn(String json) { call("turn", json); }
        });
        web = new WebView(this);
        web.setBackgroundColor(0xFF0B1618);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setAllowFileAccessFromFileURLs(false);
        s.setAllowUniversalAccessFromFileURLs(false);
        s.setAllowContentAccess(false);
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, String url) {
                // Credit links open in the browser. Nothing else may replace the app's own page.
                if (url.startsWith("https://")) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url))); } catch (RuntimeException ignored) { }
                }
                return true;
            }
            @Override public void onPageFinished(WebView v, String url) {
                ready = true;
                pushSettings();
                if (engine.last() != null) call("data", engine.last());
                openFromAlert();
                // On a first run this waits until the location question has been answered.
                if (located() || !"gps".equals(engine.mode())) offerIcon();
            }
        });
        web.addJavascriptInterface(new Bridge(), "Android");
        setContentView(web);
        web.loadUrl("file:///android_asset/index.html");
        if (b == null && "gps".equals(engine.mode()) && !located()) askLocation();
    }

    @Override protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        openHex = i.getStringExtra("hex");
        openFromAlert();
    }

    private void openFromAlert() {
        if (!ready || openHex == null) return;
        call("open", JSONObject.quote(openHex));
        openHex = null;
    }

    @Override protected void onResume() {
        super.onResume();
        web.onResume();
        engine.setListener(this);
        engine.setUi(true);
        startLocation();
        if (compassWanted) startCompass();
        pushSettings();
        if (engine.backgroundWanted()) watch(true);
        if (desk) immersive(true);
    }

    @Override protected void onPause() {
        engine.setListener(null);
        compass.stop();
        engine.setUi(false);
        ((LocationManager) getSystemService(LOCATION_SERVICE)).removeUpdates(this);
        web.onPause();
        super.onPause();
    }

    @Override protected void onDestroy() {
        web.destroy();
        super.onDestroy();
    }

    @Override public void onBackPressed() {
        if (!ready) { super.onBackPressed(); return; }
        web.evaluateJavascript("App.back()", new ValueCallback<String>() {
            @Override public void onReceiveValue(String handled) {
                if (!"true".equals(handled)) finish();
            }
        });
    }

    // ---- to the screens ----

    private void call(String fn, String json) {
        if (!ready) return;
        web.evaluateJavascript("App." + fn + "(" + json.replace("\u2028", "").replace("\u2029", "") + ")", null);
    }

    @Override public void onData(final String json) {
        runOnUiThread(new Runnable() {
            @Override public void run() { call("data", json); }
        });
    }

    private void pushSettings() {
        try {
            JSONObject s = new JSONObject(engine.settings());
            s.put("notify", Compat.notificationsOn(this)).put("located", located())
                .put("canPin", Compat.canPin(this)).put("pinned", Compat.pinned(this))
                .put("hasCompass", compass.available()).put("hasWidget", Widget.inUse(this));
            call("settings", s.toString());
        } catch (JSONException e) {
            Log.w("Radar", "Settings unreadable", e);
        }
    }

    // ---- from the screens ----

    private final class Bridge {
        @JavascriptInterface public void save(final String json) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    try {
                        JSONObject c = new JSONObject(json);
                        engine.update(c);
                        if (c.has("background")) {
                            watch(c.optBoolean("background"));
                            if (c.optBoolean("background")) askNotify();
                        }
                        if (c.has("mode")) {
                            if (!"gps".equals(c.optString("mode"))) return;
                            if (located()) startLocation(); else askLocation();
                        }
                        if (c.has("refresh") || c.has("source") || c.has("receiver")) engine.refreshNow();
                    } catch (JSONException e) {
                        Log.w("Radar", "Bad message", e);
                    }
                }
            });
        }

        @JavascriptInterface public void place(final String typed) { findPlace(typed); }

        @JavascriptInterface public void notifications() {
            runOnUiThread(new Runnable() { @Override public void run() { askNotify(); } });
        }

        @JavascriptInterface public void rain(double lat, double lon, boolean past) {
            rain.ask(lat, lon, past, new Rain.Listener() {
                @Override public void onRain(final String json) {
                    runOnUiThread(new Runnable() { @Override public void run() { if (!isDestroyed()) call("rain", json); } });
                }
            });
        }

        @JavascriptInterface public void compass(final boolean on) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    compassWanted = on;
                    if (on) startCompass(); else compass.stop();
                }
            });
        }

        @JavascriptInterface public void logbook(boolean clear) {
            engine.logbook(clear, new Engine.Listener() {
                @Override public void onData(final String json) {
                    runOnUiThread(new Runnable() { @Override public void run() { if (!isDestroyed()) call("logbook", json); } });
                }
            });
        }

        @JavascriptInterface public void station() {
            engine.station(new Engine.Listener() {
                @Override public void onData(final String json) {
                    runOnUiThread(new Runnable() { @Override public void run() { if (!isDestroyed()) call("station", json); } });
                }
            });
        }

        @JavascriptInterface public void reminders(String list) { Reminder.set(getApplicationContext(), list); }

        @JavascriptInterface public void widget() {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    if (!Compat.pinWidget(MainActivity.this)) onMessage("Hold an empty part of your home screen, tap Widgets, then choose Flight Radar.");
                }
            });
        }

        @JavascriptInterface public void icon() {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    if (!Compat.pin(MainActivity.this)) onMessage("Your home screen app doesn't allow this. Hold the Flight Radar icon in your app list and drag it across.");
                }
            });
        }

        @JavascriptInterface public void desk(final boolean on) {
            runOnUiThread(new Runnable() { @Override public void run() { setDesk(on); } });
        }
    }

    private void startCompass() {
        double[] c = engine.centre();
        compass.start(c[0], c[1]);
    }

    private void setDesk(boolean on) {
        desk = on;
        setRequestedOrientation(on ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        if (on) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        immersive(on);
    }

    private void immersive(boolean on) {
        web.setSystemUiVisibility(on
            ? View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            : View.SYSTEM_UI_FLAG_VISIBLE);
    }

    /** Asks once, the first time the app is opened. After that it is a button in Settings. */
    private void offerIcon() {
        if (engine.pinAsked()) return;
        web.postDelayed(new Runnable() {
            @Override public void run() {
                if (isFinishing() || !hasWindowFocus() || engine.pinAsked()) return;
                try { engine.update(new JSONObject().put("pinAsked", true)); } catch (JSONException ignored) { }
                if (Compat.canPin(MainActivity.this) && !Compat.pinned(MainActivity.this)) Compat.pin(MainActivity.this);
            }
        }, 900);
    }

    private void watch(boolean on) {
        try {
            WatchService.set(this, on);
        } catch (RuntimeException e) {
            Log.w("Radar", "Could not change the background watcher", e);
        }
    }

    // ---- permissions ----

    private boolean located() {
        return checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    private void askLocation() {
        requestPermissions(new String[] {Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION}, ASK_LOCATION);
    }

    private void askNotify() {
        if (Compat.notificationsOn(this)) return;
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(NOTIFY) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] {NOTIFY}, ASK_NOTIFY);
        } else {
            openAppSettings();
        }
    }

    private void openAppSettings() {
        startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
    }

    @Override public void onRequestPermissionsResult(int code, String[] names, int[] got) {
        if (got.length == 0) return;
        if (code == ASK_LOCATION) {
            offerIcon();
            if (located()) {
                startLocation();
            } else {
                try { engine.update(new JSONObject().put("mode", "fixed")); } catch (JSONException ignored) { }
                call("message", JSONObject.quote("Location is off, so the radar stays centred on your fixed point."));
            }
        } else if (code == ASK_NOTIFY && got[0] != PackageManager.PERMISSION_GRANTED && !shouldShowRequestPermissionRationale(NOTIFY)) {
            openAppSettings();
        }
        pushSettings();
    }

    // ---- location ----

    private void startLocation() {
        if (!"gps".equals(engine.mode()) || !located()) return;
        LocationManager m = (LocationManager) getSystemService(LOCATION_SERVICE);
        m.removeUpdates(this);
        Location best = null;
        for (String p : m.getAllProviders()) {
            if (LocationManager.PASSIVE_PROVIDER.equals(p)) continue;
            try {
                Location l = m.getLastKnownLocation(p);
                if (l != null && (best == null || l.getTime() > best.getTime())) best = l;
                m.requestLocationUpdates(p, 30000, 200, this);
            } catch (SecurityException ignored) {
                // Approximate location only: the GPS provider is not available to us.
            } catch (IllegalArgumentException ignored) { }
        }
        if (best != null) onLocationChanged(best);
    }

    @Override public void onLocationChanged(Location l) {
        if (!"gps".equals(engine.mode())) return;
        engine.setCentre(l.getLatitude(), l.getLongitude(), null);
        if (Double.isNaN(namedLat) || Core.distance(namedLat, namedLon, l.getLatitude(), l.getLongitude()) > 1.5) {
            namedLat = l.getLatitude();
            namedLon = l.getLongitude();
            namePlace(namedLat, namedLon);
        }
    }

    @Override public void onStatusChanged(String p, int s, Bundle b) { }
    @Override public void onProviderEnabled(String p) { }
    @Override public void onProviderDisabled(String p) { }

    private void namePlace(final double lat, final double lon) {
        new Thread() {
            @Override public void run() {
                String name = "you";
                try {
                    List<Address> a = new Geocoder(MainActivity.this, Locale.UK).getFromLocation(lat, lon, 1);
                    if (a != null && !a.isEmpty()) name = label(a.get(0), name);
                } catch (IOException ignored) {
                } catch (IllegalArgumentException ignored) { }
                if ("gps".equals(engine.mode())) {
                    engine.setCentre(lat, lon, name);
                    settingsChanged();
                }
            }
        }.start();
    }

    private static String label(Address a, String other) {
        return a.getLocality() != null ? a.getLocality() : a.getSubAdminArea() != null ? a.getSubAdminArea() : other;
    }

    private void settingsChanged() {
        runOnUiThread(new Runnable() { @Override public void run() { if (!isDestroyed()) pushSettings(); } });
    }

    /** Accepts a town, a postcode, or "51.5, -0.12". */
    private void findPlace(final String typed) {
        new Thread() {
            @Override public void run() {
                String[] n = typed.trim().split("\\s*,\\s*");
                try {
                    double la = Double.parseDouble(n[0]), lo = Double.parseDouble(n[1]);
                    if (Math.abs(la) <= 85 && Math.abs(lo) <= 180) { done(la, lo, "your point"); return; }
                } catch (RuntimeException ignored) { }
                try {
                    List<Address> a = new Geocoder(MainActivity.this, Locale.UK).getFromLocationName(typed, 1);
                    if (a != null && !a.isEmpty()) {
                        done(a.get(0).getLatitude(), a.get(0).getLongitude(), label(a.get(0), typed.trim()));
                        return;
                    }
                } catch (IOException ignored) {
                } catch (IllegalArgumentException ignored) { }
                onMessage("Couldn't find that place. Try a town, a postcode, or latitude, longitude.");
            }
            private void done(double la, double lo, String name) {
                try { engine.update(new JSONObject().put("mode", "fixed")); } catch (JSONException ignored) { }
                engine.setCentre(la, lo, name);
                settingsChanged();
                onMessage("Radar centred on " + name + ".");
            }
        }.start();
    }

    private void onMessage(final String text) {
        runOnUiThread(new Runnable() { @Override public void run() { call("message", JSONObject.quote(text)); } });
    }
}
