package dev.fallstar.storage;

import android.app.Activity;
import android.app.Fragment;
import android.content.ContentResolver;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.provider.DocumentsContract;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** One local document operation. Never turn a URI, name or file content into a save path. */
public final class SaveDocuments extends Fragment {
    private static final int PICK = 17;
    private static final int MAX_BYTES = 16 * 1024 * 1024;
    private static final String TAG = "standalone-document";
    private File root;
    private String request;
    private boolean writing;
    private volatile boolean stopped;
    private boolean handled;

    public static void open(Activity activity) {
        activity.runOnUiThread(() -> {
            if (activity.isFinishing() || activity.isDestroyed()) return;
            if (activity.getFragmentManager().findFragmentByTag(TAG) != null) return;
            activity.getFragmentManager().beginTransaction().add(new SaveDocuments(), TAG).commitAllowingStateLoss();
        });
    }

    private File path(String name) { return new File(root, "save-file." + name); }

    private String marker() throws IOException {
        try (FileInputStream f = new FileInputStream(path("request"))) {
            byte[] bytes = new byte[96];
            int length = f.read(bytes);
            if (length <= 0 || length == bytes.length) throw new IOException();
            return new String(bytes, 0, length, StandardCharsets.US_ASCII);
        }
    }

    private boolean current() {
        try { return !stopped && request != null && request.equals(marker()); }
        catch (IOException e) { return false; }
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        try {
            File files = getActivity().getExternalFilesDir(null);
            if (files == null) throw new IOException();
            root = new File(files, "StarfallStandalone");
            request = marker();
            if (!request.matches("[0-9]{9,12}-[0-9]{1,10}-(read|write)-[0-9]{1,19}")) throw new IOException();
            String[] parts = request.split("-");
            writing = "write".equals(parts[2]);
            if (saved != null) { finish("cancel"); return; }
            Intent picker = new Intent(writing ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT);
            picker.setType(writing ? "application/json" : "*/*");
            picker.addCategory(Intent.CATEGORY_OPENABLE);
            picker.putExtra(Intent.EXTRA_LOCAL_ONLY, true);
            // Some emulator Downloads providers grant a URI but reject every
            // output mode. Start on local storage; the player can still browse.
            if (android.os.Build.VERSION.SDK_INT >= 26) {
                Uri local = DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:Documents");
                picker.putExtra(DocumentsContract.EXTRA_INITIAL_URI, local);
            }
            if (writing) {
                String date = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.ROOT).format(new Date());
                picker.putExtra(Intent.EXTRA_TITLE, "Starfall-" + parts[3] + "-" + date + ".json");
            }
            startActivityForResult(picker, PICK);
        } catch (Exception failure) {
            finish("error");
        }
    }

    @Override public void onActivityResult(int id, int result, Intent data) {
        if (id != PICK || handled) return;
        handled = true;
        if (result != Activity.RESULT_OK) { finish("cancel"); return; }
        Uri uri = data == null ? null : data.getData();
        if (uri == null || !ContentResolver.SCHEME_CONTENT.equals(uri.getScheme())) { finish("error"); return; }
        ContentResolver resolver = getActivity().getContentResolver();
        new Thread(() -> transfer(resolver, uri), "standalone-document").start();
    }

    private static final class TooLarge extends IOException {}
    private void copy(InputStream in, OutputStream out) throws IOException {
        if (in == null || out == null) throw new IOException();
        byte[] block = new byte[32768];
        int size = 0;
        for (int n; (n = in.read(block)) != -1; ) {
            if (n <= 0 || stopped) throw new IOException();
            size += n;
            if (size > MAX_BYTES) throw new TooLarge();
            out.write(block, 0, n);
        }
        out.flush();
    }

    private void transfer(ContentResolver resolver, Uri uri) {
        File stage = path(request + ".part");
        String status;
        try {
            if (!current()) throw new IOException();
            if (writing) {
                try (InputStream in = new FileInputStream(path("output"));
                     OutputStream out = resolver.openOutputStream(uri, "wt")) {
                    copy(in, out);
                }
                status = "saved";
            } else {
                try (InputStream in = resolver.openInputStream(uri);
                     FileOutputStream out = new FileOutputStream(stage)) {
                    copy(in, out);
                    out.getFD().sync();
                }
                if (!current() || !stage.renameTo(path("input"))) throw new IOException();
                status = "loaded";
            }
        } catch (TooLarge e) { status = "large"; }
        catch (SecurityException e) { status = "denied"; }
        catch (Exception e) { status = "error"; }
        finally { stage.delete(); }
        finish(status);
    }

    private void finish(String status) {
        if (current()) {
            File temp = path("status.tmp");
            try {
                try (FileOutputStream f = new FileOutputStream(temp)) {
                    f.write((request + " " + status).getBytes(StandardCharsets.US_ASCII));
                    f.getFD().sync();
                }
                if (!current() || !temp.renameTo(path("result"))) temp.delete();
            } catch (IOException e) { temp.delete(); }
        }
        Activity activity = getActivity();
        if (activity != null) activity.runOnUiThread(() -> {
            if (isAdded()) getFragmentManager().beginTransaction().remove(this).commitAllowingStateLoss();
        });
    }
    @Override public void onDestroy() { stopped = true; super.onDestroy(); }
}
