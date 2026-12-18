#ifndef CPERRYANDROIDBLUETOOTH_H
#define CPERRYANDROIDBLUETOOTH_H

// dev.perry.app.PerryBluetooth, the Java class in the app that drives android.bluetooth, called
// through JNI. SDL's activity owns the Java side: SDL_GetAndroidJNIEnv attaches the calling thread
// to the VM, and the activity's class loader finds the app's class.

/// Runs a request (tab separated fields) and gives the reply, a string to free(); NULL when the
/// Java class cannot be reached.
char *perry_bluetooth_command(const char *request);

#endif
