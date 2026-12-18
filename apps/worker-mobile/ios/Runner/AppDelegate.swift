import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var alerts: FlutterMethodChannel?
  private var deviceToken: String?
  private var pendingTap: String?
  private var registering = false
  private var generation = 0

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "online.jahez.worker/staff-alerts",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    alerts = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "register":
        let args = call.arguments as? [String: Any]
        self.registration(ask: args?["ask"] as? Bool == true, generation: self.generation, result)
      case "takeTap":
        let id = self.pendingTap
        self.pendingTap = nil
        result(id)
      case "clear":
        self.generation += 1
        if self.pendingTap != nil { self.pendingTap = "" }
        self.deviceToken = nil
        self.registering = false
        UIApplication.shared.unregisterForRemoteNotifications()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func registration(ask: Bool, generation: Int, _ result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      DispatchQueue.main.async {
        guard self.generation == generation else { result(nil); return }
        switch settings.authorizationStatus {
        case .notDetermined where ask:
          center.requestAuthorization(options: [.alert, .sound, .badge]) { _, error in
            guard error == nil else {
              DispatchQueue.main.async { result(FlutterError(code: "permission", message: nil, details: nil)) }
              return
            }
            self.registration(ask: false, generation: generation, result)
          }
        case .authorized, .provisional, .ephemeral:
          if self.deviceToken == nil && !self.registering {
            self.registering = true
            UIApplication.shared.registerForRemoteNotifications()
          }
          var state = ["permission": "allowed"]
          state["token"] = self.deviceToken
          result(state)
        case .notDetermined: result(["permission": "unasked"])
        default:
          self.deviceToken = nil
          self.registering = false
          UIApplication.shared.unregisterForRemoteNotifications()
          result(["permission": "denied"])
        }
      }
    }
  }

  override func application(_ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: token)
    guard registering || deviceToken != nil else { return }
    registering = false
    let value = token.map { String(format: "%02x", $0) }.joined()
    if value != deviceToken {
      deviceToken = value
      alerts?.invokeMethod("tokenChanged", arguments: nil)
    }
  }

  override func application(_ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error) {
    registering = false
    deviceToken = nil
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  func recordTap(_ response: UNNotificationResponse) {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
          let id = response.notification.request.content.userInfo["notificationId"] as? String,
          UUID(uuidString: id) != nil else { return }
    pendingTap = id
    alerts?.invokeMethod("tap", arguments: nil)
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    recordTap(response)
    completionHandler()
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter,
    willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    alerts?.invokeMethod("received", arguments: nil)
    completionHandler([])
  }
}
