package dev.perry.app;

import android.app.Activity;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.JsPromptResult;
import android.webkit.JsResult;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.RelativeLayout;

import java.io.ByteArrayInputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import org.libsdl.app.SDLActivity;

/**
 * Android's WebView for Perry's WKWebView: one WebView per Perry page, placed over the SDL
 * surface at the NSView's frame. Perry's Swift (WebPageAndroid.swift) calls {@link #call} from its
 * own thread; the work runs on the UI thread. What the pages do goes back through {@link #event},
 * which libmain.so forwards to Swift.
 *
 * The view host is place() and remove(): an android.view.View over the SDL surface at a rectangle
 * in pixels. A general host for native views can replace those two without touching the rest.
 */
public final class PerryWebViews {
    // Calls, from Swift.
    static final int CREATE = 1, DESTROY = 2, LOAD_URL = 3, LOAD_HTML = 4, LOAD_DATA = 5, RELOAD = 6, STOP = 7,
        BACK = 8, FORWARD = 9, EVALUATE = 10, PLACE = 11, USER_AGENT = 12, ADD_HANDLER = 13, REMOVE_HANDLER = 14,
        ADD_SCRIPT = 15, CLEAR_SCRIPTS = 16, SCHEME = 17, ALLOW = 18, DIALOG = 19, SCHEME_RESPONSE = 20, CLEAR_DATA = 21,
        SET_COOKIE = 22, GET_COOKIE = 23, JAVASCRIPT = 24, BACKGROUND = 25, LOAD_FILE = 28;
    // Events, to Swift.
    static final int STATE = 1, STARTED = 2, COMMITTED = 3, FINISHED = 4, FAILED = 5, MESSAGE = 6, EVALUATED = 7,
        DECIDE = 8, ALERT = 9, CONFIRM = 10, PROMPT = 11, SCHEME_REQUEST = 12, NEW_WINDOW = 13, CLOSED = 14, COOKIES = 15;

    private static final Handler ui = new Handler(Looper.getMainLooper());
    private static final Map<Long, Page> pages = new ConcurrentHashMap<>();
    private static final Map<Long, Pending> pending = new ConcurrentHashMap<>();

    static native void event(long page, int kind, String a, String b, long n);

    /** Called from any thread; the work goes to the UI thread. */
    public static void call(final int op, final long id, final String a, final String b, final long n, final byte[] bytes) {
        if (op == SCHEME_RESPONSE) {
            Pending p = pending.get(n);
            if (p != null) {
                p.status = b == null ? 200 : Integer.parseInt(b);
                p.mime = a;
                p.body = bytes == null ? new byte[0] : bytes;
                p.latch.countDown();
            }
            return;
        }
        ui.post(new Runnable() {
            @Override public void run() {
                try {
                    perform(op, id, a, b, n, bytes);
                } catch (Throwable t) {
                    android.util.Log.e("Perry", "web view call " + op + " failed", t);
                }
            }
        });
    }

    private static final class Pending {
        final CountDownLatch latch = new CountDownLatch(1);
        int status = 500;
        String mime = "text/plain";
        byte[] body = new byte[0];
    }

    private static long nextRequest = 1;
    private static synchronized long newRequest() { return nextRequest++; }

    // MARK: The view host

    private static ViewGroup layout() {
        View content = SDLActivity.getContentView();
        return content instanceof ViewGroup ? (ViewGroup) content : null;
    }

    /** Puts a view over the SDL surface at a rectangle in pixels, and shows or hides it. */
    static void place(View view, int x, int y, int width, int height, boolean visible) {
        ViewGroup layout = layout();
        if (layout == null) return;
        ViewGroup.LayoutParams params;
        if (layout instanceof RelativeLayout) {
            RelativeLayout.LayoutParams p = new RelativeLayout.LayoutParams(width, height);
            p.leftMargin = x;
            p.topMargin = y;
            params = p;
        } else {
            FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(width, height);
            p.leftMargin = x;
            p.topMargin = y;
            params = p;
        }
        if (view.getParent() != layout) {
            layout.addView(view, params);
        } else {
            view.setLayoutParams(params);
        }
        view.setVisibility(visible ? View.VISIBLE : View.INVISIBLE);
    }

    static void remove(View view) {
        if (view.getParent() instanceof ViewGroup) ((ViewGroup) view.getParent()).removeView(view);
    }

    // MARK: A page

    static final class Page {
        final long id;
        final WebView view;
        final Set<String> handlers = new HashSet<>();
        final List<String[]> scripts = new ArrayList<>();   // {source, "start" or "end"}
        final Set<String> schemes = new HashSet<>();
        final Set<String> allowed = new HashSet<>();
        final Map<Long, JsResult> dialogs = new HashMap<>();
        final Map<Long, JsPromptResult> prompts = new HashMap<>();
        String lastState = "";
        boolean loading;

        Page(long id, WebView view) { this.id = id; this.view = view; }

        /** Sends the page's URL, title, history and progress when any has changed. */
        void state() {
            String url = view.getUrl(), title = view.getTitle();
            long flags = (view.canGoBack() ? 1 : 0) | (view.canGoForward() ? 2 : 0) | (loading ? 4 : 0) | ((long) view.getProgress() << 8);
            String key = url + "\u0000" + title + "\u0000" + flags;
            if (key.equals(lastState)) return;
            lastState = key;
            event(id, STATE, url, title, flags);
        }

        /** The script that makes window.webkit.messageHandlers[name].postMessage() reach Swift. */
        String bootstrap() {
            if (handlers.isEmpty()) return "";
            StringBuilder s = new StringBuilder("(function(){if(window.__perryBooted)return;window.__perryBooted=true;");
            s.append("var w=window.webkit=window.webkit||{};var m=w.messageHandlers=w.messageHandlers||{};");
            for (String name : handlers) {
                String quoted = quote(name);
                s.append("m[").append(quoted).append("]={postMessage:function(b){var j=JSON.stringify(b);")
                    .append("__perryWK.post(").append(quoted).append(",j===undefined?'':j);}};");
            }
            return s.append("})();").toString();
        }

        String scripts(boolean start) {
            StringBuilder s = new StringBuilder();
            for (String[] script : scripts) {
                if (script[1].equals(start ? "start" : "end")) {
                    s.append("try{").append(script[0]).append("\n}catch(e){console.error(e);}\n");
                }
            }
            return s.toString();
        }

        String startScripts() {
            String start = scripts(true);
            return start.isEmpty() ? "" : "(function(){if(window.__perryStarted)return;window.__perryStarted=true;" + start + "})();";
        }

        void run(String code) {
            if (!code.isEmpty()) view.evaluateJavascript(code, null);
        }
    }

    static String quote(String s) {
        StringBuilder b = new StringBuilder("\"");
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '"' || c == '\\') b.append('\\').append(c);
            else if (c == '\n') b.append("\\n");
            else if (c == '\r') b.append("\\r");
            else if (c == ' ') b.append("\\u2028");
            else if (c == ' ') b.append("\\u2029");
            else if (c < 32) b.append(String.format("\\u%04x", (int) c));
            else b.append(c);
        }
        return b.append('"').toString();
    }

    /** The page's script interface: window.__perryWK. */
    static final class Bridge {
        final Page page;
        Bridge(Page page) { this.page = page; }
        @JavascriptInterface public void post(String name, String json) {
            if (page.handlers.contains(name)) event(page.id, MESSAGE, name, json, 0);
        }
    }

    private static void perform(int op, long id, String a, String b, long n, byte[] bytes) {
        if (op == CREATE) {
            create(id, a);
            return;
        }
        if (op == CLEAR_DATA) {
            CookieManager.getInstance().removeAllCookies(null);
            Page any = pages.get(id);
            if (any != null) { any.view.clearCache(true); any.view.clearHistory(); }
            return;
        }
        if (op == SET_COOKIE) {
            CookieManager.getInstance().setCookie(a, b);
            CookieManager.getInstance().flush();
            return;
        }
        if (op == GET_COOKIE) {
            String cookies = CookieManager.getInstance().getCookie(a);
            event(0, COOKIES, a, cookies == null ? "" : cookies, n);
            return;
        }
        final Page page = pages.get(id);
        if (page == null) return;
        WebView view = page.view;
        switch (op) {
            case DESTROY:
                pages.remove(id);
                remove(view);
                view.stopLoading();
                view.destroy();
                break;
            case LOAD_URL: view.loadUrl(a); break;
            case LOAD_FILE:
                view.getSettings().setAllowFileAccess(true);
                view.getSettings().setAllowFileAccessFromFileURLs(true);
                view.loadUrl(a);
                break;
            case LOAD_HTML: {
                // The page's scripts go ahead of the document's own, in a script before it.
                String code = page.bootstrap() + page.startScripts();
                String head = code.isEmpty() ? "" : "<script>" + code.replace("</", "<\\/") + "</script>";
                view.loadDataWithBaseURL(a, head + b, "text/html", "UTF-8", null);
                break;
            }
            case LOAD_DATA: {
                // a: the base URL, b: the type, a newline and the encoding.
                String[] type = b.split("\n", 2);
                String encoding = type.length > 1 && !type[1].isEmpty() ? type[1] : "UTF-8";
                if (type[0].startsWith("text/") || type[0].contains("xml") || type[0].contains("json")) {
                    try {
                        view.loadDataWithBaseURL(a, new String(bytes, encoding), type[0], encoding, null);
                        break;
                    } catch (java.io.UnsupportedEncodingException e) { }
                }
                view.loadDataWithBaseURL(a, android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP), type[0], "base64", null);
                break;
            }
            case RELOAD: view.reload(); break;
            case STOP: view.stopLoading(); break;
            case BACK: view.goBack(); break;
            case FORWARD: view.goForward(); break;
            case EVALUATE: {
                final long token = n;
                final long pageId = id;
                view.evaluateJavascript(a, new android.webkit.ValueCallback<String>() {
                    @Override public void onReceiveValue(String value) { event(pageId, EVALUATED, value, null, token); }
                });
                break;
            }
            case PLACE: {
                // a: "x,y,width,height,visible" in pixels.
                String[] f = a.split(",");
                place(view, Integer.parseInt(f[0]), Integer.parseInt(f[1]), Integer.parseInt(f[2]), Integer.parseInt(f[3]), f[4].equals("1"));
                break;
            }
            case USER_AGENT: view.getSettings().setUserAgentString(a == null || a.isEmpty() ? null : a); break;
            case JAVASCRIPT: view.getSettings().setJavaScriptEnabled(n != 0); break;
            case BACKGROUND: view.setBackgroundColor((int) n); break;
            case ADD_HANDLER: page.handlers.add(a); break;
            case REMOVE_HANDLER: page.handlers.remove(a); break;
            case ADD_SCRIPT: page.scripts.add(new String[] { a, b }); break;
            case CLEAR_SCRIPTS: page.scripts.clear(); break;
            case SCHEME: page.schemes.add(a); break;
            case ALLOW: page.allowed.add(a); view.loadUrl(a); break;
            case DIALOG: {
                JsResult r = page.dialogs.remove(n);
                JsPromptResult p = page.prompts.remove(n);
                boolean ok = "1".equals(b);
                if (p != null) { if (ok) p.confirm(a == null ? "" : a); else p.cancel(); }
                else if (r != null) { if (ok) r.confirm(); else r.cancel(); }
                break;
            }
            default: break;
        }
    }

    private static void create(final long id, String agent) {
        Activity activity = SDLActivity.getContext();
        WebView view = new WebView(activity);
        final Page page = new Page(id, view);
        pages.put(id, page);
        WebSettings s = view.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setSupportMultipleWindows(true);
        s.setJavaScriptCanOpenWindowsAutomatically(true);
        s.setMediaPlaybackRequiresUserGesture(true);
        s.setAllowFileAccess(true);
        view.addJavascriptInterface(new Bridge(page), "__perryWK");
        view.setVisibility(View.INVISIBLE);
        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(view, true);
        view.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest request) {
                String url = request.getUrl().toString();
                if (!request.isForMainFrame()) return false;
                if (page.allowed.remove(url)) return false;
                // The app decides on its own thread: the load is held back, and goes ahead if it allows it.
                event(id, DECIDE, url, request.hasGesture() ? "link" : "other", 0);
                return true;
            }
            @Override public void onPageStarted(WebView v, String url, Bitmap favicon) {
                page.loading = true;
                page.state();
                event(id, STARTED, url, null, 0);
                page.run(page.bootstrap());
            }
            @Override public void onPageCommitVisible(WebView v, String url) {
                page.run(page.bootstrap() + page.startScripts());
                event(id, COMMITTED, url, null, 0);
            }
            @Override public void onPageFinished(WebView v, String url) {
                page.loading = false;
                page.run(page.bootstrap() + page.startScripts() + page.scripts(false));
                page.state();
                event(id, FINISHED, url, null, 0);
            }
            @Override public void doUpdateVisitedHistory(WebView v, String url, boolean isReload) { page.state(); }
            @Override public void onReceivedError(WebView v, WebResourceRequest request, WebResourceError error) {
                if (request.isForMainFrame()) {
                    event(id, FAILED, error.getDescription().toString(), request.getUrl().toString(), error.getErrorCode());
                }
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest request) {
                Uri uri = request.getUrl();
                String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase();
                if (!page.schemes.contains(scheme)) return null;
                // The app answers on its own thread; this one, the network's, waits for it.
                long token = newRequest();
                Pending p = new Pending();
                pending.put(token, p);
                event(id, SCHEME_REQUEST, uri.toString(), request.getMethod(), token);
                try {
                    if (!p.latch.await(30, TimeUnit.SECONDS)) p.status = 504;
                } catch (InterruptedException e) {
                    p.status = 500;
                }
                pending.remove(token);
                String type = p.mime == null ? "application/octet-stream" : p.mime;
                String mime = type.split(";")[0].trim();
                String encoding = null;
                int charset = type.toLowerCase().indexOf("charset=");
                if (charset >= 0) encoding = type.substring(charset + 8).trim();
                Map<String, String> headers = new HashMap<>();
                headers.put("Access-Control-Allow-Origin", "*");
                return new WebResourceResponse(mime, encoding, p.status, p.status == 200 ? "OK" : "Error", headers, new ByteArrayInputStream(p.body));
            }
        });
        view.setWebChromeClient(new WebChromeClient() {
            @Override public void onProgressChanged(WebView v, int progress) { page.state(); }
            @Override public void onReceivedTitle(WebView v, String title) { page.state(); }
            @Override public boolean onJsAlert(WebView v, String url, String message, JsResult result) {
                long token = newRequest();
                page.dialogs.put(token, result);
                event(id, ALERT, message, url, token);
                return true;
            }
            @Override public boolean onJsConfirm(WebView v, String url, String message, JsResult result) {
                long token = newRequest();
                page.dialogs.put(token, result);
                event(id, CONFIRM, message, url, token);
                return true;
            }
            @Override public boolean onJsPrompt(WebView v, String url, String message, String value, JsPromptResult result) {
                long token = newRequest();
                page.prompts.put(token, result);
                event(id, PROMPT, message, (value == null ? "" : value), token);
                return true;
            }
            @Override public boolean onCreateWindow(WebView v, boolean dialog, final boolean userGesture, android.os.Message resultMsg) {
                // window.open: a WebView with no page of its own learns the URL, which Swift passes to the app's
                // UI delegate to make a web view for.
                final long token = newRequest();
                final WebView probe = new WebView(v.getContext());
                probe.setWebViewClient(new WebViewClient() {
                    private boolean sent;
                    private void found(WebView w, String url) {
                        if (sent || url == null || url.equals("about:blank")) return;
                        sent = true;
                        event(id, NEW_WINDOW, url, userGesture ? "1" : "0", token);
                        w.stopLoading();
                        ui.post(new Runnable() { @Override public void run() { probe.destroy(); } });
                    }
                    @Override public boolean shouldOverrideUrlLoading(WebView w, WebResourceRequest request) {
                        found(w, request.getUrl().toString());
                        return true;
                    }
                    @Override public void onPageStarted(WebView w, String url, Bitmap favicon) { found(w, url); }
                });
                ((WebView.WebViewTransport) resultMsg.obj).setWebView(probe);
                resultMsg.sendToTarget();
                return true;
            }
            @Override public void onCloseWindow(WebView w) { event(id, CLOSED, null, null, 0); }
        });
        if (agent != null && !agent.isEmpty()) s.setUserAgentString(agent);
    }
}
