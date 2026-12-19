package dev.perry.app;

import android.content.Context;
import android.util.Log;
import androidx.javascriptengine.JavaScriptConsoleCallback;
import androidx.javascriptengine.JavaScriptIsolate;
import androidx.javascriptengine.JavaScriptSandbox;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

/**
 * The Java half of Perry's JavaScriptCore on Android: a blocking, byte-array facade over Jetpack's
 * androidx.javascriptengine (a V8 isolate in a WebView sandbox process), which Perry's native provider
 * (Sources/PerryJavaScriptCore, through Sources/CPerryJavaScriptEngine) calls over JNI. It has no logic
 * of its own: the provider evaluates scripts of its own in an isolate and reads the strings they return.
 * Every method may block, so none belongs on the UI thread.
 */
public final class PerryJavaScript {
    private static final String TAG = "PerryJS";
    private static final Executor CONSOLE = Executors.newSingleThreadExecutor();
    private static final Map<Integer, JavaScriptIsolate> isolates = new HashMap<>();
    private static JavaScriptSandbox sandbox;
    private static int next = 1;

    private PerryJavaScript() {}

    /** Connects to the WebView's JavaScript sandbox. Returns "" on success, or why it is unavailable. */
    public static synchronized String start(Context context) {
        if (sandbox != null) return "";
        try {
            if (!JavaScriptSandbox.isSupported()) return "this device's WebView has no JavaScript sandbox";
            sandbox = JavaScriptSandbox.createConnectedInstanceAsync(context.getApplicationContext()).get(30, TimeUnit.SECONDS);
            return "";
        } catch (Throwable error) {
            Log.e(TAG, "no JavaScript sandbox", error);
            return String.valueOf(error);
        }
    }

    /** A new isolate: its own heap and globals. Returns its id, or -1. */
    public static synchronized int create() {
        if (sandbox == null) return -1;
        try {
            final JavaScriptIsolate isolate = sandbox.createIsolate();
            if (sandbox.isFeatureSupported(JavaScriptSandbox.JS_FEATURE_CONSOLE_MESSAGING)) {
                isolate.setConsoleCallback(CONSOLE, new JavaScriptConsoleCallback() {
                    @Override public void onConsoleMessage(JavaScriptConsoleCallback.ConsoleMessage message) {
                        Log.i(TAG, message.getMessage());
                    }
                });
            }
            int id = next++;
            isolates.put(id, isolate);
            return id;
        } catch (Throwable error) {
            Log.e(TAG, "cannot create an isolate", error);
            return -1;
        }
    }

    /**
     * Evaluates a script (UTF-8) and returns the string it evaluates to (UTF-8). A script that fails, or an
     * isolate that is gone, gives byte 1 and the reason.
     */
    public static byte[] evaluate(int id, byte[] source) {
        JavaScriptIsolate isolate;
        synchronized (PerryJavaScript.class) { isolate = isolates.get(id); }
        if (isolate == null) return failure("no such isolate");
        try {
            String result = isolate.evaluateJavaScriptAsync(new String(source, StandardCharsets.UTF_8)).get();
            return result.getBytes(StandardCharsets.UTF_8);
        } catch (Throwable error) {
            Throwable cause = error.getCause() != null ? error.getCause() : error;
            return failure(cause.getClass().getSimpleName() + ": " + cause.getMessage());
        }
    }

    public static synchronized void close(int id) {
        JavaScriptIsolate isolate = isolates.remove(id);
        if (isolate != null) isolate.close();
    }

    /** Whether the sandbox has a feature, by its JS_FEATURE_ name's value. */
    public static synchronized boolean supports(String feature) {
        return sandbox != null && sandbox.isFeatureSupported(feature);
    }

    private static byte[] failure(String reason) {
        byte[] text = reason.getBytes(StandardCharsets.UTF_8);
        byte[] result = new byte[text.length + 1];
        result[0] = 1;
        System.arraycopy(text, 0, result, 1, text.length);
        return result;
    }
}
