import UIKit
import Flutter

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

// Apps built with the iOS 27 SDK must use scenes. The window, and with it the Flutter engine, only exists once the
// scene connects, so the plugins are registered here and not in the app delegate.
@objc(SceneDelegate) class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    if let controller = window?.rootViewController as? FlutterViewController {
      GeneratedPluginRegistrant.register(with: controller)
    }
  }
}
