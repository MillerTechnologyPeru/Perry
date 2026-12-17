package dev.perry.app;

import android.os.Build;
import android.os.Bundle;
import android.view.View;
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
}
