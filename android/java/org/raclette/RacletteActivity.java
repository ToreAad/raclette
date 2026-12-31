package org.raclette;

import android.content.ActivityNotFoundException;
import android.content.BroadcastReceiver;
import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.res.AssetManager;
import android.database.Cursor;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.util.Log;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

import org.libsdl.app.SDLActivity;
import org.libsdl.app.SDLSurface;

/** SDL's activity, with what a Lisp program needs besides: its files, and its name. */
public class RacletteActivity extends SDLActivity {
    private BroadcastReceiver receiver;

    private static final int CHOOSE_FILE = 0x7ac1; // SDL counts its own requests from 0

    private static native void evaluate(byte[] lisp);

    @Override
    protected String[] getLibraries() { return new String[] { "SDL3", "main" }; }

    private File programDirectory() { return new File(getFilesDir(), "program"); }

    @Override
    protected String[] getArguments() {
        File data = new File(getFilesDir(), "data");
        data.mkdirs();
        String[] usual = { mainFunction(), programDirectory().getPath(), data.getPath() + "/" };
        if (!debuggable()) return usual;
        // The port for SLY, which only a program made to be debugged listens on: see android/serve.lisp.
        // Another can be given when it is started: adb shell am start -n ... --ei slynk 4006
        String port = String.valueOf(getIntent().getIntExtra("slynk", 4005));
        return new String[] { usual[0], usual[1], usual[2], port };
    }

    private boolean debuggable() { return (getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0; }

    private String mainFunction() {
        try {
            return getPackageManager().getApplicationInfo(getPackageName(), PackageManager.GET_META_DATA)
                .metaData.getString("org.raclette.main");
        } catch (PackageManager.NameNotFoundException e) {
            throw new IllegalStateException(e);
        }
    }

    @Override
    protected void onCreate(Bundle state) {
        try {
            unpack();
        } catch (IOException e) {
            throw new IllegalStateException("The files of the program could not be unpacked", e);
        }
        super.onCreate(state);
        if (debuggable()) listen();
    }

    @Override
    protected void onDestroy() {
        if (receiver != null) unregisterReceiver(receiver);
        super.onDestroy();
        // Lisp cannot begin twice in one process.
        System.exit(0);
    }

    /** Lisp opens files by their names, which those in an APK do not have, so they are copied out of it once. */
    private void unpack() throws IOException {
        File stamp = new File(getFilesDir(), "unpacked");
        String now;
        try {
            now = String.valueOf(getPackageManager().getPackageInfo(getPackageName(), 0).lastUpdateTime);
        } catch (PackageManager.NameNotFoundException e) {
            throw new IllegalStateException(e);
        }
        if (stamp.exists() && now.equals(read(stamp))) return;
        stamp.delete();
        delete(programDirectory());
        copy(getAssets(), "program", programDirectory());
        try (OutputStream out = new FileOutputStream(stamp)) { out.write(now.getBytes(StandardCharsets.UTF_8)); }
    }

    private static String read(File file) throws IOException {
        byte[] octets = new byte[(int) file.length()];
        try (java.io.DataInputStream in = new java.io.DataInputStream(new java.io.FileInputStream(file))) { in.readFully(octets); }
        return new String(octets, StandardCharsets.UTF_8);
    }

    private static void delete(File file) {
        File[] inside = file.listFiles();
        if (inside != null) for (File each : inside) delete(each);
        file.delete();
    }

    private static void copy(AssetManager assets, String from, File to) throws IOException {
        String[] names = assets.list(from);
        if (names.length > 0) {
            to.mkdirs();
            for (String name : names) copy(assets, from + "/" + name, new File(to, name));
        } else {
            try (InputStream in = assets.open(from)) { copy(in, to); }
        }
    }

    private static void copy(InputStream in, File to) throws IOException {
        try (OutputStream out = new FileOutputStream(to)) {
            byte[] buffer = new byte[65536];
            for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
        }
    }

    /** Called from raclette.c: let the user send a copy of the file at PATH to another program. */
    public void shareFile(byte[] path, byte[] type, byte[] title) {
        File file = new File(text(path));
        File copy = new File(SharedFiles.directory(this), file.getName());
        try {
            copy.getParentFile().mkdirs();
            // The other program may take its time, so those shared before stay for a day.
            File[] before = copy.getParentFile().listFiles();
            if (before != null)
                for (File each : before)
                    if (each.lastModified() < System.currentTimeMillis() - 24 * 60 * 60 * 1000L) each.delete();
            try (InputStream in = new FileInputStream(file)) { copy(in, copy); }
        } catch (IOException e) {
            throw new IllegalStateException("The file could not be shared: " + file, e);
        }
        Uri address = SharedFiles.address(this, copy);
        Intent send = new Intent(Intent.ACTION_SEND).setType(text(type)).putExtra(Intent.EXTRA_STREAM, address)
            .putExtra(Intent.EXTRA_SUBJECT, file.getName()).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        send.setClipData(ClipData.newRawUri(file.getName(), address)); // what the permission goes by
        String heading = text(title);
        runOnUiThread(() -> startActivity(Intent.createChooser(send, heading.isEmpty() ? null : heading)));
    }

    /** Called from raclette.c: let the user choose a file, anywhere Android has files. See onActivityResult. */
    public void chooseFile() {
        Intent open = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
        runOnUiThread(() -> {
            try {
                startActivityForResult(open, CHOOSE_FILE);
            } catch (ActivityNotFoundException e) {
                Log.w("raclette", "This Android has nothing to choose a file with", e);
            }
        });
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        Uri uri = request == CHOOSE_FILE && result == RESULT_OK && data != null ? data.getData() : null;
        // It may have to be fetched from the net first, so the screen does not wait for it.
        if (uri != null) new Thread(() -> onNativeDropFile(fetch(uri).getPath()), "raclette file").start();
    }

    /** A copy of what is at URI, with its name, for Lisp opens files by theirs. There is none if it cannot be read. */
    private File fetch(Uri uri) {
        File directory = new File(getCacheDir(), "chosen");
        delete(directory);
        directory.mkdirs();
        File file = new File(directory, "file");
        try {
            file = new File(directory, nameOf(uri));
            try (InputStream in = getContentResolver().openInputStream(uri)) {
                if (in == null) throw new IOException("Nothing there");
                copy(in, file);
            }
        } catch (IOException | RuntimeException e) { // the program that has the file can throw anything
            Log.w("raclette", "The file could not be read: " + uri, e);
            file.delete();
        }
        return file;
    }

    /** The name that the program that has it gives the file at URI, without what would lead out of a directory. */
    private String nameOf(Uri uri) {
        String name = null;
        try (Cursor answer = getContentResolver().query(uri, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null)) {
            if (answer != null && answer.moveToFirst()) name = answer.getString(0);
        }
        name = name == null ? "" : name.replaceAll("[/\\\\\\p{Cntrl}]", "-").replaceAll("^\\.+", "");
        return name.isEmpty() ? "file" : name.length() > 80 ? name.substring(name.length() - 80) : name;
    }

    private static String text(byte[] octets) { return new String(octets, StandardCharsets.UTF_8); }

    /** Evaluate what "just android-evaluate" sends. Only for a program that is being developed. */
    private void listen() {
        receiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                String lisp = intent.getStringExtra("lisp");
                if (lisp != null) evaluate(lisp.getBytes(StandardCharsets.UTF_8));
            }
        };
        IntentFilter filter = new IntentFilter("org.raclette.EVALUATE");
        // Only the shell of adb has the permission DUMP, and no other program on the telephone.
        if (Build.VERSION.SDK_INT >= 33)
            registerReceiver(receiver, filter, android.Manifest.permission.DUMP, null, Context.RECEIVER_EXPORTED);
        else
            registerReceiver(receiver, filter, android.Manifest.permission.DUMP, null);
    }

    /** Called from raclette.c: whether the ground is light, so that the clock and the battery must be dark. */
    @SuppressWarnings("deprecation")
    public void showGroundIsLight(boolean light) {
        runOnUiThread(() -> {
            View view = getWindow().getDecorView();
            int dark = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            if (Build.VERSION.SDK_INT >= 30) {
                int bars = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                getWindow().getInsetsController().setSystemBarsAppearance(light ? bars : 0, bars);
            } else {
                int flags = view.getSystemUiVisibility();
                view.setSystemUiVisibility(light ? flags | dark : flags & ~dark);
            }
        });
    }

    @Override
    protected SDLSurface createSDLSurface(Context context) { return new Surface(context); }

    /** SDL keeps clear of where gestures begin too, which is far into the screen on both sides. Bars and cameras are enough. */
    private static class Surface extends SDLSurface {
        Surface(Context context) {
            super(context);
            // Else Android lays a pale veil over the whole program once a key is pressed.
            if (Build.VERSION.SDK_INT >= 26) setDefaultFocusHighlightEnabled(false);
        }

        @Override
        public WindowInsets onApplyWindowInsets(View view, WindowInsets insets) {
            WindowInsets result = super.onApplyWindowInsets(view, insets);
            if (Build.VERSION.SDK_INT >= 30) {
                Insets clear = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                SDLActivity.onNativeInsetsChanged(clear.left, clear.right, clear.top, clear.bottom);
            }
            return result;
        }
    }
}
