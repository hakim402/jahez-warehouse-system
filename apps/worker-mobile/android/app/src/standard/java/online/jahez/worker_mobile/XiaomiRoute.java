package online.jahez.worker_mobile;

import android.content.Context;

// International or unconfigured builds use the authenticated inbox.
final class XiaomiRoute {
    static final boolean configured = false;
    static void register(Context context) {}
    static String token(Context context) { return null; }
    static void clear(Context context) {}
}
