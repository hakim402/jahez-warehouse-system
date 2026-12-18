package online.jahez.worker_mobile;

import android.content.Context;
import com.xiaomi.mipush.sdk.MiPushClient;

final class XiaomiRoute {
    static final boolean configured = true;
    static void register(Context context) {
        MiPushClient.registerPush(context, context.getString(R.string.jahez_xiaomi_app_id),
            context.getString(R.string.jahez_xiaomi_app_key));
    }
    static String token(Context context) { return MiPushClient.getRegId(context); }
    static void clear(Context context) {
        MiPushClient.clearNotification(context);
        MiPushClient.unregisterPush(context);
    }
}
