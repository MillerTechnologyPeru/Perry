package dev.perry.app;

import android.app.Activity;
import android.app.Application;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.SparseArray;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewParent;
import android.view.ViewTreeObserver;
import android.widget.FrameLayout;
import android.widget.RelativeLayout;

import org.libsdl.app.SDLActivity;

/**
 * Keeps android.view.View objects of Perry's native code in the activity's
 * layout, above SDL's surface, where Perry's AppKit has the views they
 * stand for (Sources/PerryAppKit/AndroidViewHost.swift).
 *
 * Perry's code runs on SDL's thread; every View call here runs on the UI
 * thread. Native code sends a view's place with update(), from any thread:
 * the last one sent for a view is applied, in a batch. Native code works
 * on a View in a closure it gives post(), which nativeRun() runs on the UI
 * thread, and gives the view with setView().
 *
 * A view is in a frame of its own, the size of the part of it that shows:
 * the frame clips it, and a touch outside the frame goes to SDL's surface,
 * which is below it in the layout.
 */
public final class PerryViewHost {
    /** nativeLifecycle's events. */
    private static final int PAUSED = 0, RESUMED = 1, DESTROYED = 2, CREATED = 3;

    private static final Handler ui = new Handler(Looper.getMainLooper());
    private static final Object lock = new Object();
    // Where each host's view is, from native code: guarded by lock.
    private static final SparseArray<State> states = new SparseArray<State>();
    private static boolean applyScheduled;

    // UI thread only from here.
    private static Activity activity;
    private static boolean started;
    private static final SparseArray<HostFrame> frames = new SparseArray<HostFrame>();

    private static native void nativeRun(long closure);
    private static native void nativeFocus(int id, boolean focused);
    private static native void nativeLifecycle(int event);

    private static final class State {
        int x, y, width, height, visibleX, visibleY, visibleWidth, visibleHeight;
        boolean visible;
        float alpha = 1;
    }

    /** A view's frame in the layout. */
    private static final class HostFrame extends FrameLayout {
        final int id;
        View view;
        int appliedX = Integer.MIN_VALUE, appliedY, appliedWidth, appliedHeight;

        HostFrame(Activity context, int id) {
            super(context);
            this.id = id;
            setClipChildren(true);
            setClipToPadding(true);
            setVisibility(View.GONE);
        }
    }

    private PerryViewHost() {}

    /** Starts the host with the activity; any thread, once. */
    public static void start(final Activity running) {
        ui.post(new Runnable() {
            @Override public void run() {
                if (started && activity == running) return;
                started = true;
                activity = running;
                running.getApplication().registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks() {
                    @Override public void onActivityPaused(Activity a) { if (a == activity) nativeLifecycle(PAUSED); }
                    @Override public void onActivityResumed(Activity a) { if (a == activity) nativeLifecycle(RESUMED); }
                    @Override public void onActivityDestroyed(Activity a) {
                        if (a != activity) return;
                        // The views belong to the activity that is going: native code makes new ones.
                        for (int i = 0; i < frames.size(); i++) detach(frames.valueAt(i));
                        frames.clear();
                        activity = null;
                        nativeLifecycle(DESTROYED);
                    }
                    @Override public void onActivityCreated(Activity a, Bundle state) {}
                    @Override public void onActivityStarted(Activity a) {
                        if (activity == null && a instanceof SDLActivity) {
                            activity = a;
                            nativeLifecycle(CREATED);
                        }
                    }
                    @Override public void onActivityStopped(Activity a) {}
                    @Override public void onActivitySaveInstanceState(Activity a, Bundle state) {}
                });
                ViewGroup layout = layout();
                if (layout != null) layout.getViewTreeObserver().addOnGlobalFocusChangeListener(focusListener);
            }
        });
    }

    private static final ViewTreeObserver.OnGlobalFocusChangeListener focusListener = new ViewTreeObserver.OnGlobalFocusChangeListener() {
        @Override public void onGlobalFocusChanged(View old, View now) {
            int gained = hostOf(now), lost = hostOf(old);
            if (gained >= 0) {
                nativeFocus(gained, true);
                showKeyboard(now, false);
            } else if (lost >= 0) {
                if (now != null && now.getClass().getName().equals("org.libsdl.app.SDLDummyEdit")) {
                    // SDL's text input took the focus as the native view got it: the user's touch was on the native view.
                    showKeyboard(old, true);
                } else {
                    nativeFocus(lost, false);
                }
            }
        }
    };

    /** Asks for the keyboard for a text field, a moment later, as Perry's text input ends and hides it; takes the focus first if asked. */
    private static void showKeyboard(final View field, final boolean takeFocus) {
        if (field == null || !field.onCheckIsTextEditor()) return;
        ui.postDelayed(new Runnable() {
            @Override public void run() {
                if (takeFocus && !field.hasFocus()) field.requestFocus();
                if (!field.hasFocus()) return;
                android.view.inputmethod.InputMethodManager manager = (android.view.inputmethod.InputMethodManager)
                    field.getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
                manager.showSoftInput(field, 0);
            }
        }, 250);
    }

    /** The id of the host a view is in, or -1. */
    private static int hostOf(View view) {
        while (view != null) {
            if (view instanceof HostFrame) return ((HostFrame) view).id;
            ViewParent parent = view.getParent();
            view = parent instanceof View ? (View) parent : null;
        }
        return -1;
    }

    private static ViewGroup layout() {
        View content = SDLActivity.getContentView();
        return content instanceof ViewGroup ? (ViewGroup) content : null;
    }

    /** Runs nativeRun(closure) on the UI thread. Any thread. */
    public static void post(final long closure) {
        ui.post(new Runnable() {
            @Override public void run() { nativeRun(closure); }
        });
    }

    /**
     * Puts a view in a host's frame, or takes it out with null. UI thread,
     * from native code's closure. The view must not have a parent.
     */
    public static void setView(int id, View view) {
        HostFrame frame = frames.get(id);
        if (frame == null) {
            if (view == null || activity == null) return;
            frame = new HostFrame(activity, id);
            frames.put(id, frame);
        }
        if (frame.view != null) frame.removeView(frame.view);
        frame.view = view;
        if (view == null) {
            detach(frame);
            frames.remove(id);
            return;
        }
        ViewParent parent = view.getParent();
        if (parent instanceof ViewGroup) ((ViewGroup) parent).removeView(view);
        frame.addView(view, new FrameLayout.LayoutParams(0, 0, Gravity.TOP | Gravity.LEFT));
        ViewGroup layout = layout();
        if (layout != null && frame.getParent() == null) layout.addView(frame, new RelativeLayout.LayoutParams(0, 0));
        frame.appliedX = Integer.MIN_VALUE;
        apply(frame);
    }

    /** The view in a host's frame, or null. UI thread. */
    public static View getView(int id) {
        HostFrame frame = frames.get(id);
        return frame == null ? null : frame.view;
    }

    /** Where a host's view is, in pixels from the layout's top left. Any thread. */
    public static void update(int id, int x, int y, int width, int height, int visibleX, int visibleY,
                              int visibleWidth, int visibleHeight, int visible, float alpha) {
        synchronized (lock) {
            State state = states.get(id);
            if (state == null) {
                state = new State();
                states.put(id, state);
            }
            state.x = x; state.y = y; state.width = width; state.height = height;
            state.visibleX = visibleX; state.visibleY = visibleY;
            state.visibleWidth = visibleWidth; state.visibleHeight = visibleHeight;
            state.visible = visible != 0;
            state.alpha = alpha;
            if (applyScheduled) return;
            applyScheduled = true;
        }
        ui.post(new Runnable() {
            @Override public void run() {
                synchronized (lock) { applyScheduled = false; }
                for (int i = 0; i < frames.size(); i++) apply(frames.valueAt(i));
            }
        });
    }

    /** Takes a host's view out of the layout and forgets where it was. Any thread. */
    public static void remove(final int id) {
        synchronized (lock) { states.remove(id); }
        ui.post(new Runnable() {
            @Override public void run() { setView(id, null); }
        });
    }

    /** Gives the keyboard focus back to SDL's surface. Any thread. */
    public static void reclaimFocus() {
        ui.post(new Runnable() {
            @Override public void run() {
                ViewGroup layout = layout();
                if (layout == null || hostOf(layout.findFocus()) < 0) return;
                layout.findFocus().clearFocus();
                for (int i = 0; i < layout.getChildCount(); i++) {
                    View child = layout.getChildAt(i);
                    if (!(child instanceof HostFrame) && child.isFocusable()) {
                        child.requestFocus();
                        break;
                    }
                }
            }
        });
    }

    private static void detach(HostFrame frame) {
        ViewParent parent = frame.getParent();
        if (parent instanceof ViewGroup) ((ViewGroup) parent).removeView(frame);
        if (frame.view != null) frame.removeView(frame.view);
    }

    private static void apply(HostFrame frame) {
        State state;
        synchronized (lock) {
            State shared = states.get(frame.id);
            if (shared == null) return;
            state = new State();
            state.x = shared.x; state.y = shared.y; state.width = shared.width; state.height = shared.height;
            state.visibleX = shared.visibleX; state.visibleY = shared.visibleY;
            state.visibleWidth = shared.visibleWidth; state.visibleHeight = shared.visibleHeight;
            state.visible = shared.visible;
            state.alpha = shared.alpha;
        }
        boolean shown = state.visible && state.visibleWidth > 0 && state.visibleHeight > 0 && state.alpha > 0;
        if (!shown) {
            if (frame.getVisibility() != View.GONE) frame.setVisibility(View.GONE);
            return;
        }
        // The frame is what shows of the view; the view is placed in it, and the frame clips it.
        if (frame.appliedX != state.visibleX || frame.appliedY != state.visibleY
            || frame.appliedWidth != state.visibleWidth || frame.appliedHeight != state.visibleHeight
            || frame.view.getLayoutParams().width != state.width || frame.view.getLayoutParams().height != state.height
            || ((FrameLayout.LayoutParams) frame.view.getLayoutParams()).leftMargin != state.x - state.visibleX
            || ((FrameLayout.LayoutParams) frame.view.getLayoutParams()).topMargin != state.y - state.visibleY) {
            frame.appliedX = state.visibleX; frame.appliedY = state.visibleY;
            frame.appliedWidth = state.visibleWidth; frame.appliedHeight = state.visibleHeight;
            FrameLayout.LayoutParams inner = (FrameLayout.LayoutParams) frame.view.getLayoutParams();
            inner.width = state.width;
            inner.height = state.height;
            inner.leftMargin = state.x - state.visibleX;
            inner.topMargin = state.y - state.visibleY;
            frame.view.setLayoutParams(inner);
            RelativeLayout.LayoutParams outer = new RelativeLayout.LayoutParams(state.visibleWidth, state.visibleHeight);
            outer.leftMargin = state.visibleX;
            outer.topMargin = state.visibleY;
            frame.setLayoutParams(outer);
        }
        if (frame.getAlpha() != state.alpha) frame.setAlpha(state.alpha);
        if (frame.getVisibility() != View.VISIBLE) frame.setVisibility(View.VISIBLE);
    }
}
