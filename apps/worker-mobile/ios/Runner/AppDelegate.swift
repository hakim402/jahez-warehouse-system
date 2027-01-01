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
  private var alertOwner: String?
  private var presenting = Set<String>()
  private var openedAlertIds = Set<String>()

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
      case "configure":
        let args = call.arguments as? [String: Any]
        self.alertOwner = args?["owner"] as? String
        if let owner = self.alertOwner, !self.openedAlertIds.isEmpty {
          let key = "staff.seen." + owner
          let seen = UserDefaults.standard.stringArray(forKey: key) ?? []
          UserDefaults.standard.set(Array((seen + Array(self.openedAlertIds)).suffix(512)), forKey: key)
        }
        result(["sound": self.soundEnabled])
      case "sound":
        let args = call.arguments as? [String: Any]
        guard let owner = self.alertOwner, args?["owner"] as? String == owner else { result(nil); return }
        UserDefaults.standard.set(args?["enabled"] as? Bool != false, forKey: "staff.sound." + owner)
        result(nil)
      case "settings":
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        result(nil)
      case "present": self.presentAlert(call.arguments as? [String: Any] ?? [:], result)
      case "register":
        let args = call.arguments as? [String: Any]
        self.registration(ask: args?["ask"] as? Bool == true, generation: self.generation, result)
      case "takeTap":
        let id = self.pendingTap
        self.pendingTap = nil
        result(id)
      case "clear":
        self.generation += 1
        self.alertOwner = nil
        self.presenting.removeAll()
        self.openedAlertIds.removeAll()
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

  private var soundEnabled: Bool {
    guard let owner = alertOwner else { return false }
    return UserDefaults.standard.object(forKey: "staff.sound." + owner) as? Bool ?? true
  }

  private func presentAlert(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let owner = alertOwner, args["owner"] as? String == owner,
          let id = args["id"] as? String, id.count < 160 else { result(nil); return }
    let key = args["dedupe"] as? String ?? id
    let storageKey = "staff.seen." + owner
    var seen = UserDefaults.standard.stringArray(forKey: storageKey) ?? []
    if seen.contains(key) || seen.contains(id) || openedAlertIds.contains(id) || presenting.contains(key) { result(nil); return }
    presenting.insert(key)
    let epoch = generation
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      center.getDeliveredNotifications { delivered in
        DispatchQueue.main.async {
          guard self.generation == epoch, self.alertOwner == owner else {
            self.presenting.remove(key); result(nil); return
          }
          guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            self.presenting.remove(key); result(nil); return
          }
          if delivered.contains(where: { $0.request.content.userInfo["notificationId"] as? String == id }) {
            seen.append(key)
            UserDefaults.standard.set(Array(seen.suffix(512)), forKey: storageKey)
            self.presenting.remove(key); result(nil); return
          }
          let content = UNMutableNotificationContent()
          content.title = args["title"] as? String ?? "Jahez"
          content.body = args["body"] as? String ?? "You have a warehouse update."
          if self.soundEnabled && args["sound"] as? Bool != false { content.sound = .default }
          content.userInfo = ["notificationId": id, "staffLocalOwner": owner]
          let request = UNNotificationRequest(identifier: "staff." + id, content: content, trigger: nil)
          center.add(request) { error in
            DispatchQueue.main.async {
              self.presenting.remove(key)
              if error == nil && self.generation == epoch && self.alertOwner == owner {
                seen.append(key)
                UserDefaults.standard.set(Array(seen.suffix(512)), forKey: storageKey)
              }
              result(nil)
            }
          }
        }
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
#if JAHEZ_PUSH_PREVIEW
          result(["permission": "foreground"])
          return
#else
          if self.deviceToken == nil && !self.registering {
            self.registering = true
            UIApplication.shared.registerForRemoteNotifications()
          }
          var state = ["permission": "allowed"]
          state["token"] = self.deviceToken
          result(state)
#endif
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
          (UUID(uuidString: id) != nil || (id.hasPrefix("order:") && UUID(uuidString: String(id.dropFirst(6))) != nil)) else { return }
    openedAlertIds.insert(id)
    if let owner = alertOwner {
      let key = "staff.seen." + owner
      var seen = UserDefaults.standard.stringArray(forKey: key) ?? []
      seen.append(id)
      UserDefaults.standard.set(Array(seen.suffix(512)), forKey: key)
    }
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
    if let owner = notification.request.content.userInfo["staffLocalOwner"] as? String {
      guard owner == alertOwner else { completionHandler([]); return }
      if #available(iOS 14.0, *) {
        completionHandler(soundEnabled ? [.banner, .list, .sound] : [.banner, .list])
      } else { completionHandler(soundEnabled ? [.alert, .sound] : [.alert]) }
    } else {
      alerts?.invokeMethod("received", arguments: notification.request.content.userInfo["notificationId"])
      completionHandler([])
    }
  }
}
