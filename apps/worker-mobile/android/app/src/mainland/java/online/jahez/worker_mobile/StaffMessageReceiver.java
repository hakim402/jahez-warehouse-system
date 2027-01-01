package online.jahez.worker_mobile;

import android.content.Context;
import com.xiaomi.mipush.sdk.*;

public final class StaffMessageReceiver extends PushMessageReceiver {
    @Override public void onReceiveRegisterResult(Context context, MiPushCommandMessage result) {
        if (MiPushClient.COMMAND_REGISTER.equals(result.getCommand()) && result.getResultCode() == 0) {
            MainActivity.signal("tokenChanged");
        }
    }
    @Override public void onNotificationMessageArrived(Context context, MiPushMessage message) {
        String id = null;
        try {
            String content = message.getContent();
            if (content != null) id = new org.json.JSONObject(content).optString("notificationId", null);
        }
        catch (org.json.JSONException ignored) { }
        MainActivity.received(id);
    }
    // The configured template opens MainActivity through the package-scoped intent.
}
