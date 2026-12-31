import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    let window = (scene as? UIWindowScene)?.windows.first
    StartupWatch.shared.arm(window)
    KeyboardInsetGuard.shared.watch(window)
  }
}
