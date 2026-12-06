// Focus Class Fetcher (KDE) — 1:1 replacement for the GNOME Focus Class Fetcher.
//
// On every focus change, sends the active window's resourceClass to the
// helper over D-Bus. The helper writes it to the focusClassFetcher pipe,
// which the Razer_Mouse_Linux daemon watches. This script never touches
// a file: KWin scripts cannot write files, spawn processes or open
// sockets, so the write is delegated to the helper via callDBus.
//
// Plasma 6 API: workspace.windowActivated fires on focus change (null
// when no window is active), workspace.activeWindow is the focused
// window, window.resourceClass is its WM class / app_id.

var SERVICE = "org.razer.FocusClassFetcher";
var PATH = "/org/razer/FocusClassFetcher";
var INTERFACE = "org.razer.FocusClassFetcher";

function sendFocusClass() {
    var activeWindow = workspace.activeWindow;
    var cls = "";
    if (activeWindow) {
        cls = activeWindow.resourceClass;
        if (cls === undefined || cls === null)
            cls = "";
    }
    callDBus(SERVICE, PATH, INTERFACE, "UpdateFocusClass", cls);
}

workspace.windowActivated.connect(sendFocusClass);
sendFocusClass();
