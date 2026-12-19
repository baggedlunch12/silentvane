package io.github.silentvane;

import android.annotation.SuppressLint;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.hardware.SensorManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;

import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

/**
 * Sends the receiver this phone's position, and which way it faces, while another app is in front, so the
 * bearings it shows in ATAK stay right. Runs only while "Show in ATAK" is on, with a notification to stop it.
 */
public class PhoneService extends Service {
    static final String STOP = "stop", CHANNEL = "phone";
    static final long EVERY_MS = 250, GIVE_UP_MS = 10 * 60_000;
    static volatile boolean running, withCompass;

    final Compass compass = new Compass();
    volatile Location fix;
    final LocationListener listener = l -> fix = l;
    HandlerThread thread;
    Handler worker;
    String url;
    long answeredAt;

    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        if (intent == null || STOP.equals(intent.getAction())) {
            stopSelf();
            return START_NOT_STICKY;
        }
        url = intent.getStringExtra("url");
        boolean wanted = intent.getBooleanExtra("compass", false);
        try {
            show(wanted);
        } catch (RuntimeException e) {          // no permission for the location any more
            stopSelf();
            return START_NOT_STICKY;
        }
        if (thread == null) {
            thread = new HandlerThread("phone");
            thread.start();
            worker = new Handler(thread.getLooper());
            answeredAt = System.currentTimeMillis();
            locate(thread.getLooper());
            worker.post(this::report);
        }
        SensorManager sensors = (SensorManager) getSystemService(Context.SENSOR_SERVICE);
        sensors.unregisterListener(compass);
        if (wanted) compass.start(sensors, worker);
        withCompass = wanted;
        running = true;
        return START_NOT_STICKY;
    }

    void show(boolean wanted) {
        NotificationManager notes = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        notes.createNotificationChannel(new NotificationChannel(CHANNEL, "Position for ATAK", NotificationManager.IMPORTANCE_LOW));
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this, 1, new Intent(this, PhoneService.class).setAction(STOP),
                PendingIntent.FLAG_IMMUTABLE);
        Notification n = new Notification.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.ic_menu_compass)
                .setContentTitle("SilentVane is feeding ATAK")
                .setContentText(wanted ? "Sending this phone's position and compass to the receiver"
                        : "Sending this phone's position to the receiver")
                .setContentIntent(open)
                .setOngoing(true)
                .addAction(new Notification.Action.Builder(null, "Stop", stop).build())
                .build();
        if (Build.VERSION.SDK_INT >= 29) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
        else startForeground(1, n);
    }

    @SuppressLint("MissingPermission")
    void locate(Looper on) {
        LocationManager locations = (LocationManager) getSystemService(Context.LOCATION_SERVICE);
        for (String p : new String[]{LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER}) {
            try {
                Location last = locations.getLastKnownLocation(p);
                if (last != null && (fix == null || last.getTime() > fix.getTime())) fix = last;
                if (locations.isProviderEnabled(p)) locations.requestLocationUpdates(p, 2000, 0, listener, on);
            } catch (RuntimeException ignored) {    // not on this phone, or not allowed
            }
        }
    }

    void report() {
        if (thread == null) return;
        long began = System.currentTimeMillis();
        Location at = fix != null && began - fix.getTime() < 30_000 ? fix : null;
        // Only true north will do; for that, an old position is as good as a new one.
        double facing = withCompass && fix != null ? compass.heading(fix) : Double.NaN;
        StringBuilder say = new StringBuilder("{");
        if (at != null) say.append(String.format(Locale.ROOT, "\"lat\":%.7f,\"lon\":%.7f", at.getLatitude(), at.getLongitude()));
        if (!Double.isNaN(facing)) say.append(String.format(Locale.ROOT, at != null ? ",\"heading\":%.1f" : "\"heading\":%.1f", facing));
        String answer = post(say.append("}").toString());
        long now = System.currentTimeMillis();
        if (answer != null) answeredAt = now;
        if (answer != null && answer.contains("\"atak\": false") || now - answeredAt > GIVE_UP_MS) {
            stopSelf();                             // switched off on the page, or the receiver is long gone
            return;
        }
        long pause = answer == null ? 2000 : Double.isNaN(facing) ? 2000 : EVERY_MS;
        worker.postDelayed(this::report, Math.max(20, pause - (now - began)));
    }

    /** The receiver's answer, or null. */
    String post(String body) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(url + "/api/phone").openConnection();
            c.setConnectTimeout(2000);
            c.setReadTimeout(2000);
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", "application/json");
            try (OutputStream out = c.getOutputStream()) {
                out.write(body.getBytes(StandardCharsets.UTF_8));
            }
            if (c.getResponseCode() != 200) return null;
            byte[] got = new byte[1000];
            int n = 0, k;
            try (InputStream in = c.getInputStream()) {
                while (n < got.length && (k = in.read(got, n, got.length - n)) > 0) n += k;
            }
            return new String(got, 0, n, StandardCharsets.UTF_8);
        } catch (Exception e) {
            return null;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    @Override
    public void onTaskRemoved(Intent root) {
        stopSelf();                                 // the app was swiped away
    }

    @Override
    public void onDestroy() {
        running = false;
        ((SensorManager) getSystemService(Context.SENSOR_SERVICE)).unregisterListener(compass);
        ((LocationManager) getSystemService(Context.LOCATION_SERVICE)).removeUpdates(listener);
        if (thread != null) thread.quit();
        thread = null;
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
