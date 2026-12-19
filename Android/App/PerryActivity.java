package dev.perry.app;

import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.WindowInsets;
import android.widget.FrameLayout;

import org.libsdl.app.SDLActivity;

/** Hosts SDL's window for Perry: libmain.so runs the loader on SDL's thread. */
public class PerryActivity extends SDLActivity {
    @Override
    protected String[] getLibraries() {
        return new String[] { "SDL3", "main" };
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        musicKit("attach", new Class<?>[] {android.app.Activity.class}, this);
        // The window is the whole screen, under a camera cutout too.
        getWindow().getAttributes().layoutInDisplayCutoutMode =
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        // The soft keyboard takes the bottom of the window: SDL's surface
        // shrinks above it, so the window's frame follows and its status bar
        // stays in view. Edge to edge windows (target SDK 35) are not resized
        // by the system for it.
        if (Build.VERSION.SDK_INT >= 30) {
            FrameLayout content = findViewById(android.R.id.content);
            content.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
                @Override
                public WindowInsets onApplyWindowInsets(View view, WindowInsets insets) {
                    int keyboard = insets.isVisible(WindowInsets.Type.ime())
                        ? insets.getInsets(WindowInsets.Type.ime()).bottom : 0;
                    view.setPadding(0, 0, 0, keyboard);
                    return insets;
                }
            });
        }
    }

    // MusicKit, when the app is built with Apple's SDK (Scripts/build-android-musickit.sh): its sign-in with
    // Apple Music answers through this activity. Without the SDK the class is missing and nothing happens.
    private static Object musicKit(String method, Class<?>[] types, Object... arguments) {
        try {
            return Class.forName("dev.perry.app.PerryMusicKit").getMethod(method, types).invoke(null, arguments);
        } catch (ClassNotFoundException e) {
            return null;
        } catch (Throwable e) {
            android.util.Log.w("PerryActivity", "MusicKit " + method + ": " + e);
            return null;
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        Object handled = musicKit("handleResult", new Class<?>[] {int.class, int.class, Intent.class}, requestCode, resultCode, data);
        if (handled != Boolean.TRUE) super.onActivityResult(requestCode, resultCode, data);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(requestCode, permissions, results);
        PerryBluetooth.onRequestPermissionsResult(requestCode, permissions, results);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        // The status and navigation bars are hidden; a swipe from an edge
        // shows them for a moment.
        if (hasFocus && Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                controller.hide(WindowInsets.Type.systemBars());
                controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        }
    }
}
