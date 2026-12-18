package dev.perry.app;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import com.apple.android.sdk.authentication.AuthenticationFactory;
import com.apple.android.sdk.authentication.AuthenticationManager;
import com.apple.android.sdk.authentication.TokenError;
import com.apple.android.sdk.authentication.TokenProvider;
import com.apple.android.sdk.authentication.TokenResult;
import com.apple.android.music.playback.controller.MediaPlayerController;
import com.apple.android.music.playback.controller.MediaPlayerControllerFactory;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;

/**
 * MusicKit on Android, for Perry's MusicKit: the sign-in with Apple Music and the tokens it gives, kept for
 * the SDK's player. Built only with the MusicKit for Android SDK (Scripts/build-android-musickit.sh); the
 * Swift side (libPerryMusicKit.so) reads the state here and plays through the SDK's classes by their Swift
 * bindings. PerryActivity attaches the activity and passes its results on, by reflection.
 *
 * The developer token (a JWT signed with the app's MusicKit key) is PERRY_MUSICKIT_DEVELOPER_TOKEN in the
 * environment, else the first line of the file musickit-developer-token in the app's files directory. The user's
 * is a Music User Token, which the SDK's own sign-in gives (it needs AndroidX AppCompat, which the app must
 * carry) or the app is given, as "Providing an Already-Obtained MUT" in the SDK's guide has it: PERRY_MUSICKIT_USER_TOKEN,
 * or musickit-user-token, with the storefront in PERRY_MUSICKIT_STOREFRONT or musickit-storefront.
 */
public final class PerryMusicKit {
    private static final String TAG = "PerryMusicKit";
    private static final int REQUEST_CODE = 0x4D55;
    // MusicAuthorization.Status: notDetermined, denied, restricted, authorized.
    private static final int NOT_DETERMINED = 0, DENIED = 1, AUTHORIZED = 3;

    private static Activity activity;
    private static AuthenticationManager authentication;
    private static MediaPlayerController player;
    private static SharedPreferences preferences;
    private static long pendingCallback, pendingContext;
    private static final Tokens tokens = new Tokens();

    static {
        System.loadLibrary("PerryMusicKit");
    }

    private PerryMusicKit() {}

    /** The tokens the SDK asks for, kept in the app's preferences. */
    private static final class Tokens implements TokenProvider {
        @Override public String getDeveloperToken() { return developerToken(); }
        @Override public String getUserToken() {
            String token = setting("PERRY_MUSICKIT_USER_TOKEN", "musickit-user-token");
            return token != null ? token : preferences == null ? null : preferences.getString("user", null);
        }
        @Override public String getAppleMusicStoreFrontId() {
            String storefront = setting("PERRY_MUSICKIT_STOREFRONT", "musickit-storefront");
            return storefront != null ? storefront : preferences == null ? null : preferences.getString("storefront", null);
        }
    }

    /** A setting: the environment's, else the first line of a file in the app's files directory. */
    private static String setting(String variable, String file) {
        String value = System.getenv(variable);
        if (value != null && !value.isEmpty()) return value;
        if (activity == null) return null;
        try (BufferedReader reader = new BufferedReader(new FileReader(new File(activity.getFilesDir(), file)))) {
            String line = reader.readLine();
            return line == null || line.trim().isEmpty() ? null : line.trim();
        } catch (Exception e) {
            return null;
        }
    }

    private static String developerToken() { return setting("PERRY_MUSICKIT_DEVELOPER_TOKEN", "musickit-developer-token"); }

    /** Called by PerryActivity.onCreate. */
    public static void attach(Activity host) {
        activity = host;
        preferences = host.getSharedPreferences("perry-musickit", Context.MODE_PRIVATE);
        try {
            authentication = AuthenticationFactory.createAuthenticationManager(host);
        } catch (Throwable e) {
            Log.w(TAG, "no sign-in: " + e);
        }
    }

    /** MusicAuthorization.Status as its raw cases are numbered here. */
    public static int status() {
        if (preferences == null) return DENIED;
        if (tokens.getUserToken() != null) return AUTHORIZED;
        return preferences.getBoolean("denied", false) ? DENIED : NOT_DETERMINED;
    }

    /** Whether the signed-in user can play Apple Music's catalog: a subscription is what the sign-in checks. */
    public static boolean canPlayCatalog() {
        return status() == AUTHORIZED && !preferences.getBoolean("unsubscribed", false);
    }

    /** Signs in with Apple Music, which asks for the user's say in its own app; done(status, context) is called after. */
    public static void requestAuthorization(final long callback, final long context) {
        if (activity == null || status() != NOT_DETERMINED || developerToken() == null || !canSignIn()) {
            if (activity != null && developerToken() == null) Log.w(TAG, "no developer token: set PERRY_MUSICKIT_DEVELOPER_TOKEN or files/musickit-developer-token");
            else if (activity != null && status() == NOT_DETERMINED) Log.w(TAG, "no sign-in here (the app lacks AndroidX AppCompat): set PERRY_MUSICKIT_USER_TOKEN or files/musickit-user-token");
            authorizationDone(callback, context, status() == NOT_DETERMINED ? DENIED : status());
            return;
        }
        synchronized (PerryMusicKit.class) { pendingCallback = callback; pendingContext = context; }
        activity.runOnUiThread(new Runnable() {
            @Override public void run() {
                Intent intent = authentication.createIntentBuilder(developerToken()).setHideStartScreen(false).build();
                activity.startActivityForResult(intent, REQUEST_CODE);
            }
        });
    }

    /** Whether the SDK's sign-in screens can run: they are AppCompat activities. */
    private static boolean canSignIn() {
        try {
            Class.forName("androidx.appcompat.app.AppCompatActivity");
            return authentication != null;
        } catch (Throwable e) {
            return false;
        }
    }

    /** Called by PerryActivity.onActivityResult; true when the result was Apple Music's. */
    public static boolean handleResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_CODE) return false;
        int status = DENIED;
        TokenResult result = authentication.handleTokenResult(data);
        SharedPreferences.Editor edit = preferences.edit();
        if (!result.isError()) {
            edit.putString("user", result.getMusicUserToken()).putString("storefront", result.getAppleMusicStorefrontId())
                .putBoolean("denied", false).putBoolean("unsubscribed", false);
            status = AUTHORIZED;
        } else {
            TokenError error = result.getError();
            Log.i(TAG, "sign-in: " + error);
            edit.putBoolean("denied", true);
        }
        edit.apply();
        long callback, context;
        synchronized (PerryMusicKit.class) { callback = pendingCallback; context = pendingContext; pendingCallback = 0; }
        if (callback != 0) authorizationDone(callback, context, status);
        return true;
    }

    /** The context for the SDK's player. */
    public static Context context() { return activity; }

    /** The token provider the SDK's player reads. */
    public static TokenProvider tokenProvider() { return tokens; }

    /** The SDK's player, made once, with its callbacks on the main thread. */
    public static synchronized MediaPlayerController player() {
        if (player == null && activity != null && status() == AUTHORIZED) {
            try {
                // The SDK's native code (in the AAR's jni folder), which its classes expect to be loaded.
                System.loadLibrary("c++_shared");
                System.loadLibrary("appleMusicSDK");
                player = MediaPlayerControllerFactory.createLocalController(activity, new Handler(Looper.getMainLooper()), tokens);
            } catch (Throwable e) {
                // Swift calls this, and cannot catch a Java exception.
                Log.e(TAG, "no player: " + e);
            }
        }
        return player;
    }

    /** Calls the done function Swift gave, on its own thread. */
    private static native void authorizationDone(long callback, long context, int status);
}
