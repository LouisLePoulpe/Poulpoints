package fr.poulapp.commun;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

/**
 * Installs an app of the family from its published file: downloaded, checked,
 * then handed to Android, which asks the person. Changed only in
 * ~/dev/PoulApp/android, then copied (only the package line differs).
 */
final class PoulInstaller {
    /** Nothing is downloaded from anywhere else. */
    private static final String SOURCE = "https://github.com/LouisLePoulpe/";
    /** The computer of the trials, for the separate trial copies only. */
    private static final String TRIAL_SOURCE = "http://127.0.0.1:";

    /** SHA-256 of the certificates that sign the apps. Public information. */
    private static final String[] CERTIFICATES = {
        "80facaddac1351694b1e8ecff53d734eab1f9a1114d22c7bdeca9b1e6f06448e",
        "1b165da1ef3b21bda27f09fe5c5a2ec00b1bba46bec4f6d8276ed48728fad922",
        "90de77778ee013f9a66c8fa9a64dda1b9a5c7b25e8c779b997a46fe1385d2857",
    };

    /** Called on the main thread. */
    interface Follow {
        /** From 0 to 1; 1 when Android has the file and asks the person. */
        void progress(double done);

        /** Null once installed, otherwise network, damaged, refused, blocked, incompatible or failed. */
        void end(String problem);
    }

    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    /** The latest request: an older one stops telling anything. */
    private static int latest;

    private PoulInstaller() {}

    /** Asking again while Android waits for an answer starts over. */
    static void install(Activity activity, String url, String name, String sha256, long size, Follow follow) {
        int request = ++latest;
        Context context = activity.getApplicationContext();
        File folder = new File(context.getCacheDir(), "poulapp"), file = new File(folder, name + "-" + request + ".apk");
        Follow current = new Follow() {
            @Override public void progress(double done) { MAIN.post(() -> { if (request == latest) follow.progress(done); }); }
            @Override public void end(String problem) {
                file.delete();
                MAIN.post(() -> { if (request == latest) { latest++; follow.end(problem); } });
            }
        };
        new Thread(() -> {
            try {
                if (!from(context, url)) throw new Refusal("damaged");
                folder.mkdirs();
                // What an interrupted download left.
                File[] old = folder.listFiles();
                if (old != null) for (File f : old) f.delete();
                try {
                    download(url, file, sha256, size, current);
                } catch (IOException e) {
                    throw new Refusal("network");
                }
                if (!ours(context, file, name)) throw new Refusal("damaged");
                hand(activity, file, name, current);
            } catch (Refusal e) {
                current.end(e.getMessage());
            } catch (Exception e) {
                current.end("failed");
            }
        }).start();
    }

    /** Whether the person lets this app install others. Android asks for it the first time. */
    private static boolean allowed(Context context) {
        return Build.VERSION.SDK_INT < 26 || context.getPackageManager().canRequestPackageInstalls();
    }

    private static final class Refusal extends Exception {
        Refusal(String problem) { super(problem); }
    }

    private static boolean from(Context context, String url) {
        return url.startsWith(SOURCE) || context.getPackageName().endsWith(".essai") && url.startsWith(TRIAL_SOURCE);
    }

    private static void download(String url, File file, String sha256, long size, Follow follow) throws IOException, Refusal {
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(20000);
        connection.setReadTimeout(30000);
        try {
            if (connection.getResponseCode() != 200) throw new IOException();
            MessageDigest digest = digest();
            long read = 0, told = 0;
            try (InputStream in = connection.getInputStream(); OutputStream out = new FileOutputStream(file)) {
                byte[] part = new byte[1 << 16];
                for (int n; (n = in.read(part)) > 0;) {
                    read += n;
                    if (read > size) throw new Refusal("damaged");
                    digest.update(part, 0, n);
                    out.write(part, 0, n);
                    if ((read - told) * 100 >= size) {
                        told = read;
                        follow.progress(.99 * read / size);
                    }
                }
            }
            if (read < size) throw new IOException();
            if (!hex(digest.digest()).equalsIgnoreCase(sha256)) throw new Refusal("damaged");
        } finally {
            connection.disconnect();
        }
    }

    /** The right app, signed by the family. Android also compares it with the installed one. */
    @SuppressWarnings("deprecation")
    private static boolean ours(Context context, File file, String name) {
        boolean recent = Build.VERSION.SDK_INT >= 28;
        PackageInfo info = context.getPackageManager().getPackageArchiveInfo(
            file.getPath(), recent ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES);
        if (info == null || !name.equals(info.packageName)) return false;
        Signature[] signers = !recent ? info.signatures : info.signingInfo == null ? null : info.signingInfo.getApkContentsSigners();
        if (signers == null || signers.length != 1) return false;
        String signer = hex(digest().digest(signers[0].toByteArray()));
        for (String certificate : CERTIFICATES) if (certificate.equals(signer)) return true;
        return false;
    }

    private static void hand(Activity activity, File file, String name, Follow follow) throws IOException {
        Context context = activity.getApplicationContext();
        boolean allowed = allowed(context);
        PackageInstaller installer = context.getPackageManager().getPackageInstaller();
        for (PackageInstaller.SessionInfo mine : installer.getMySessions()) {
            try {
                installer.abandonSession(mine.getSessionId());
            } catch (RuntimeException e) {
                // Ended in the meantime.
            }
        }
        PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        params.setAppPackageName(name);
        params.setSize(file.length());
        int id = installer.createSession(params);
        String action = context.getPackageName() + ".INSTALLED." + id;
        BroadcastReceiver answers = new BroadcastReceiver() {
            @SuppressWarnings("deprecation")
            @Override public void onReceive(Context c, Intent answer) {
                int status = answer.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
                if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                    follow.progress(1);
                    activity.startActivity((Intent) answer.getParcelableExtra(Intent.EXTRA_INTENT));
                    return;
                }
                context.unregisterReceiver(this);
                // Coming back from the settings where it was just allowed counts
                // as a refusal for Android: the same file is handed again.
                if (status == PackageInstaller.STATUS_FAILURE_ABORTED && !allowed && allowed(context)) {
                    new Thread(() -> {
                        try {
                            hand(activity, file, name, follow);
                        } catch (Exception e) {
                            follow.end("failed");
                        }
                    }).start();
                    return;
                }
                // Play Protect and the like say « aborted » too, as if the person had.
                String why = answer.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);
                boolean blocked = status == PackageInstaller.STATUS_FAILURE_BLOCKED
                    || status == PackageInstaller.STATUS_FAILURE_ABORTED && why != null && why.contains("VERIFICATION");
                follow.end(status == PackageInstaller.STATUS_SUCCESS ? null
                    : blocked ? "blocked"
                    : status == PackageInstaller.STATUS_FAILURE_ABORTED ? "refused"
                    : status == PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ? "incompatible" : "failed");
            }
        };
        IntentFilter filter = new IntentFilter(action);
        if (Build.VERSION.SDK_INT >= 33) context.registerReceiver(answers, filter, Context.RECEIVER_NOT_EXPORTED);
        else context.registerReceiver(answers, filter);
        try (PackageInstaller.Session session = installer.openSession(id)) {
            try (InputStream in = new FileInputStream(file); OutputStream out = session.openWrite("base.apk", 0, file.length())) {
                byte[] part = new byte[1 << 16];
                for (int n; (n = in.read(part)) > 0;) out.write(part, 0, n);
                session.fsync(out);
            }
            // Android writes its answer in this intent, which only this app can receive.
            int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
            session.commit(PendingIntent.getBroadcast(context, id, new Intent(action).setPackage(context.getPackageName()), flags).getIntentSender());
        }
    }

    private static MessageDigest digest() {
        try {
            return MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private static String hex(byte[] bytes) {
        StringBuilder text = new StringBuilder();
        for (byte b : bytes) text.append(String.format("%02x", b));
        return text.toString();
    }
}
