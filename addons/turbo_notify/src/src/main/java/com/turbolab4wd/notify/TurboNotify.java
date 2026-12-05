package com.turbolab4wd.notify;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.os.Build;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

/**
 * Notifiche locali programmate, chiamate da GDScript con Engine.get_singleton("TurboNotify"):
 *   schedule(id, titolo, testo, secondi)  -> avviso tra "secondi" secondi (anche a gioco chiuso)
 *   cancel(id)                            -> toglie l'avviso programmato o già mostrato
 *   askPermission() / hasPermission()     -> permesso per le notifiche (Android 13+)
 */
public class TurboNotify extends GodotPlugin {

    private static final int PERMISSION_REQUEST = 7301;

    public TurboNotify(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "TurboNotify";
    }

    @UsedByGodot
    public void schedule(int id, String title, String text, int seconds) {
        Activity a = getActivity();
        if (a == null) {
            return;
        }
        long at = System.currentTimeMillis() + Math.max(1, seconds) * 1000L;
        AlarmReceiver.save(a, id, title, text, at);
        AlarmReceiver.arm(a, id, at);
    }

    @UsedByGodot
    public void cancel(int id) {
        Activity a = getActivity();
        if (a != null) {
            AlarmReceiver.cancel(a, id);
        }
    }

    @UsedByGodot
    public boolean hasPermission() {
        Activity a = getActivity();
        if (a == null) {
            return false;
        }
        if (Build.VERSION.SDK_INT < 33) {
            return true;
        }
        return a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
    }

    @UsedByGodot
    public void askPermission() {
        Activity a = getActivity();
        if (a == null || hasPermission()) {
            return;
        }
        a.runOnUiThread(() -> a.requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, PERMISSION_REQUEST));
    }
}
