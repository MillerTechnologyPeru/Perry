#if os(Android)
import SwiftJava
import SwiftJavaJNICore

// The Android classes a native view's provider needs, as swift-java wrappers.
// They are a subset of AndroidKit's (PureSwift/Android, MIT), copied with the
// declarations of the methods Perry's code calls: another provider adds the
// methods and classes it uses the same way, with @JavaClass and @JavaMethod
// declared as here (the Java signature comes from the Swift types).
//
// Wrappers are made and called on the UI thread, in the closures that
// AndroidViewHost runs there: a wrapper takes its JNIEnv from the thread.

@JavaClass("android.content.Context")
open class Context: JavaObject {}

@JavaClass("android.content.ContextWrapper")
open class ContextWrapper: Context {}

@JavaClass("android.view.ContextThemeWrapper")
open class ContextThemeWrapper: ContextWrapper {}

/// The activity: SDL's, a Context.
@JavaClass("android.app.Activity")
open class Activity: ContextThemeWrapper {}

@JavaClass("android.view.View")
open class View: JavaObject {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)

  @JavaMethod
  open func setVisibility(_ arg0: Int32)

  @JavaMethod
  open func clearFocus()

  @JavaMethod
  open func hasFocus() -> Bool

  @JavaMethod
  open func requestFocus() -> Bool

  @JavaMethod
  open func setAlpha(_ arg0: Float)

  @JavaMethod
  open func setPadding(_ arg0: Int32, _ arg1: Int32, _ arg2: Int32, _ arg3: Int32)

  @JavaMethod
  open func getWidth() -> Int32

  @JavaMethod
  open func getHeight() -> Int32

  @JavaMethod
  open func setBackgroundColor(_ arg0: Int32)
}

@JavaClass("android.view.ViewGroup")
open class ViewGroup: View {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)

  @JavaMethod
  open func addView(_ arg0: View?)

  @JavaMethod
  open func removeView(_ arg0: View?)

  @JavaMethod
  open func removeAllViews()
}

@JavaClass("android.widget.LinearLayout")
open class LinearLayout: ViewGroup {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)

  @JavaMethod
  open func setOrientation(_ arg0: Int32)
}

@JavaClass("android.widget.TextView")
open class TextView: View {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)

  @JavaMethod
  open func getText() -> CharSequence!

  @JavaMethod
  open func setText(_ arg0: CharSequence?)

  @JavaMethod
  open func setHint(_ arg0: CharSequence?)

  @JavaMethod
  open func setTextColor(_ arg0: Int32)

  @JavaMethod
  open func setHintTextColor(_ arg0: Int32)

  @JavaMethod
  open func setSingleLine(_ arg0: Bool)

  @JavaMethod
  open func setInputType(_ arg0: Int32)
}

@JavaClass("android.widget.EditText")
open class EditText: TextView {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)
}

@JavaClass("android.widget.Button")
open class Button: TextView {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)
}

@JavaClass("android.widget.CompoundButton")
open class CompoundButton: Button {
  @JavaMethod
  open func setChecked(_ arg0: Bool)

  @JavaMethod
  open func isChecked() -> Bool
}

@JavaClass("android.widget.CheckBox")
open class CheckBox: CompoundButton {
  @JavaMethod
  @_nonoverride public convenience init(_ arg0: Context?, environment: JNIEnvironment? = nil)
}

extension String {
  /// A java.lang.CharSequence of the string, for TextView's text and hint.
  public var javaCharSequence: CharSequence? { JavaString(self).as(CharSequence.self) }
}
#endif
