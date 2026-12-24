package uk.ketan.radar;

import android.content.Context;
import android.hardware.GeomagneticField;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;

/** Which way the phone is pointing, smoothed, about 15 times a second. */
final class Compass implements SensorEventListener {
    interface Listener { void onTurn(String json); }

    private final SensorManager manager;
    private final Sensor sensor;
    private final Listener out;
    private final float[] now = new float[9], smooth = new float[9];
    private boolean fresh, running;
    private long sentAt;
    private double declination;
    private int accuracy = 3;

    Compass(Context c, Listener l) {
        manager = (SensorManager) c.getSystemService(Context.SENSOR_SERVICE);
        sensor = manager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
        out = l;
    }

    boolean available() { return sensor != null; }

    void start(double lat, double lon) {
        // The sensor finds magnetic north. The map and bearings use true north.
        declination = new GeomagneticField((float) lat, (float) lon, 0, System.currentTimeMillis()).getDeclination();
        if (running || sensor == null) return;
        fresh = true;
        running = manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME);
    }

    void stop() {
        if (running) manager.unregisterListener(this);
        running = false;
    }

    @Override public void onSensorChanged(SensorEvent e) {
        float[] v = e.values;
        if (v.length > 4) { v = new float[4]; System.arraycopy(e.values, 0, v, 0, 4); }
        SensorManager.getRotationMatrixFromVector(now, v);
        for (int i = 0; i < 9; i++) smooth[i] = fresh ? now[i] : smooth[i] + (now[i] - smooth[i]) * 0.2f;
        fresh = false;
        long t = System.currentTimeMillis();
        if (t - sentAt < 66) return;
        sentAt = t;
        StringBuilder b = new StringBuilder("{\"r\":[");
        for (int i = 0; i < 9; i++) b.append(i > 0 ? "," : "").append(Math.round(smooth[i] * 10000) / 10000.0);
        out.onTurn(b.append("],\"d\":").append(Math.round(declination * 100) / 100.0).append(",\"a\":").append(accuracy).append('}').toString());
    }

    @Override public void onAccuracyChanged(Sensor s, int a) { accuracy = a; }
}
