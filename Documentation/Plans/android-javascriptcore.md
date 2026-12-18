# JavaScriptCore on Android

On Linux `PerryJavaScriptCore` is the Objective-C API (`JSVirtualMachine`, `JSContext`, `JSValue`, `JSManagedValue`, `JSExport`)
built on WebKitGTK's JavaScriptCore, whose C API is Apple's. Android has no JavaScriptCore, and its WebView offers no
synchronous embedding API. What it does have is Jetpack's `androidx.javascriptengine` (`JavaScriptSandbox`,
`JavaScriptIsolate`): V8 in the WebView's sandbox process, driven with `evaluateJavaScriptAsync`, which returns a
`ListenableFuture<String>`. The Android provider is the same Objective-C API on top of that. The Linux files are
`#if !os(Android)`; the Android ones, `Android*.swift` in the same target, are `#if os(Android)`.

Apps that use JavaScriptCore here: the `Scriptorium` fixture (both APIs), and whatever links
`JavaScriptCore.framework` (the Linux provider also serves WebKit's script messaging, `Sources/PerryAppKit/WPE.swift`, and
`PerryCFNetwork`'s proxy auto-configuration scripts, which use the C API).

## What the engine allows

Measured on the Fire tablet (WebView 159, Android 16), with `Android/App/PerryJavaScript.java`'s probe:

- An evaluation takes about 1.8 ms, plus the script. Evaluations in one isolate run in order.
- It returns a string, and only a string: a number or an object evaluates to `""`. Everything comes back through
  `JSON.stringify`.
- Microtasks (promise continuations) run when an evaluation ends, before the next one starts. There are no timers.
- An error is an exception on the future, with its message only.
- A top-level `const`, `let` or `class` of a script persists in the isolate's global lexical scope, but the completion value
  of a script cannot be had without `eval`, which scopes them to itself.
- Isolates have separate heaps. There is no way for a script to call the host and wait: it can only return (or log to the
  console, or use message ports), so no synchronous native callback is possible.

## Design

- **A `JSContext` is an isolate** (one sandbox for the process, started on the first context). A `JSVirtualMachine` is only
  an object: contexts in one machine do not share values.
- **The host holds handles.** `AndroidRuntime.swift` is the script each isolate runs first: `__p.x(released, op, args)`
  does one operation (evaluate, get, set, call, construct, …) and answers with JSON. A primitive crosses as itself; an
  object stays in the isolate in a handle table, and the `JSValue` holds the handle (counted, released with the next
  request). `toObject`, `toArray` and `toDictionary` fetch the value deeply as plain data.
- **`evaluateScript:`** is an indirect `eval` of the script, so its completion value comes back. To keep top-level
  `const`/`let`/`class` visible to later scripts, `Contexts.hoisted` rewrites them to `var` (a scan at depth 0 outside
  strings and comments).
- **Exceptions** thrown by a script are caught in the isolate and reach `context.exception` / `exceptionHandler` as the
  `Error` object. Line numbers and `sourceURL` are lost.
- **Native callbacks are asynchronous.** A block set on a context (`context[@"f"] = ^…`) or a method of an exported object
  (`JSExport`) is a function in the script that records the call and returns a promise of the result (`undefined` for a void
  block or method). The call runs, on the thread that evaluated, when the evaluation that made it ends: the host reads the
  recorded calls out of the answer, runs them (with `currentThis`, `currentArguments` and `currentContext` set), then
  settles the promises in the next request, and repeats while the continuations make more calls. So
  `await multiply(6, 7)` gives 42 on Apple and here; `multiply(6, 7) + 1` does not.
- **Exported objects** are plain objects with the exported properties as accessors over a copy taken when the object
  crossed, written through to the setter (void, asynchronously) and refreshed after each batch of native calls. Methods
  are promise-returning, as blocks are. An exported class is an object of its class methods. The same Objective-C object is
  always the same JavaScript object, and `toObject` gives it back.
- **Errors thrown by native code** reject the promise (or, for a void call, go to the exception handler).
- The Java side, `PerryJavaScript`, is a blocking facade over the sandbox (`start`, `create`, `evaluate`, `close`); the JNI
  is in C, `Sources/CPerryJavaScriptEngine`, and takes the JVM and the app's class loader from SDL (`SDL_GetAndroidJNIEnv`,
  `SDL_GetAndroidActivity`) as Perry has no `JNI_OnLoad`. Every call blocks: do not call JavaScriptCore on the UI thread
  (Perry's app code runs on SDL's own thread).
- `Scripts/build-android-app.sh` downloads `androidx.javascriptengine` 1.1.1 and what it needs (core 1.1.0,
  concurrent-futures, annotation-jvm, guava 32.0.1-android, failureaccess, jspecify) into `PERRY_ANDROID_JARS` and dexes
  them with the app, about 4 MB of dex. The device needs a WebView with the JavaScript sandbox; without one `JSContext`
  works but every evaluation raises an exception saying so.

## Not supported

- The C API (`JSEvaluateScript`, `JSObjectMake…`, `JSContextRef` and the rest): its callbacks are synchronous. The
  `_JS*` imports stay unresolved (the loader continues past them with `PERRY_UNIMPLEMENTED=continue`).
- Synchronous native callbacks and synchronous exported methods; return values of a method or block used without awaiting.
- Values shared between contexts (`JSValue`s of one context set in another become `undefined`, or their primitive value),
  `JSContext(jsGlobalContextRef:)`, `JSManagedValue` semantics beyond holding the value, `JSExport` constructors,
  `JSContext` `setObject` for non-exported plain objects' ivars, symbols as property keys.
- Timers (`setTimeout`), `console` aside (it goes to logcat as `PerryJS`).
- Line numbers in errors, `sourceURL`.
- Exported objects are held by the context until it is released.
