package dev.perry.app;

import org.libsdl.app.SDLActivity;

/** Hosts SDL's window for Perry: libmain.so runs the loader on SDL's thread. */
public class PerryActivity extends SDLActivity {
    @Override
    protected String[] getLibraries() {
        return new String[] { "SDL3", "main" };
    }
}
