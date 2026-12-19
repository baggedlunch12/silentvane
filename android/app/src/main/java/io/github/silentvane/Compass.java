package io.github.silentvane;

import android.hardware.GeomagneticField;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.Location;
import android.os.Handler;

/** Which way the phone faces. */
class Compass implements SensorEventListener {
    private final float[] r = new float[9];
    private volatile double magnetic = Double.NaN;      // degrees clockwise from magnetic north
    private volatile long turnedAt;

    void start(SensorManager sensors, Handler on) {
        Sensor rotation = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
        if (rotation != null) sensors.registerListener(this, rotation, SensorManager.SENSOR_DELAY_UI, on);
    }

    /** Degrees from true north with a position, from magnetic north without; NaN when not known now. */
    double heading(Location at) {
        double h = magnetic;
        if (Double.isNaN(h) || System.currentTimeMillis() - turnedAt > 2000) return Double.NaN;
        if (at != null) {
            h += new GeomagneticField((float) at.getLatitude(), (float) at.getLongitude(),
                    (float) at.getAltitude(), System.currentTimeMillis()).getDeclination();
        }
        return (h + 360) % 360;
    }

    @Override
    public void onSensorChanged(SensorEvent e) {
        SensorManager.getRotationMatrixFromVector(r, e.values);
        // Lying flat: where the top edge points. Upright, as on a chest mount: where the back faces.
        boolean flat = Math.abs(r[8]) > 0.7;
        double east = flat ? r[1] : -r[2], north = flat ? r[4] : -r[5];
        magnetic = (Math.toDegrees(Math.atan2(east, north)) + 360) % 360;
        turnedAt = System.currentTimeMillis();
    }

    @Override
    public void onAccuracyChanged(Sensor sensor, int accuracy) {
    }
}
