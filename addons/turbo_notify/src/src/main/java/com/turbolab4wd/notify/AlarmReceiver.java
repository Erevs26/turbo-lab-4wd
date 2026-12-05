package com.turbolab4wd.notify;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import java.util.HashSet;
import java.util.Set;

/**
 * Riceve la sveglia e mostra la notifica. Gli avvisi programmati stanno anche in SharedPreferences,
 * così dopo il riavvio del telefono (BOOT_COMPLETED) si riprogrammano.
 */
public class AlarmReceiver extends BroadcastReceiver {

    static final String PREFS = "turbo_notify";
    static final String CHANNEL = "officina";
    static final String EXTRA_ID = "id";

    @Override
    public void onReceive(Context c, Intent intent) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            SharedPreferences p = prefs(c);
            for (String k : new HashSet<>(p.getStringSet("ids", new HashSet<>()))) {
                int id = Integer.parseInt(k);
                arm(c, id, p.getLong("at_" + id, 0));
            }
            return;
        }
        int id = intent.getIntExtra(EXTRA_ID, -1);
        SharedPreferences p = prefs(c);
        if (id < 0 || !p.getStringSet("ids", new HashSet<>()).contains(String.valueOf(id))) {
            return;
        }
        show(c, id, p.getString("title_" + id, ""), p.getString("text_" + id, ""));
        forget(c, id);
    }

    static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    static void save(Context c, int id, String title, String text, long at) {
        SharedPreferences p = prefs(c);
        Set<String> ids = new HashSet<>(p.getStringSet("ids", new HashSet<>()));
        ids.add(String.valueOf(id));
        p.edit().putStringSet("ids", ids).putString("title_" + id, title).putString("text_" + id, text)
                .putLong("at_" + id, at).apply();
    }

    static void forget(Context c, int id) {
        SharedPreferences p = prefs(c);
        Set<String> ids = new HashSet<>(p.getStringSet("ids", new HashSet<>()));
        ids.remove(String.valueOf(id));
        p.edit().putStringSet("ids", ids).remove("title_" + id).remove("text_" + id).remove("at_" + id).apply();
    }

    static PendingIntent alarmIntent(Context c, int id) {
        Intent i = new Intent(c, AlarmReceiver.class);
        i.putExtra(EXTRA_ID, id);
        return PendingIntent.getBroadcast(c, id, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    /** Sveglia "non esatta" (non serve il permesso delle sveglie esatte): può arrivare con qualche minuto di ritardo. */
    static void arm(Context c, int id, long at) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am == null) {
            return;
        }
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, Math.max(at, System.currentTimeMillis() + 1000L), alarmIntent(c, id));
    }

    static void cancel(Context c, int id) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am != null) {
            am.cancel(alarmIntent(c, id));
        }
        forget(c, id);
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm != null) {
            nm.cancel(id);
        }
    }

    static void show(Context c, int id, String title, String text) {
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) {
            return;
        }
        Notification.Builder b;
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Lavori in officina", NotificationManager.IMPORTANCE_DEFAULT);
            ch.setDescription("Avvisa quando una miglioria del garage è finita");
            nm.createNotificationChannel(ch);
            b = new Notification.Builder(c, CHANNEL);
        } else {
            b = new Notification.Builder(c);
        }
        Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (open != null) {
            open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            b.setContentIntent(PendingIntent.getActivity(c, id, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        }
        b.setSmallIcon(R.drawable.ic_turbo_notify)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setColor(0xFFFF8A1F)
                .setAutoCancel(true);
        nm.notify(id, b.build());
    }
}
