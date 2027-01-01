import CommonCrypto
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
    let infoChannel = FlutterMethodChannel(name: "online.jahez.worker/app-info",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    infoChannel.setMethodCallHandler { call, result in
      guard call.method == "read" else { result(FlutterMethodNotImplemented); return }
      result(["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
              "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""])
    }
    let pinChannel = FlutterMethodChannel(name: "online.jahez.worker/quick-pin",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    pinChannel.setMethodCallHandler(Self.deriveQuickPin)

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

  private static func deriveQuickPin(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "derive" else { result(FlutterMethodNotImplemented); return }
    guard let args = call.arguments as? [String: Any],
          let pin = args["pin"] as? String, pin.utf8.count == 6,
          pin.utf8.allSatisfy({ (48...57).contains($0) }),
          let salt = args["salt"] as? FlutterStandardTypedData, salt.data.count == 16,
          let rounds = args["rounds"] as? UInt32, rounds == 600_000 else {
      result(FlutterError(code: "quick_pin_parameters", message: nil, details: nil))
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      var key = [UInt8](repeating: 0, count: 32)
      let status = salt.data.withUnsafeBytes { saltBytes in
        pin.withCString { password in
          CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, 6,
            saltBytes.bindMemory(to: UInt8.self).baseAddress, 16,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &key, 32)
        }
      }
      let reply = status == kCCSuccess
        ? FlutterStandardTypedData(bytes: Data(key))
        : nil
      DispatchQueue.main.async {
        if let reply { result(reply) }
        else { result(FlutterError(code: "quick_pin_key", message: nil, details: nil)) }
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
