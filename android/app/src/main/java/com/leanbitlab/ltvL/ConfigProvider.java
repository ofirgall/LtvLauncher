package com.leanbitlab.ltvL;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

/**
 * Configuration over ADB. The manifest restricts it to holders of android.permission.DUMP.
 *   content read  --uri content://com.leanbitlab.ltvL.config        print the configuration
 *   content write --uri content://com.leanbitlab.ltvL.config        send a new one on stdin
 *   content call  --uri content://com.leanbitlab.ltvL.config --method load    apply it
 * The work is done in Dart, so the launcher has to be running.
 */
public class ConfigProvider extends ContentProvider {
    private static final String CHANNEL = "me.efesser.flauncher/config";
    private static final long TIMEOUT_SECONDS = 20;
    private static final Handler sMainHandler = new Handler(Looper.getMainLooper());
    private static volatile FlutterEngine sEngine;

    static void attach(FlutterEngine engine) {
        sEngine = engine;
    }

    static void detach(FlutterEngine engine) {
        if (sEngine == engine) {
            sEngine = null;
        }
    }

    /** Calls Dart and waits. Runs on a binder thread, never on the main one. */
    private static Object callDart(String method, Object argument) throws IOException {
        FlutterEngine engine = sEngine;
        if (engine == null) {
            throw new IOException("launcher not running");
        }
        CompletableFuture<Object> reply = new CompletableFuture<>();
        sMainHandler.post(() -> new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .invokeMethod(method, argument, new MethodChannel.Result() {
                    @Override
                    public void success(Object result) {
                        reply.complete(result);
                    }

                    @Override
                    public void error(String code, String message, Object details) {
                        reply.completeExceptionally(new IOException(message));
                    }

                    @Override
                    public void notImplemented() {
                        reply.completeExceptionally(new IOException("launcher not running"));
                    }
                }));
        try {
            return reply.get(TIMEOUT_SECONDS, TimeUnit.SECONDS);
        } catch (Exception e) {
            Throwable cause = e.getCause() != null ? e.getCause() : e;
            throw new IOException(cause.getMessage() != null ? cause.getMessage() : cause.toString());
        }
    }

    private File incoming() {
        return new File(getContext().getCacheDir(), "adb_config.json");
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (mode.contains("w")) {
            return ParcelFileDescriptor.open(incoming(), ParcelFileDescriptor.parseMode("wt"));
        }
        final byte[] json;
        try {
            json = ((String) callDart("read", null)).getBytes(StandardCharsets.UTF_8);
        } catch (IOException e) {
            throw new FileNotFoundException(e.getMessage());
        }
        return openPipeHelper(uri, "application/json", null, json, (output, u, type, options, data) -> {
            try (OutputStream stream = new FileOutputStream(output.getFileDescriptor())) {
                stream.write(data);
            } catch (IOException ignored) {
                // The reader went away.
            }
        });
    }

    @Override
    public Bundle call(String method, String arg, Bundle extras) {
        // call() isn't covered by the manifest's permission, unlike the other entry points.
        getContext().enforceCallingPermission(android.Manifest.permission.DUMP, null);
        Bundle result = new Bundle();
        if (!"load".equals(method)) {
            result.putString("error", "unknown method " + method);
            return result;
        }
        File file = incoming();
        try {
            callDart("load", file.getPath());
            result.putBoolean("loaded", true);
        } catch (IOException e) {
            result.putString("error", e.getMessage());
        } finally {
            file.delete();
        }
        return result;
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri uri) {
        return "application/json";
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] args, String sortOrder) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri uri, String selection, String[] args) {
        return 0;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] args) {
        return 0;
    }
}
