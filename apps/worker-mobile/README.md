## Staff alert configuration

Worker Mobile uses the authenticated staff inbox on every build. A tap carries a notification UUID. The app reads the inbox item using the current worker session before opening a receipt issue.

### iOS

Enable Push Notifications for the app ID `online.jahez.workerMobile` and sign with a provisioning profile that includes the APNs entitlement. Check the signed entitlement and use the matching APNs environment and topic on the server. The project requests development for Debug and production for Profile and Release. The Requests from office screen offers notification permission when APNs is enabled for the server region. A session created before installation UUID support requires one fresh sign-in. [Apple APNs registration](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns)

### Xiaomi Mainland Android

For the Yiwu build, supply these three Gradle properties in a private user Gradle configuration or build environment. Use the same build command as the standard app.

| Setting | Value |
| --- | --- |
| `JAHEZ_XIAOMI_APP_ID` | Xiaomi client app ID for `online.jahez.worker_mobile` |
| `JAHEZ_XIAOMI_APP_KEY` | Xiaomi client app key for that package |
| `JAHEZ_XIAOMI_CHANNEL_ID` | Notification channel ID configured with the server and approved Xiaomi template |

Setting all three packages the Mainland Mi Push SDK. With all three absent the app builds with the inbox alone on Android. The client requests notification permission before registration and uses the Mainland route on supported Xiaomi, Redmi and POCO devices in the Yiwu warehouse. The server holds the Xiaomi app secret, template ID and APNs signing key. [Xiaomi Android AAR integration](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1544)

### Device pilot

Use synthetic worker accounts in a push-enabled test environment. Record the device, build, network and VPN state. Close the app normally, lock the screen, send a generic staff alert, tap it and verify the current recipient’s receipt and issue. Repeat after changing workers and withdrawing notification permission. Record iOS, Yiwu Wi-Fi and Yiwu mobile data individually. A simulator injection or a VPN-assisted run has a separate result from direct provider delivery on the required networks.
