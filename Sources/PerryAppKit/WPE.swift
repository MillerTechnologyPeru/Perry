import Glibc

// WPE WebKit, WebKit's port for embedding, loaded when a web view first
// needs it: AppKit's copy of UIKit's engine, with script message handlers,
// user scripts, URL schemes the app answers and pointer input, which Mac
// apps' web views use. Each web view has a WebKitWebView of its own over a
// view backend from WPEBackend-fdo, which hands every frame the web process
// draws to the view in shared memory; the view shows it as its layer's
// contents. The pages run in WPE's web and network processes, which are
// Linux programs; their replies come through GLib's main context, which
// runs on the main queue while there are pages. Without WPE web views load
// nothing.

final class WPE: @unchecked Sendable {
    typealias Pointer = UnsafeMutableRawPointer

    // libwpe and WPEBackend-fdo.
    let viewBackendAddActivityState: @convention(c) (Pointer, UInt32) -> Void
    let viewBackendDispatchSetSize: @convention(c) (Pointer, UInt32, UInt32) -> Void
    let viewBackendDispatchSetDeviceScaleFactor: @convention(c) (Pointer, Float) -> Void
    let exportableCreate: @convention(c) (UnsafeRawPointer, Pointer?, UInt32, UInt32) -> Pointer?
    let exportableDestroy: @convention(c) (Pointer) -> Void
    let exportableGetViewBackend: @convention(c) (Pointer) -> Pointer?
    let exportableFrameComplete: @convention(c) (Pointer) -> Void
    let exportableReleaseShmBuffer: @convention(c) (Pointer, Pointer) -> Void
    let shmExportedBufferGetShmBuffer: @convention(c) (Pointer) -> Pointer?
    // libwayland-server's shared-memory buffers.
    let shmBufferGetData: @convention(c) (Pointer) -> Pointer?
    let shmBufferGetWidth: @convention(c) (Pointer) -> Int32
    let shmBufferGetHeight: @convention(c) (Pointer) -> Int32
    let shmBufferGetStride: @convention(c) (Pointer) -> Int32
    let shmBufferBeginAccess: @convention(c) (Pointer) -> Void
    let shmBufferEndAccess: @convention(c) (Pointer) -> Void
    // WPE WebKit's API, and its JavaScriptCore's values.
    let webViewBackendNew: @convention(c) (Pointer, Pointer?, Pointer?) -> Pointer?
    let webViewNew: @convention(c) (Pointer) -> Pointer?
    let webViewLoadBytes: @convention(c) (Pointer, Pointer, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void
    let webViewLoadHTML: @convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>?) -> Void
    let webViewLoadURI: @convention(c) (Pointer, UnsafePointer<CChar>) -> Void
    let webViewGetTitle: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let webViewGetURI: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let webViewIsLoading: @convention(c) (Pointer) -> Int32
    let webViewGetEstimatedLoadProgress: @convention(c) (Pointer) -> Double
    let webViewCanGoBack: @convention(c) (Pointer) -> Int32
    let webViewCanGoForward: @convention(c) (Pointer) -> Int32
    let findController: @convention(c) (Pointer) -> Pointer
    let search: @convention(c) (Pointer, UnsafePointer<CChar>, UInt32, UInt32) -> Void
    let finishSearch: @convention(c) (Pointer) -> Void
    let webViewGoBack: @convention(c) (Pointer) -> Void
    let webViewGoForward: @convention(c) (Pointer) -> Void
    let webViewReload: @convention(c) (Pointer) -> Void
    let webViewStopLoading: @convention(c) (Pointer) -> Void
    let webViewGetSettings: @convention(c) (Pointer) -> Pointer?
    let settingsSetUserAgent: @convention(c) (Pointer, UnsafePointer<CChar>?) -> Void
    let settingsSetWriteConsoleToStdout: @convention(c) (Pointer, Int32) -> Void
    let settingsSetAllowFileAccessFromFileURLs: @convention(c) (Pointer, Int32) -> Void
    let settingsSetAllowUniversalAccessFromFileURLs: @convention(c) (Pointer, Int32) -> Void
    let webViewEvaluateJavaScript: @convention(c) (Pointer, UnsafePointer<CChar>, Int, UnsafePointer<CChar>?,
                                                   UnsafePointer<CChar>?, Pointer?, Pointer?, Pointer?) -> Void
    let webViewCallAsyncJavaScriptFunction: @convention(c) (Pointer, UnsafePointer<CChar>, Int, Pointer?, UnsafePointer<CChar>?,
                                                            UnsafePointer<CChar>?, Pointer?, Pointer?, Pointer?) -> Void
    let webViewEvaluateJavaScriptFinish: @convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>) -> Pointer?
    let webViewCallAsyncJavaScriptFunctionFinish: @convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>) -> Pointer?
    let valueIsUndefined: @convention(c) (Pointer) -> Int32
    let valueIsString: @convention(c) (Pointer) -> Int32
    let valueIsNumber: @convention(c) (Pointer) -> Int32
    let valueIsBoolean: @convention(c) (Pointer) -> Int32
    let valueToString: @convention(c) (Pointer) -> UnsafeMutablePointer<CChar>?
    // Policy decisions on navigations.
    let navigationPolicyDecisionGetNavigationAction: @convention(c) (Pointer) -> Pointer?
    let navigationActionGetRequest: @convention(c) (Pointer) -> Pointer?
    let navigationActionGetNavigationType: @convention(c) (Pointer) -> Int32
    let navigationActionGetModifiers: (@convention(c) (Pointer) -> UInt32)?
    let navigationActionGetMouseButton: (@convention(c) (Pointer) -> UInt32)?
    let objectRef: @convention(c) (Pointer) -> Pointer?
    let uriRequestGetURI: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let policyDecisionUse: @convention(c) (Pointer) -> Void
    let policyDecisionIgnore: @convention(c) (Pointer) -> Void
    let valueToJSON: @convention(c) (Pointer, UInt32) -> UnsafeMutablePointer<CChar>?
    // Script message handlers and user scripts.
    let webViewGetUserContentManager: @convention(c) (Pointer) -> Pointer?
    let registerScriptMessageHandler: @convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>?) -> Int32
    let unregisterScriptMessageHandler: @convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>?) -> Void
    let userScriptNew: @convention(c) (UnsafePointer<CChar>, Int32, Int32, UnsafeRawPointer?, UnsafeRawPointer?) -> Pointer?
    let userScriptUnref: @convention(c) (Pointer) -> Void
    let userContentManagerAddScript: @convention(c) (Pointer, Pointer) -> Void
    let userContentManagerRemoveAllScripts: @convention(c) (Pointer) -> Void
    // URL schemes the app answers (WKURLSchemeHandler), and the responses
    // made for them.
    let webViewGetContext: @convention(c) (Pointer) -> Pointer?
    let webContextRegisterURIScheme: @convention(c) (Pointer, UnsafePointer<CChar>, UnsafeRawPointer, Pointer?, Pointer?) -> Void
    let webContextGetSecurityManager: @convention(c) (Pointer) -> Pointer?
    let securityManagerRegisterURISchemeAsSecure: @convention(c) (Pointer, UnsafePointer<CChar>) -> Void
    let securityManagerRegisterURISchemeAsCORSEnabled: @convention(c) (Pointer, UnsafePointer<CChar>) -> Void
    let uriSchemeRequestGetURI: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let uriSchemeRequestGetWebView: @convention(c) (Pointer) -> Pointer?
    let uriSchemeRequestGetHTTPMethod: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let uriSchemeRequestFinishWithResponse: @convention(c) (Pointer, Pointer) -> Void
    let uriSchemeRequestFinishError: @convention(c) (Pointer, Pointer) -> Void
    let uriSchemeResponseNew: @convention(c) (Pointer, Int64) -> Pointer?
    let uriSchemeResponseSetStatus: @convention(c) (Pointer, UInt32, UnsafePointer<CChar>?) -> Void
    let uriSchemeResponseSetContentType: @convention(c) (Pointer, UnsafePointer<CChar>) -> Void
    let bytesNew: @convention(c) (UnsafeRawPointer?, Int) -> Pointer?
    let bytesUnref: @convention(c) (Pointer) -> Void
    let memoryInputStreamNewFromBytes: @convention(c) (Pointer) -> Pointer?
    let errorNewLiteral: @convention(c) (UInt32, Int32, UnsafePointer<CChar>) -> Pointer?
    let quarkFromString: @convention(c) (UnsafePointer<CChar>) -> UInt32
    // Input.
    let viewBackendDispatchPointerEvent: @convention(c) (Pointer, UnsafeRawPointer) -> Void
    let viewBackendDispatchAxisEvent: @convention(c) (Pointer, UnsafeRawPointer) -> Void
    let viewBackendDispatchKeyboardEvent: @convention(c) (Pointer, UnsafeRawPointer) -> Void
    // Messages from the web process extension (PerryWebExtension), and
    // their replies.
    let userMessageGetName: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let userMessageGetParameters: @convention(c) (Pointer) -> Pointer?
    let userMessageNew: @convention(c) (UnsafePointer<CChar>, Pointer?) -> Pointer?
    let userMessageSendReply: @convention(c) (Pointer, Pointer) -> Void
    let variantNewString: @convention(c) (UnsafePointer<CChar>) -> Pointer?
    let variantGetString: @convention(c) (Pointer, UnsafeMutablePointer<Int>?) -> UnsafePointer<CChar>?
    // GLib and GObject.
    let mainContextIteration: @convention(c) (Pointer?, Int32) -> Int32
    let signalConnectData: @convention(c) (Pointer, UnsafePointer<CChar>, UnsafeRawPointer, Pointer?, Pointer?, Int32) -> UInt
    let signalHandlerDisconnect: @convention(c) (Pointer, UInt) -> Void
    let objectUnref: @convention(c) (Pointer) -> Void
    let free: @convention(c) (Pointer?) -> Void
    let errorFree: @convention(c) (Pointer) -> Void
    let quarkToString: @convention(c) (UInt32) -> UnsafePointer<CChar>?
    let paramSpecGetName: @convention(c) (Pointer) -> UnsafePointer<CChar>?

    let historyList: @convention(c) (Pointer) -> Pointer?
    let historyItem: @convention(c) (Pointer, Int32) -> Pointer?
    let historyURI: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let historyOriginalURI: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let historyTitle: @convention(c) (Pointer) -> UnsafePointer<CChar>?
    let goToHistoryItem: @convention(c) (Pointer, Pointer) -> Void
    // WebKitLoadEvent.
    static let loadStarted: Int32 = 0, loadRedirected: Int32 = 1, loadCommitted: Int32 = 2, loadFinished: Int32 = 3
    /// wpe_view_activity_state: visible, focused, in a window.
    static let activityShown: UInt32 = 1 | 2 | 4

    /// WPE, initialized; nil when it isn't installed.
    static let shared: WPE? = WPE()

    private init?() {
        let names = ["libwpe-1.0.so.1", "libWPEBackend-fdo-1.0.so.1", "libwayland-server.so.0", "libWPEWebKit-2.0.so.1",
                     "libglib-2.0.so.0", "libgobject-2.0.so.0"]
        // Local, so WPE's JavaScriptCore never stands in for the one
        // JavaScriptCore.framework is over.
        let libraries = names.map { dlopen($0, RTLD_NOW | RTLD_LOCAL) }
        guard let wpe = libraries[0], let fdo = libraries[1], let wayland = libraries[2], let webkit = libraries[3],
              let glib = libraries[4], let gobject = libraries[5] else {
            WPE.log("WPE WebKit is not installed; web views load nothing")
            return nil
        }
        var missing: [String] = []
        func bind<T>(_ library: Pointer, _ name: String, _: T.Type) -> T {
            guard let symbol = dlsym(library, name) else {
                missing.append(name)
                return unsafeBitCast(WPE.missingFunction, to: T.self)
            }
            return unsafeBitCast(symbol, to: T.self)
        }
        let loaderInit = bind(wpe, "wpe_loader_init", (@convention(c) (UnsafePointer<CChar>) -> Int32).self)
        let initializeShm = bind(fdo, "wpe_fdo_initialize_shm", (@convention(c) () -> Int32).self)
        viewBackendAddActivityState = bind(wpe, "wpe_view_backend_add_activity_state", (@convention(c) (Pointer, UInt32) -> Void).self)
        viewBackendDispatchSetSize = bind(wpe, "wpe_view_backend_dispatch_set_size", (@convention(c) (Pointer, UInt32, UInt32) -> Void).self)
        viewBackendDispatchSetDeviceScaleFactor = bind(wpe, "wpe_view_backend_dispatch_set_device_scale_factor",
                                                       (@convention(c) (Pointer, Float) -> Void).self)
        exportableCreate = bind(fdo, "wpe_view_backend_exportable_fdo_create",
                                (@convention(c) (UnsafeRawPointer, Pointer?, UInt32, UInt32) -> Pointer?).self)
        exportableDestroy = bind(fdo, "wpe_view_backend_exportable_fdo_destroy", (@convention(c) (Pointer) -> Void).self)
        exportableGetViewBackend = bind(fdo, "wpe_view_backend_exportable_fdo_get_view_backend", (@convention(c) (Pointer) -> Pointer?).self)
        exportableFrameComplete = bind(fdo, "wpe_view_backend_exportable_fdo_dispatch_frame_complete", (@convention(c) (Pointer) -> Void).self)
        exportableReleaseShmBuffer = bind(fdo, "wpe_view_backend_exportable_fdo_dispatch_release_shm_exported_buffer",
                                          (@convention(c) (Pointer, Pointer) -> Void).self)
        shmExportedBufferGetShmBuffer = bind(fdo, "wpe_fdo_shm_exported_buffer_get_shm_buffer", (@convention(c) (Pointer) -> Pointer?).self)
        shmBufferGetData = bind(wayland, "wl_shm_buffer_get_data", (@convention(c) (Pointer) -> Pointer?).self)
        shmBufferGetWidth = bind(wayland, "wl_shm_buffer_get_width", (@convention(c) (Pointer) -> Int32).self)
        shmBufferGetHeight = bind(wayland, "wl_shm_buffer_get_height", (@convention(c) (Pointer) -> Int32).self)
        shmBufferGetStride = bind(wayland, "wl_shm_buffer_get_stride", (@convention(c) (Pointer) -> Int32).self)
        shmBufferBeginAccess = bind(wayland, "wl_shm_buffer_begin_access", (@convention(c) (Pointer) -> Void).self)
        shmBufferEndAccess = bind(wayland, "wl_shm_buffer_end_access", (@convention(c) (Pointer) -> Void).self)
        webViewBackendNew = bind(webkit, "webkit_web_view_backend_new", (@convention(c) (Pointer, Pointer?, Pointer?) -> Pointer?).self)
        webViewNew = bind(webkit, "webkit_web_view_new", (@convention(c) (Pointer) -> Pointer?).self)
        webViewLoadBytes = bind(webkit, "webkit_web_view_load_bytes",
                                (@convention(c) (Pointer, Pointer, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void).self)
        webViewLoadHTML = bind(webkit, "webkit_web_view_load_html",
                               (@convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>?) -> Void).self)
        webViewLoadURI = bind(webkit, "webkit_web_view_load_uri", (@convention(c) (Pointer, UnsafePointer<CChar>) -> Void).self)
        webViewGetTitle = bind(webkit, "webkit_web_view_get_title", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        webViewGetURI = bind(webkit, "webkit_web_view_get_uri", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        webViewIsLoading = bind(webkit, "webkit_web_view_is_loading", (@convention(c) (Pointer) -> Int32).self)
        webViewGetEstimatedLoadProgress = bind(webkit, "webkit_web_view_get_estimated_load_progress", (@convention(c) (Pointer) -> Double).self)
        webViewCanGoBack = bind(webkit, "webkit_web_view_can_go_back", (@convention(c) (Pointer) -> Int32).self)
        webViewCanGoForward = bind(webkit, "webkit_web_view_can_go_forward", (@convention(c) (Pointer) -> Int32).self)
        findController = bind(webkit, "webkit_web_view_get_find_controller", (@convention(c) (Pointer) -> Pointer).self)
        search = bind(webkit, "webkit_find_controller_search", (@convention(c) (Pointer, UnsafePointer<CChar>, UInt32, UInt32) -> Void).self)
        finishSearch = bind(webkit, "webkit_find_controller_search_finish", (@convention(c) (Pointer) -> Void).self)
        webViewGoBack = bind(webkit, "webkit_web_view_go_back", (@convention(c) (Pointer) -> Void).self)
        webViewGoForward = bind(webkit, "webkit_web_view_go_forward", (@convention(c) (Pointer) -> Void).self)
        historyList = bind(webkit, "webkit_web_view_get_back_forward_list", (@convention(c) (Pointer) -> Pointer?).self)
        historyItem = bind(webkit, "webkit_back_forward_list_get_nth_item", (@convention(c) (Pointer, Int32) -> Pointer?).self)
        historyURI = bind(webkit, "webkit_back_forward_list_item_get_uri", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        historyOriginalURI = bind(webkit, "webkit_back_forward_list_item_get_original_uri", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        historyTitle = bind(webkit, "webkit_back_forward_list_item_get_title", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        goToHistoryItem = bind(webkit, "webkit_web_view_go_to_back_forward_list_item", (@convention(c) (Pointer, Pointer) -> Void).self)
        webViewReload = bind(webkit, "webkit_web_view_reload", (@convention(c) (Pointer) -> Void).self)
        webViewStopLoading = bind(webkit, "webkit_web_view_stop_loading", (@convention(c) (Pointer) -> Void).self)
        webViewGetSettings = bind(webkit, "webkit_web_view_get_settings", (@convention(c) (Pointer) -> Pointer?).self)
        settingsSetUserAgent = bind(webkit, "webkit_settings_set_user_agent", (@convention(c) (Pointer, UnsafePointer<CChar>?) -> Void).self)
        settingsSetWriteConsoleToStdout = bind(webkit, "webkit_settings_set_enable_write_console_messages_to_stdout",
                                               (@convention(c) (Pointer, Int32) -> Void).self)
        settingsSetAllowFileAccessFromFileURLs = bind(webkit, "webkit_settings_set_allow_file_access_from_file_urls",
                                                      (@convention(c) (Pointer, Int32) -> Void).self)
        settingsSetAllowUniversalAccessFromFileURLs = bind(webkit, "webkit_settings_set_allow_universal_access_from_file_urls",
                                                           (@convention(c) (Pointer, Int32) -> Void).self)
        webViewEvaluateJavaScript = bind(webkit, "webkit_web_view_evaluate_javascript",
                                         (@convention(c) (Pointer, UnsafePointer<CChar>, Int, UnsafePointer<CChar>?,
                                                          UnsafePointer<CChar>?, Pointer?, Pointer?, Pointer?) -> Void).self)
        webViewCallAsyncJavaScriptFunction = bind(webkit, "webkit_web_view_call_async_javascript_function",
                                                  (@convention(c) (Pointer, UnsafePointer<CChar>, Int, Pointer?, UnsafePointer<CChar>?,
                                                                   UnsafePointer<CChar>?, Pointer?, Pointer?, Pointer?) -> Void).self)
        webViewEvaluateJavaScriptFinish = bind(webkit, "webkit_web_view_evaluate_javascript_finish",
                                               (@convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>) -> Pointer?).self)
        webViewCallAsyncJavaScriptFunctionFinish = bind(webkit, "webkit_web_view_call_async_javascript_function_finish",
                                                        (@convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>) -> Pointer?).self)
        valueIsUndefined = bind(webkit, "jsc_value_is_undefined", (@convention(c) (Pointer) -> Int32).self)
        valueIsString = bind(webkit, "jsc_value_is_string", (@convention(c) (Pointer) -> Int32).self)
        valueIsNumber = bind(webkit, "jsc_value_is_number", (@convention(c) (Pointer) -> Int32).self)
        valueIsBoolean = bind(webkit, "jsc_value_is_boolean", (@convention(c) (Pointer) -> Int32).self)
        valueToString = bind(webkit, "jsc_value_to_string", (@convention(c) (Pointer) -> UnsafeMutablePointer<CChar>?).self)
        navigationPolicyDecisionGetNavigationAction = bind(webkit, "webkit_navigation_policy_decision_get_navigation_action",
                                                           (@convention(c) (Pointer) -> Pointer?).self)
        navigationActionGetRequest = bind(webkit, "webkit_navigation_action_get_request", (@convention(c) (Pointer) -> Pointer?).self)
        navigationActionGetNavigationType = bind(webkit, "webkit_navigation_action_get_navigation_type",
                                                 (@convention(c) (Pointer) -> Int32).self)
        uriRequestGetURI = bind(webkit, "webkit_uri_request_get_uri", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        policyDecisionUse = bind(webkit, "webkit_policy_decision_use", (@convention(c) (Pointer) -> Void).self)
        policyDecisionIgnore = bind(webkit, "webkit_policy_decision_ignore", (@convention(c) (Pointer) -> Void).self)
        valueToJSON = bind(webkit, "jsc_value_to_json", (@convention(c) (Pointer, UInt32) -> UnsafeMutablePointer<CChar>?).self)
        webViewGetUserContentManager = bind(webkit, "webkit_web_view_get_user_content_manager", (@convention(c) (Pointer) -> Pointer?).self)
        registerScriptMessageHandler = bind(webkit, "webkit_user_content_manager_register_script_message_handler",
                                            (@convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>?) -> Int32).self)
        unregisterScriptMessageHandler = bind(webkit, "webkit_user_content_manager_unregister_script_message_handler",
                                              (@convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>?) -> Void).self)
        userScriptNew = bind(webkit, "webkit_user_script_new",
                             (@convention(c) (UnsafePointer<CChar>, Int32, Int32, UnsafeRawPointer?, UnsafeRawPointer?) -> Pointer?).self)
        userScriptUnref = bind(webkit, "webkit_user_script_unref", (@convention(c) (Pointer) -> Void).self)
        userContentManagerAddScript = bind(webkit, "webkit_user_content_manager_add_script", (@convention(c) (Pointer, Pointer) -> Void).self)
        userContentManagerRemoveAllScripts = bind(webkit, "webkit_user_content_manager_remove_all_scripts",
                                                  (@convention(c) (Pointer) -> Void).self)
        webViewGetContext = bind(webkit, "webkit_web_view_get_context", (@convention(c) (Pointer) -> Pointer?).self)
        webContextRegisterURIScheme = bind(webkit, "webkit_web_context_register_uri_scheme",
                                           (@convention(c) (Pointer, UnsafePointer<CChar>, UnsafeRawPointer, Pointer?, Pointer?) -> Void).self)
        webContextGetSecurityManager = bind(webkit, "webkit_web_context_get_security_manager", (@convention(c) (Pointer) -> Pointer?).self)
        securityManagerRegisterURISchemeAsSecure = bind(webkit, "webkit_security_manager_register_uri_scheme_as_secure",
                                                        (@convention(c) (Pointer, UnsafePointer<CChar>) -> Void).self)
        securityManagerRegisterURISchemeAsCORSEnabled = bind(webkit, "webkit_security_manager_register_uri_scheme_as_cors_enabled",
                                                             (@convention(c) (Pointer, UnsafePointer<CChar>) -> Void).self)
        uriSchemeRequestGetURI = bind(webkit, "webkit_uri_scheme_request_get_uri", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        uriSchemeRequestGetWebView = bind(webkit, "webkit_uri_scheme_request_get_web_view", (@convention(c) (Pointer) -> Pointer?).self)
        uriSchemeRequestGetHTTPMethod = bind(webkit, "webkit_uri_scheme_request_get_http_method",
                                             (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        uriSchemeRequestFinishWithResponse = bind(webkit, "webkit_uri_scheme_request_finish_with_response",
                                                  (@convention(c) (Pointer, Pointer) -> Void).self)
        uriSchemeRequestFinishError = bind(webkit, "webkit_uri_scheme_request_finish_error", (@convention(c) (Pointer, Pointer) -> Void).self)
        uriSchemeResponseNew = bind(webkit, "webkit_uri_scheme_response_new", (@convention(c) (Pointer, Int64) -> Pointer?).self)
        uriSchemeResponseSetStatus = bind(webkit, "webkit_uri_scheme_response_set_status",
                                          (@convention(c) (Pointer, UInt32, UnsafePointer<CChar>?) -> Void).self)
        uriSchemeResponseSetContentType = bind(webkit, "webkit_uri_scheme_response_set_content_type",
                                               (@convention(c) (Pointer, UnsafePointer<CChar>) -> Void).self)
        bytesNew = bind(glib, "g_bytes_new", (@convention(c) (UnsafeRawPointer?, Int) -> Pointer?).self)
        bytesUnref = bind(glib, "g_bytes_unref", (@convention(c) (Pointer) -> Void).self)
        // GIO, which WebKit links, found through it.
        memoryInputStreamNewFromBytes = bind(webkit, "g_memory_input_stream_new_from_bytes", (@convention(c) (Pointer) -> Pointer?).self)
        errorNewLiteral = bind(glib, "g_error_new_literal", (@convention(c) (UInt32, Int32, UnsafePointer<CChar>) -> Pointer?).self)
        quarkFromString = bind(glib, "g_quark_from_string", (@convention(c) (UnsafePointer<CChar>) -> UInt32).self)
        viewBackendDispatchPointerEvent = bind(wpe, "wpe_view_backend_dispatch_pointer_event",
                                               (@convention(c) (Pointer, UnsafeRawPointer) -> Void).self)
        viewBackendDispatchAxisEvent = bind(wpe, "wpe_view_backend_dispatch_axis_event", (@convention(c) (Pointer, UnsafeRawPointer) -> Void).self)
        viewBackendDispatchKeyboardEvent = bind(wpe, "wpe_view_backend_dispatch_keyboard_event",
                                                (@convention(c) (Pointer, UnsafeRawPointer) -> Void).self)
        mainContextIteration = bind(glib, "g_main_context_iteration", (@convention(c) (Pointer?, Int32) -> Int32).self)
        signalConnectData = bind(gobject, "g_signal_connect_data",
                                 (@convention(c) (Pointer, UnsafePointer<CChar>, UnsafeRawPointer, Pointer?, Pointer?, Int32) -> UInt).self)
        signalHandlerDisconnect = bind(gobject, "g_signal_handler_disconnect", (@convention(c) (Pointer, UInt) -> Void).self)
        objectUnref = bind(gobject, "g_object_unref", (@convention(c) (Pointer) -> Void).self)
        objectRef = bind(gobject, "g_object_ref", (@convention(c) (Pointer) -> Pointer?).self)
        navigationActionGetModifiers = dlsym(webkit, "webkit_navigation_action_get_modifiers").map { unsafeBitCast($0, to: (@convention(c) (Pointer) -> UInt32).self) }
        navigationActionGetMouseButton = dlsym(webkit, "webkit_navigation_action_get_mouse_button").map { unsafeBitCast($0, to: (@convention(c) (Pointer) -> UInt32).self) }
        free = bind(glib, "g_free", (@convention(c) (Pointer?) -> Void).self)
        errorFree = bind(glib, "g_error_free", (@convention(c) (Pointer) -> Void).self)
        quarkToString = bind(glib, "g_quark_to_string", (@convention(c) (UInt32) -> UnsafePointer<CChar>?).self)
        paramSpecGetName = bind(gobject, "g_param_spec_get_name", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        userMessageGetName = bind(webkit, "webkit_user_message_get_name", (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
        userMessageGetParameters = bind(webkit, "webkit_user_message_get_parameters", (@convention(c) (Pointer) -> Pointer?).self)
        userMessageNew = bind(webkit, "webkit_user_message_new", (@convention(c) (UnsafePointer<CChar>, Pointer?) -> Pointer?).self)
        userMessageSendReply = bind(webkit, "webkit_user_message_send_reply", (@convention(c) (Pointer, Pointer) -> Void).self)
        variantNewString = bind(glib, "g_variant_new_string", (@convention(c) (UnsafePointer<CChar>) -> Pointer?).self)
        variantGetString = bind(glib, "g_variant_get_string", (@convention(c) (Pointer, UnsafeMutablePointer<Int>?) -> UnsafePointer<CChar>?).self)
        let contextGetDefault = bind(webkit, "webkit_web_context_get_default", (@convention(c) () -> Pointer?).self)
        let setExtensionsDirectory = bind(webkit, "webkit_web_context_set_web_process_extensions_directory",
                                          (@convention(c) (Pointer, UnsafePointer<CChar>) -> Void).self)
        let addPathToSandbox = bind(webkit, "webkit_web_context_add_path_to_sandbox",
                                    (@convention(c) (Pointer, UnsafePointer<CChar>, Int32) -> Void).self)
        guard missing.isEmpty else {
            WPE.log("WPE WebKit is incomplete (no \(missing.joined(separator: ", "))); web views load nothing")
            return nil
        }
        guard loaderInit("libWPEBackend-fdo-1.0.so.1") != 0, initializeShm() != 0 else {
            WPE.log("WPEBackend-fdo did not initialize; web views load nothing")
            return nil
        }
        // The web process extension, beside AppKit's provider in
        // webkit-extensions, before the first page's web process starts.
        if let directory = WPE.extensionsDirectory, let context = contextGetDefault() {
            directory.withCString { setExtensionsDirectory(context, $0) }
            // The web process runs in a sandbox that shows it only what it is
            // given: the extension's directory, where the file really is when
            // it's a link, and the Swift runtime's, which it is linked with.
            var places = [directory]
            if let real = realpath(directory + "/libPerryWebExtension.so", nil) {
                let path = String(cString: real)
                free(real)
                if let slash = path.lastIndex(of: "/") { places.append(String(path[..<slash])) }
            }
            if let runtime = WPE.directory(mapping: "/libswiftCore.so") { places.append(runtime) }
            for place in places { place.withCString { addPathToSandbox(context, $0, 1) } }
        }
    }

    private static let missingFunction: @convention(c) () -> Void = {}

    /// Whether PerryWebExtension is there for pages to call the app's
    /// objects through.
    static var hasWebExtension: Bool { shared != nil && extensionsDirectory != nil }

    /// webkit-extensions beside this provider, if PerryWebExtension is there.
    private static var extensionsDirectory: String? {
        guard let directory = WPE.directory(mapping: "/libPerryAppKit.so").map({ $0 + "/webkit-extensions" }) else { return nil }
        return access(directory + "/libPerryWebExtension.so", R_OK) == 0 ? directory : nil
    }

    /// The directory of a library this process maps, by the end of its path.
    private static func directory(mapping library: String) -> String? {
        guard let maps = fopen("/proc/self/maps", "r") else { return nil }
        defer { fclose(maps) }
        var line = [CChar](repeating: 0, count: 4096)
        var path: String?
        while path == nil, fgets(&line, Int32(line.count), maps) != nil {
            let text = String(cString: line)
            guard text.contains(library), let start = text.firstIndex(of: "/") else { continue }
            path = String(text[start...].filter { $0 != "\n" })
        }
        guard let path, let slash = path.lastIndex(of: "/") else { return nil }
        return String(path[..<slash])
    }

    /// Runs what GLib's main context has ready: WPE's replies, signals and
    /// frames.
    func dispatch() {
        var budget = 1000
        while budget > 0, mainContextIteration(nil, 0) != 0 { budget -= 1 }
    }

    /// A GError's domain, code and message.
    func error(_ error: Pointer) -> (domain: String, code: Int, message: String) {
        let domain = quarkToString(error.load(as: UInt32.self)).map { String(cString: $0) } ?? ""
        let code = Int(error.load(fromByteOffset: 4, as: Int32.self))
        let message = error.load(fromByteOffset: 8, as: UnsafePointer<CChar>?.self).map { String(cString: $0) } ?? ""
        return (domain, code, message)
    }

    static func log(_ message: String) {
        let line = "perry: WebKit: \(message)\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
    }
}

#if !os(Android)
/// One web view's page: a WebKitWebView drawing into frames of the view's
/// size, which `frame` shows.
final class WebPage {
    typealias Pointer = UnsafeMutableRawPointer

    let wpe: WPE
    private let exportable: Pointer
    private let backend: Pointer
    /// The exportable's client data: this page, until it goes.
    private let slot: UnsafeMutablePointer<Pointer?>
    let view: Pointer
    private var handlers: [UInt] = []
    private(set) var size: (width: UInt32, height: UInt32)
    private(set) var scale: Float

    /// A frame: BGRA pixels, premultiplied, top row first, with the width,
    /// height and bytes per row. They are good only during the call.
    var frame: ((UnsafeRawPointer, Int, Int, Int) -> Void)?
    /// WebKitLoadEvent: started, committed, finished.
    var loadChanged: ((Int32) -> Void)?
    /// A load failed: whether it had committed, then GError's domain, code
    /// and message.
    var loadFailed: ((Bool, String, Int, String) -> Void)?
    /// A property of the page's changed, by WebKit's name: title, uri,
    /// is-loading, estimated-load-progress.
    var propertyChanged: ((String) -> Void)?
    /// A message from the web process extension, by name with its JSON,
    /// answered with JSON: a script calling an object of the app's.
    var extensionMessage: ((String, String) -> String?)?
    /// Whether a navigation to a URI goes ahead, with its
    /// WebKitNavigationType (UIWebViewNavigationType's values); nil lets
    /// every navigation go ahead.
    var decideNavigation: ((String, Int32) -> Bool)?
    /// Asks whether a navigation goes ahead, answered later: its URI,
    /// WebKitNavigationType, wpe_input_keyboard_modifier flags and mouse
    /// button (0 for none), and what to call with the answer. Used before
    /// `decideNavigation`.
    var decideNavigationLater: ((String, Int32, UInt32, UInt32, @escaping (Bool) -> Void) -> Void)?

    /// The pages there are, which the main queue runs GLib's context for.
    nonisolated(unsafe) static var count = 0
    nonisolated(unsafe) private static var scheduled = false

    init?(width: UInt32, height: UInt32, scale: Float) {
        guard let wpe = WPE.shared else { return nil }
        let size = (max(width, 1), max(height, 1))
        let slot = UnsafeMutablePointer<Pointer?>.allocate(capacity: 1)
        slot.initialize(to: nil)
        // WebKit destroys the exportable when it is done with the backend.
        guard let exportable = wpe.exportableCreate(WebPage.client, slot, size.0, size.1),
              let backend = wpe.exportableGetViewBackend(exportable),
              let webBackend = wpe.webViewBackendNew(backend, unsafeBitCast(WebPage.onBackendDestroyed, to: Pointer.self), exportable),
              let view = wpe.webViewNew(webBackend) else {
            WPE.log("can't make a web view")
            return nil
        }
        (self.wpe, self.exportable, self.backend, self.view, self.slot) = (wpe, exportable, backend, view, slot)
        (self.size, self.scale) = (size, scale)
        slot.pointee = Unmanaged.passUnretained(self).toOpaque()
        wpe.viewBackendDispatchSetDeviceScaleFactor(backend, scale)
        wpe.viewBackendAddActivityState(backend, WPE.activityShown)
        // An app's page from its own bundle loads its other files (HTML
        // imports, scripts' requests) over file: URLs, as a Mac's web view lets it.
        if let settings = wpe.webViewGetSettings(view) {
            wpe.settingsSetAllowFileAccessFromFileURLs(settings, 1)
            wpe.settingsSetAllowUniversalAccessFromFileURLs(settings, 1)
        }
        // PERRY_APPKIT_WEB_CONSOLE: a page's console messages go to standard
        // output, to see why an app's page doesn't draw.
        if getenv("PERRY_APPKIT_WEB_CONSOLE") != nil, let settings = wpe.webViewGetSettings(view) {
            wpe.settingsSetWriteConsoleToStdout(settings, 1)
        }
        let data = Unmanaged.passUnretained(self).toOpaque()
        handlers.append(wpe.signalConnectData(view, "load-changed", unsafeBitCast(WebPage.onLoadChanged, to: UnsafeRawPointer.self), data, nil, 0))
        handlers.append(wpe.signalConnectData(view, "load-failed", unsafeBitCast(WebPage.onLoadFailed, to: UnsafeRawPointer.self), data, nil, 0))
        handlers.append(wpe.signalConnectData(view, "decide-policy", unsafeBitCast(WebPage.onDecidePolicy, to: UnsafeRawPointer.self), data, nil, 0))
        handlers.append(wpe.signalConnectData(view, "user-message-received", unsafeBitCast(WebPage.onUserMessage, to: UnsafeRawPointer.self),
                                              data, nil, 0))
        for property in ["title", "uri", "is-loading", "estimated-load-progress"] {
            handlers.append(wpe.signalConnectData(view, "notify::\(property)", unsafeBitCast(WebPage.onNotify, to: UnsafeRawPointer.self),
                                                  data, nil, 0))
        }
        WebPage.count += 1
        WebPage.pages[view] = Unmanaged.passUnretained(self)
        WebPage.schedule()
        addColorSchemeScript()
    }

    // MARK: Appearance

    /// Pages see the app's dark appearance as prefers-color-scheme: dark.
    /// The fdo backend has no color scheme to give WebKit (only WPE
    /// Platform's displays do), so a script at each document's end applies
    /// the page's dark rules and drops its light ones, in its style sheets,
    /// <link>/<style> media and matchMedia, as browsers' forced dark modes
    /// do; style sheets added later are rewritten as they come.
    private func addColorSchemeScript() {
        guard Appearances.currentIsDark,
              let manager = contentManager,
              let script = wpe.userScriptNew(WebPage.darkSchemeScript, 0, 1, nil, nil) else { return }
        wpe.userContentManagerAddScript(manager, script)
        wpe.userScriptUnref(script)
    }

    static let darkSchemeScript = #"""
    (() => {
      if (window.__perryDarkScheme) return;
      window.__perryDarkScheme = true;
      const dark = /\(\s*prefers-color-scheme\s*:\s*dark\s*\)/gi;
      const light = /\(\s*prefers-color-scheme\s*:\s*light\s*\)/gi;
      const always = '(min-width: 0px)', never = '(max-width: -1px)';
      const rewritten = text => text.replace(dark, always).replace(light, never);
      const rewriteRules = rules => {
        for (const rule of Array.from(rules || [])) {
          if (rule.media && rule.cssRules) {
            const text = rule.media.mediaText, next = rewritten(text);
            if (next !== text) rule.media.mediaText = next;
          }
          if (rule.cssRules) rewriteRules(rule.cssRules);
        }
      };
      const rewriteSheet = sheet => { try { rewriteRules(sheet.cssRules); } catch (e) {} };
      const rewriteNode = node => {
        if (!(node instanceof Element)) return;
        if ((node.localName === 'link' || node.localName === 'style') && node.media) {
          const next = rewritten(node.media);
          if (next !== node.media) node.media = next;
        }
        if (node.localName === 'link') node.addEventListener('load', () => node.sheet && rewriteSheet(node.sheet));
        if (node.sheet) rewriteSheet(node.sheet);
        node.querySelectorAll && node.querySelectorAll('link, style').forEach(rewriteNode);
      };
      // A page that supports both schemes (color-scheme: light dark, in
      // its CSS or a meta tag) is drawn in the dark one: its canvas, text
      // and controls.
      const useDarkScheme = () => {
        const meta = document.querySelector('meta[name="color-scheme"]');
        if (meta && /\bdark\b/.test(meta.content)) meta.content = 'dark';
        for (const element of [document.documentElement, document.body]) {
          if (element && /\bdark\b/.test(getComputedStyle(element).colorScheme || '')) element.style.setProperty('color-scheme', 'dark');
        }
      };
      const matchMedia = window.matchMedia.bind(window);
      window.matchMedia = query => matchMedia(rewritten(String(query)));
      rewriteNode(document.documentElement);
      Array.from(document.styleSheets).forEach(rewriteSheet);
      useDarkScheme();
      new MutationObserver(records => { records.forEach(record => record.addedNodes.forEach(rewriteNode)); useDarkScheme(); })
        .observe(document.documentElement, { childList: true, subtree: true });
    })();
    """#

    // MARK: URL schemes

    /// A request for a URL in a scheme this page registered, for the app to
    /// answer (WKURLSchemeHandler); without it they fail.
    var schemeRequest: ((SchemeRequest) -> Void)?
    private var urlSchemes: Set<String> = []

    /// Has requests for `given`'s URLs, such as NetNewsWire's
    /// "nnwImageIcon:", reach `schemeRequest`. Schemes are compared
    /// lowercased, as requests come. WebKit keeps a scheme for every page of
    /// its context and can't forget one, so each is registered once for all,
    /// as secure and CORS-enabled, so that a page from https loads it and
    /// fetch reaches it. False for a name that isn't a scheme, or one WebKit
    /// loads itself.
    @discardableResult
    func registerURLScheme(_ given: String) -> Bool {
        let scheme = given.lowercased()
        let letters: ClosedRange<Unicode.Scalar> = "a"..."z", digits: ClosedRange<Unicode.Scalar> = "0"..."9"
        guard let first = scheme.unicodeScalars.first, letters.contains(first),
              scheme.unicodeScalars.allSatisfy({ letters.contains($0) || digits.contains($0) || "+-.".unicodeScalars.contains($0) }),
              !WebPage.reservedSchemes.contains(scheme) else { return false }
        if !WebPage.registeredSchemes.contains(scheme) {
            guard let context = wpe.webViewGetContext(view) else { return false }
            wpe.webContextRegisterURIScheme(context, scheme, unsafeBitCast(WebPage.onURISchemeRequest, to: UnsafeRawPointer.self), nil, nil)
            if let security = wpe.webContextGetSecurityManager(context) {
                wpe.securityManagerRegisterURISchemeAsSecure(security, scheme)
                wpe.securityManagerRegisterURISchemeAsCORSEnabled(security, scheme)
            }
            WebPage.registeredSchemes.insert(scheme)
        }
        urlSchemes.insert(scheme)
        return true
    }

    /// Schemes WebKit loads itself.
    static let reservedSchemes: Set<String> = ["http", "https", "ws", "wss", "ftp", "file", "about", "data", "blob", "javascript", "resource"]
    nonisolated(unsafe) private static var registeredSchemes: Set<String> = []
    /// The pages by their WebKitWebView, which a scheme request names.
    nonisolated(unsafe) private static var pages: [Pointer: Unmanaged<WebPage>] = [:]

    /// WebKitURISchemeRequestCallback, for every scheme: the request goes to
    /// the page whose view made it, if that page registered the scheme.
    private static let onURISchemeRequest: @convention(c) (Pointer?, Pointer?) -> Void = { request, _ in
        guard let request, let wpe = WPE.shared else { return }
        let task = SchemeRequest(wpe, request)
        guard let view = wpe.uriSchemeRequestGetWebView(request), let page = pages[view]?.takeUnretainedValue(),
              page.urlSchemes.contains(task.scheme), let schemeRequest = page.schemeRequest else {
            return task.fail("nothing answers \(task.url)")
        }
        schemeRequest(task)
    }

    // MARK: Script messages, user scripts and input

    /// A script message: the handler's name and the message's body as
    /// JSON (nil for undefined).
    var scriptMessage: ((String, String?) -> Void)?
    private var messageHandlers: [String: UInt] = [:]

    private var contentManager: Pointer? { wpe.webViewGetUserContentManager(view) }

    /// Makes window.webkit.messageHandlers[name] post to `scriptMessage`.
    func addMessageHandler(_ name: String) {
        guard messageHandlers[name] == nil, let manager = contentManager, wpe.registerScriptMessageHandler(manager, name, nil) != 0 else { return }
        let box = Unmanaged.passRetained(MessageSource(page: self, name: name)).toOpaque()
        messageHandlers[name] = wpe.signalConnectData(manager, "script-message-received::\(name)",
                                                      unsafeBitCast(WebPage.onScriptMessage, to: UnsafeRawPointer.self), box,
                                                      unsafeBitCast(WebPage.onMessageSourceDestroyed, to: Pointer.self), 0)
    }

    func removeMessageHandler(_ name: String) {
        guard let handler = messageHandlers.removeValue(forKey: name), let manager = contentManager else { return }
        wpe.signalHandlerDisconnect(manager, handler)
        wpe.unregisterScriptMessageHandler(manager, name, nil)
    }

    /// A script the page runs on each load, at its start or end.
    func addUserScript(_ source: String, atStart: Bool, mainFrameOnly: Bool) {
        guard let manager = contentManager,
              let script = wpe.userScriptNew(source, mainFrameOnly ? 1 : 0, atStart ? 0 : 1, nil, nil) else { return }
        wpe.userContentManagerAddScript(manager, script)
        wpe.userScriptUnref(script)
    }

    func removeAllUserScripts() {
        if let manager = contentManager { wpe.userContentManagerRemoveAllScripts(manager) }
        addColorSchemeScript()
    }

    private final class MessageSource {
        unowned let page: WebPage
        let name: String
        init(page: WebPage, name: String) { (self.page, self.name) = (page, name) }
    }

    /// script-message-received: the content manager, the message's
    /// JSCValue and the source.
    private static let onScriptMessage: @convention(c) (Pointer?, Pointer?, Pointer?) -> Void = { _, value, data in
        guard let data else { return }
        let source = Unmanaged<MessageSource>.fromOpaque(data).takeUnretainedValue()
        let wpe = source.page.wpe
        var json: String?
        if let value, wpe.valueIsUndefined(value) == 0, let text = wpe.valueToJSON(value, 0) {
            json = String(cString: text)
            wpe.free(text)
        }
        source.page.scriptMessage?(source.name, json)
    }

    private static let onMessageSourceDestroyed: @convention(c) (Pointer?, Pointer?) -> Void = { data, _ in
        if let data { Unmanaged<MessageSource>.fromOpaque(data).release() }
    }

    /// wpe_input_pointer_event: motion (1) or a button (2), in the view's
    /// points, top left first; buttons 1 left, 2 right, 3 middle.
    func pointer(motion: Bool, x: Int32, y: Int32, button: UInt32, pressed: Bool, modifiers: UInt32) {
        var event: (UInt32, UInt32, Int32, Int32, UInt32, UInt32, UInt32) =
            (motion ? 1 : 2, WebPage.milliseconds, x, y, button, pressed ? 1 : 0, modifiers)
        withUnsafeBytes(of: &event) { wpe.viewBackendDispatchPointerEvent(backend, $0.baseAddress!) }
    }

    /// wpe_input_axis_2d_event: a smooth scroll (2, with the 2D flag) by
    /// `dx` and `dy` points, which WebKit takes in device pixels. Of a plain
    /// motion event (1) it reads only the sign, and scrolls a whole line.
    /// Both zero ends the gesture.
    func axis(x: Int32, y: Int32, dx: Double, dy: Double, modifiers: UInt32) {
        var event: (UInt32, UInt32, Int32, Int32, UInt32, Int32, UInt32, Double, Double) =
            (2 | 1 << 16, WebPage.milliseconds, x, y, 0, 0, modifiers, dx * Double(scale), dy * Double(scale))
        withUnsafeBytes(of: &event) { wpe.viewBackendDispatchAxisEvent(backend, $0.baseAddress!) }
    }

    /// wpe_input_keyboard_event: an XKB key symbol, pressed or released.
    func key(symbol: UInt32, hardwareCode: UInt32, pressed: Bool, modifiers: UInt32) {
        var event: (UInt32, UInt32, UInt32, Bool, UInt32) = (WebPage.milliseconds, symbol, hardwareCode, pressed, modifiers)
        withUnsafeBytes(of: &event) { wpe.viewBackendDispatchKeyboardEvent(backend, $0.baseAddress!) }
    }

    private static var milliseconds: UInt32 {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return UInt32(truncatingIfNeeded: Int(time.tv_sec) * 1000 + Int(time.tv_nsec) / 1_000_000)
    }

    deinit {
        if let manager = contentManager {
            for (name, handler) in messageHandlers {
                wpe.signalHandlerDisconnect(manager, handler)
                wpe.unregisterScriptMessageHandler(manager, name, nil)
            }
        }
        for handler in findSignals { wpe.signalHandlerDisconnect(wpe.findController(view), handler) }
        for request in searches { Dispatch.onMain { request.completion(false) } }
        for handler in handlers { wpe.signalHandlerDisconnect(view, handler) }
        WebPage.pages[view] = nil
        // The slot stays, empty, for any frame still on its way.
        slot.pointee = nil
        wpe.objectUnref(view)
        WebPage.count -= 1
    }

    /// Drops the callbacks into the page's view, which has gone, while
    /// something else keeps the page: its frames and events go nowhere.
    func detach() {
        (frame, loadChanged, loadFailed, propertyChanged, decideNavigation, scriptMessage) = (nil, nil, nil, nil, nil, nil)
        extensionMessage = nil
        decideNavigationLater = nil
        schemeRequest = nil
    }

    @discardableResult
    func loadBytes(_ data: UnsafeRawBufferPointer, mimeType: String, encoding: String, baseURI: String) -> Bool {
        guard let bytes = wpe.bytesNew(data.baseAddress, data.count) else { return false }
        defer { wpe.bytesUnref(bytes) }
        wpe.webViewLoadBytes(view, bytes, mimeType, encoding, baseURI)
        return true
    }

    func loadHTML(_ html: String, baseURI: String?) {
        if let baseURI { wpe.webViewLoadHTML(view, html, baseURI) } else { wpe.webViewLoadHTML(view, html, nil) }
    }

    func loadURI(_ uri: String) { wpe.webViewLoadURI(view, uri) }

    var title: String? { wpe.webViewGetTitle(view).map { String(cString: $0) } }
    var uri: String? { wpe.webViewGetURI(view).map { String(cString: $0) } }
    var isLoading: Bool { wpe.webViewIsLoading(view) != 0 }
    var progress: Double { wpe.webViewGetEstimatedLoadProgress(view) }
    var canGoBack: Bool { wpe.webViewCanGoBack(view) != 0 }
    var canGoForward: Bool { wpe.webViewCanGoForward(view) != 0 }
    // WPE has one find controller per view and its signals carry no
    // request ID. Keep only one request in flight so callbacks stay paired.
    private struct FindRequest {
        let text: String
        let options: UInt32
        let completion: (Bool) -> Void
    }
    private var searches: [FindRequest] = []
    private var findSignals: [UInt] = []

    func find(_ text: String, caseSensitive: Bool, backwards: Bool, wraps: Bool,
              completion: @escaping (Bool) -> Void) {
        let controller = wpe.findController(view)
        if findSignals.isEmpty {
            let data = Unmanaged.passUnretained(self).toOpaque()
            findSignals = [
                wpe.signalConnectData(controller, "found-text", unsafeBitCast(Self.foundText, to: UnsafeRawPointer.self), data, nil, 0),
                wpe.signalConnectData(controller, "failed-to-find-text", unsafeBitCast(Self.missingText, to: UnsafeRawPointer.self), data, nil, 0)
            ]
        }
        // WebKitFindOptions: case insensitive, backwards, wrap around.
        let options: UInt32 = (caseSensitive ? 0 : 1) | (backwards ? 8 : 0) | (wraps ? 16 : 0)
        searches.append(FindRequest(text: text, options: options, completion: completion))
        if searches.count == 1 { startFind() }
    }

    private func startFind() {
        let controller = wpe.findController(view)
        while let request = searches.first {
            if request.text.isEmpty || request.text.utf8.contains(0) {
                searches.removeFirst()
                wpe.finishSearch(controller)
                Dispatch.onMain { request.completion(false) }
            } else {
                wpe.search(controller, request.text, request.options, UInt32.max)
                return
            }
        }
    }

    private func completeFind(_ found: Bool) {
        guard !searches.isEmpty else { return }
        let request = searches.removeFirst()
        Dispatch.onMain { request.completion(found) }
        if !searches.isEmpty { startFind() }
    }

    private static let foundText: @convention(c) (Pointer?, UInt32, Pointer) -> Void = { _, _, data in
        Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue().completeFind(true)
    }
    private static let missingText: @convention(c) (Pointer?, Pointer) -> Void = { _, data in
        Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue().completeFind(false)
    }

    func goBack() { wpe.webViewGoBack(view) }
    func goForward() { wpe.webViewGoForward(view) }
    func reload() { wpe.webViewReload(view) }
    func stopLoading() { wpe.webViewStopLoading(view) }

    func setUserAgent(_ agent: String?) {
        guard let settings = wpe.webViewGetSettings(view) else { return }
        if let agent, !agent.isEmpty, agent.utf8.allSatisfy({ (32...126).contains($0) }) {
            wpe.settingsSetUserAgent(settings, agent)
        } else {
            wpe.settingsSetUserAgent(settings, nil)
        }
    }

    /// The view's size in points and its scale, which the next frames have.
    func resize(width: UInt32, height: UInt32, scale: Float) {
        let size = (max(width, 1), max(height, 1))
        if scale != self.scale {
            self.scale = scale
            wpe.viewBackendDispatchSetDeviceScaleFactor(backend, scale)
        }
        guard size != self.size else { return }
        self.size = size
        wpe.viewBackendDispatchSetSize(backend, size.0, size.1)
    }

    /// Runs `script` in the page; `completion` hears its value as JSON (nil
    /// for undefined) or a GError's domain, code and message.
    func evaluate(_ script: String, completion: @escaping (Result<String?, EvaluationError>) -> Void) {
        let box = Unmanaged.passRetained(Evaluation(page: self, completion: completion)).toOpaque()
        wpe.webViewEvaluateJavaScript(view, script, -1, nil, nil, nil, unsafeBitCast(WebPage.onEvaluated, to: Pointer.self), box)
    }

    /// Calls `body` once the page has drawn what it has now: after two of
    /// its animation frames, and a frame's time for that frame to arrive.
    func afterRendering(_ body: @escaping () -> Void) {
        let box = Unmanaged.passRetained(Rendering(body)).toOpaque()
        wpe.webViewCallAsyncJavaScriptFunction(view, "await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))",
                                               -1, nil, nil, nil, nil, unsafeBitCast(WebPage.onRendered, to: Pointer.self), box)
    }

    private final class Rendering {
        let body: () -> Void
        init(_ body: @escaping () -> Void) { self.body = body }
    }

    /// The function's result is not needed; the frame drawn after it is.
    private static let onRendered: @convention(c) (Pointer?, Pointer?, Pointer?) -> Void = { source, result, data in
        guard let data else { return }
        let rendering = Unmanaged<Rendering>.fromOpaque(data).takeRetainedValue()
        if let wpe = WPE.shared, let source, let result {
            var error: Pointer?
            if let value = wpe.webViewCallAsyncJavaScriptFunctionFinish(source, result, &error) { wpe.objectUnref(value) }
            if let error { wpe.errorFree(error) }
        }
        Dispatch.after(nanoseconds: 50_000_000) { rendering.body() }
    }

    /// Runs `script` in the page and waits for it, running GLib's context
    /// meanwhile: a string, number or Boolean value as a string, as
    /// JavaScript's String() makes it; nil for other values and exceptions.
    func evaluateString(_ script: String) -> String? {
        var outcome: String??
        let box = Unmanaged.passRetained(StringEvaluation(page: self) { outcome = $0 }).toOpaque()
        wpe.webViewEvaluateJavaScript(view, script, -1, nil, nil, nil, unsafeBitCast(WebPage.onEvaluatedString, to: Pointer.self), box)
        while outcome == nil { _ = wpe.mainContextIteration(nil, 1) }
        return outcome ?? nil
    }

    private final class StringEvaluation {
        let page: WebPage
        let completion: (String?) -> Void
        init(page: WebPage, completion: @escaping (String?) -> Void) { (self.page, self.completion) = (page, completion) }
    }

    private static let onEvaluatedString: @convention(c) (Pointer?, Pointer?, Pointer?) -> Void = { source, result, data in
        guard let data else { return }
        let evaluation = Unmanaged<StringEvaluation>.fromOpaque(data).takeRetainedValue()
        let wpe = evaluation.page.wpe
        var error: Pointer?
        guard let source, let result, let value = wpe.webViewEvaluateJavaScriptFinish(source, result, &error) else {
            if let error { wpe.errorFree(error) }
            return evaluation.completion(nil)
        }
        defer { wpe.objectUnref(value) }
        guard wpe.valueIsString(value) != 0 || wpe.valueIsNumber(value) != 0 || wpe.valueIsBoolean(value) != 0 else {
            return evaluation.completion(nil)
        }
        let string = wpe.valueToString(value)
        defer { wpe.free(string) }
        evaluation.completion(string.map { String(cString: $0) } ?? "")
    }

    /// decide-policy: navigations ask `decideNavigation`; the rest, and
    /// navigations without it, take WebKit's default.
    private static let onDecidePolicy: @convention(c) (Pointer?, Pointer?, Int32, Pointer?) -> Int32 = { _, decision, type, data in
        guard let data, let decision, type == 0 else { return 0 }    // WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION
        let page = Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue()
        let wpe = page.wpe
        if let later = page.decideNavigationLater, let action = wpe.navigationPolicyDecisionGetNavigationAction(decision) {
            let uri = wpe.navigationActionGetRequest(action).flatMap(wpe.uriRequestGetURI).map { String(cString: $0) } ?? ""
            let modifiers = wpe.navigationActionGetModifiers?(action) ?? 0
            let button = wpe.navigationActionGetMouseButton?(action) ?? 0
            // Kept until answered: WebKit waits for it.
            _ = wpe.objectRef(decision)
            later(uri, wpe.navigationActionGetNavigationType(action), modifiers, button) { allow in
                if allow { wpe.policyDecisionUse(decision) } else { wpe.policyDecisionIgnore(decision) }
                wpe.objectUnref(decision)
            }
            return 1
        }
        guard let decide = page.decideNavigation, let action = wpe.navigationPolicyDecisionGetNavigationAction(decision) else { return 0 }
        let uri = wpe.navigationActionGetRequest(action).flatMap(wpe.uriRequestGetURI).map { String(cString: $0) } ?? ""
        if decide(uri, wpe.navigationActionGetNavigationType(action)) {
            wpe.policyDecisionUse(decision)
        } else {
            wpe.policyDecisionIgnore(decision)
        }
        return 1
    }

    /// Runs `body` as an async function's body, awaiting what it returns;
    /// `completion` hears its value as `evaluate`'s does.
    func callAsync(_ body: String, completion: @escaping (Result<String?, EvaluationError>) -> Void) {
        let box = Unmanaged.passRetained(Evaluation(page: self, completion: completion)).toOpaque()
        wpe.webViewCallAsyncJavaScriptFunction(view, body, -1, nil, nil, nil, nil, unsafeBitCast(WebPage.onCalled, to: Pointer.self), box)
    }

    struct EvaluationError: Error {
        let domain: String, code: Int, message: String
    }

    private final class Evaluation {
        let page: WebPage
        let completion: (Result<String?, EvaluationError>) -> Void
        init(page: WebPage, completion: @escaping (Result<String?, EvaluationError>) -> Void) {
            (self.page, self.completion) = (page, completion)
        }
    }

    // MARK: Callbacks from C

    /// wpe_view_backend_exportable_fdo_client: frames in shared memory only.
    nonisolated(unsafe) private static let client: UnsafeRawPointer = {
        let client = UnsafeMutablePointer<UnsafeRawPointer?>.allocate(capacity: 5)
        client.initialize(repeating: nil, count: 5)
        client[2] = unsafeBitCast(WebPage.onShmBuffer, to: UnsafeRawPointer.self)
        return UnsafeRawPointer(client)
    }()

    /// A frame, to the page in the exportable's slot.
    private static let onShmBuffer: @convention(c) (Pointer?, Pointer?) -> Void = { data, buffer in
        guard let buffer, let page = data?.assumingMemoryBound(to: Pointer?.self).pointee else { return }
        Unmanaged<WebPage>.fromOpaque(page).takeUnretainedValue().receive(buffer)
    }

    private static let onBackendDestroyed: @convention(c) (Pointer?) -> Void = { exportable in
        if let exportable { WPE.shared?.exportableDestroy(exportable) }
    }

    private func receive(_ buffer: Pointer) {
        defer {
            wpe.exportableReleaseShmBuffer(exportable, buffer)
            wpe.exportableFrameComplete(exportable)
        }
        guard let shm = wpe.shmExportedBufferGetShmBuffer(buffer) else { return }
        wpe.shmBufferBeginAccess(shm)
        defer { wpe.shmBufferEndAccess(shm) }
        let width = Int(wpe.shmBufferGetWidth(shm)), height = Int(wpe.shmBufferGetHeight(shm))
        let stride = Int(wpe.shmBufferGetStride(shm))
        guard width > 0, height > 0, let data = wpe.shmBufferGetData(shm) else { return }
        frame?(data, width, height, stride)
    }

    /// user-message-received: the view and the message; true when it is
    /// the extension's and is answered.
    private static let onUserMessage: @convention(c) (Pointer?, Pointer?, Pointer?) -> Int32 = { _, message, data in
        guard let data, let message else { return 0 }
        let page = Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue()
        let wpe = page.wpe
        guard let name = wpe.userMessageGetName(message).map({ String(cString: $0) }), name.hasPrefix("perry."),
              let handle = page.extensionMessage else { return 0 }
        let json = wpe.userMessageGetParameters(message).flatMap { wpe.variantGetString($0, nil) }.map { String(cString: $0) } ?? "{}"
        let reply = handle(name, json) ?? "null"
        if let parameters = reply.withCString({ wpe.variantNewString($0) }),
           let answer = name.withCString({ wpe.userMessageNew($0, parameters) }) {
            wpe.userMessageSendReply(message, answer)
        }
        return 1
    }

    private static let onLoadChanged: @convention(c) (Pointer?, Int32, Pointer?) -> Void = { _, event, data in
        guard let data else { return }
        Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue().loadChanged?(event)
    }

    /// load-failed: the view, the WebKitLoadEvent it failed at, the URI and
    /// the GError; true, as handled.
    private static let onLoadFailed: @convention(c) (Pointer?, Int32, UnsafePointer<CChar>?, Pointer?, Pointer?) -> Int32 = {
        _, event, _, error, data in
        guard let data else { return 1 }
        let page = Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue()
        let described = error.map(page.wpe.error) ?? (domain: "", code: 0, message: "")
        page.loadFailed?(event >= WPE.loadCommitted, described.domain, described.code, described.message)
        return 1
    }

    private static let onNotify: @convention(c) (Pointer?, Pointer?, Pointer?) -> Void = { _, spec, data in
        guard let data, let spec else { return }
        let page = Unmanaged<WebPage>.fromOpaque(data).takeUnretainedValue()
        guard let name = page.wpe.paramSpecGetName(spec) else { return }
        page.propertyChanged?(String(cString: name))
    }

    private static let onEvaluated: @convention(c) (Pointer?, Pointer?, Pointer?) -> Void = { source, result, data in
        finish(source, result, data) { WPE.shared!.webViewEvaluateJavaScriptFinish($0, $1, $2) }
    }

    private static let onCalled: @convention(c) (Pointer?, Pointer?, Pointer?) -> Void = { source, result, data in
        finish(source, result, data) { WPE.shared!.webViewCallAsyncJavaScriptFunctionFinish($0, $1, $2) }
    }

    /// A script's value as JSON (nil for undefined), or its error.
    private static func finish(_ source: Pointer?, _ result: Pointer?, _ data: Pointer?,
                               _ finish: (Pointer, Pointer, UnsafeMutablePointer<Pointer?>) -> Pointer?) {
        guard let data else { return }
        let evaluation = Unmanaged<Evaluation>.fromOpaque(data).takeRetainedValue()
        let wpe = evaluation.page.wpe
        var error: Pointer?
        guard let source, let result, let value = finish(source, result, &error) else {
            let described = error.map(wpe.error) ?? (domain: "", code: 0, message: "")
            if let error { wpe.errorFree(error) }
            evaluation.completion(.failure(EvaluationError(domain: described.domain, code: described.code, message: described.message)))
            return
        }
        defer { wpe.objectUnref(value) }
        if wpe.valueIsUndefined(value) != 0 {
            evaluation.completion(.success(nil))
            return
        }
        let json = wpe.valueToJSON(value, 0)
        defer { wpe.free(json) }
        evaluation.completion(.success(json.map { String(cString: $0) }))
    }

    /// Work besides pages' that waits for GLib's context, on the main queue.
    nonisolated(unsafe) private static var work = 0

    static func beginWork() {
        work += 1
        schedule()
    }

    static func endWork() { work -= 1 }

    /// Runs GLib's context on the main queue, a frame's time apart, while
    /// there are pages or other work.
    private static func schedule() {
        guard !scheduled else { return }
        scheduled = true
        Dispatch.after(nanoseconds: 8_000_000) {
            WebPage.scheduled = false
            WPE.shared?.dispatch()
            WebPage.tick?()
            if WebPage.count > 0 || WebPage.work > 0 { WebPage.schedule() }
        }
    }

    /// Run after each pass of GLib's context: web views follow their sizes.
    nonisolated(unsafe) static var tick: (() -> Void)?
}

/// A page's request for a URL in a scheme the app answers, kept until it is
/// answered, once. One let go unanswered fails, so the page doesn't wait
/// for it. Answers go to WebKit on the main queue, where GLib's context runs.
final class SchemeRequest {
    let url: String
    /// GET, or POST for a form or a fetch with a body.
    let method: String
    var scheme: String { String(url.prefix { $0 != ":" }).lowercased() }
    private let wpe: WPE
    /// WebKit's request, +1, until it is answered.
    private var request: UnsafeMutableRawPointer?

    init(_ wpe: WPE, _ request: UnsafeMutableRawPointer) {
        self.wpe = wpe
        self.request = wpe.objectRef(request)
        url = wpe.uriSchemeRequestGetURI(request).map { String(cString: $0) } ?? ""
        method = wpe.uriSchemeRequestGetHTTPMethod(request).map { String(cString: $0) } ?? "GET"
    }

    deinit {
        guard let request else { return }
        let (wpe, url) = (wpe, url)
        Dispatch.onMain {
            SchemeRequest.fail(wpe, request, "no response for \(url)")
            wpe.objectUnref(request)
        }
    }

    /// Answers with a status, the type of the body, and the body.
    func finish(status: Int, contentType: String?, body: [UInt8]) {
        guard let request = take() else { return }
        defer { wpe.objectUnref(request) }
        guard let bytes = body.withUnsafeBytes({ wpe.bytesNew($0.baseAddress, $0.count) }) else {
            return SchemeRequest.fail(wpe, request, "can't answer \(url)")
        }
        defer { wpe.bytesUnref(bytes) }
        guard let stream = wpe.memoryInputStreamNewFromBytes(bytes) else { return SchemeRequest.fail(wpe, request, "can't answer \(url)") }
        defer { wpe.objectUnref(stream) }
        guard let response = wpe.uriSchemeResponseNew(stream, Int64(body.count)) else {
            return SchemeRequest.fail(wpe, request, "can't answer \(url)")
        }
        defer { wpe.objectUnref(response) }
        wpe.uriSchemeResponseSetStatus(response, UInt32(clamping: status), nil)
        if let contentType { wpe.uriSchemeResponseSetContentType(response, contentType) }
        wpe.uriSchemeRequestFinishWithResponse(request, response)
    }

    /// Fails the request: the page sees a failed load.
    func fail(_ message: String) {
        guard let request = take() else { return }
        defer { wpe.objectUnref(request) }
        SchemeRequest.fail(wpe, request, message)
    }

    private func take() -> UnsafeMutableRawPointer? {
        defer { request = nil }
        return request
    }

    /// WEBKIT_NETWORK_ERROR_FAILED, in WebKitNetworkError's domain.
    private static func fail(_ wpe: WPE, _ request: UnsafeMutableRawPointer, _ message: String) {
        guard let error = wpe.errorNewLiteral(wpe.quarkFromString("WebKitNetworkError"), 399, message) else { return }
        defer { wpe.errorFree(error) }
        wpe.uriSchemeRequestFinishError(request, error)
    }
}
#endif
