import Flutter
import UIKit

/// Flutter lays the composer out on its own copy of the keyboard's height, kept
/// only from the keyboard notifications it accepts (it drops a show or resize
/// that UIKit marks as another app's, and one that reads as a floating keyboard).
/// A stale copy is never revisited: the composer floats mid-screen or sits under
/// the keyboard until the next keyboard move, coming back to the app included.
/// UIKit's keyboard layout guide is kept by the system, so once the keyboard is
/// still the engine is handed the guide's height where the two differ.
final class KeyboardInsetGuard: NSObject {
  static let shared = KeyboardInsetGuard()

  // FlutterViewController's own notification handler and inset; not public API,
  // so without them this does nothing.
  private static let handler = Selector(("keyboardWillChangeFrame:"))
  private static let engineInset = "physicalViewInsetBottom"

  private weak var window: UIWindow?
  private var observing = false
  private var moving = false

  func watch(_ window: UIWindow?) {
    self.window = window
    if !observing {
      observing = true
      let center = NotificationCenter.default
      for name in [
        UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification,
        UIResponder.keyboardWillChangeFrameNotification,
      ] {
        center.addObserver(self, selector: #selector(willMove), name: name, object: nil)
      }
      for name in [
        UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidHideNotification,
        UIResponder.keyboardDidChangeFrameNotification,
      ] {
        center.addObserver(self, selector: #selector(didMove), name: name, object: nil)
      }
    }
    // A keyboard that was moving as the app left may never have reported its end.
    moving = false
    settle()
  }

  @objc private func willMove() { moving = true }

  @objc private func didMove() {
    moving = false
    settle()
  }

  /// Compared only once the keyboard is still: mid-animation the engine is
  /// rightly between two heights, and snapping it there would jerk the page.
  private func settle() {
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(check), object: nil)
    perform(#selector(check), with: nil, afterDelay: 0.3)
  }

  @objc private func check() {
    // In the background the guide describes the app switcher's snapshot, not a keyboard.
    guard !moving, UIApplication.shared.applicationState == .active,
      let flutter = window?.rootViewController as? FlutterViewController,
      let view = flutter.viewIfLoaded, let screen = view.window?.screen,
      flutter.responds(to: Self.handler), flutter.responds(to: Selector(Self.engineInset)),
      let engine = flutter.value(forKey: Self.engineInset) as? CGFloat
    else { return }
    let real = Self.inset(
      viewHeight: view.bounds.height, guideTop: view.keyboardLayoutGuide.layoutFrame.minY,
      safeBottom: view.safeAreaInsets.bottom)
    guard Self.stale(engine: engine, real: real * screen.scale) else { return }
    // The engine reads the inset as the part of this frame over its view, and an
    // empty frame as a hidden keyboard.
    let top = view.convert(view.bounds, to: screen.coordinateSpace).maxY - real
    let frame = CGRect(x: 0, y: top, width: screen.bounds.width, height: max(0, screen.bounds.height - top))
    flutter.perform(
      Self.handler,
      with: NSNotification(
        name: UIResponder.keyboardWillChangeFrameNotification, object: nil,
        userInfo: [
          UIResponder.keyboardFrameEndUserInfoKey: NSValue(cgRect: frame),
          UIResponder.keyboardIsLocalUserInfoKey: true,
          UIResponder.keyboardAnimationDurationUserInfoKey: 0.0,
        ]))
  }

  /// The keyboard's height over the view, in points. With no docked keyboard the
  /// guide rests on the bottom safe area, which is not a keyboard.
  static func inset(viewHeight: CGFloat, guideTop: CGFloat, safeBottom: CGFloat) -> CGFloat {
    let height = viewHeight - guideTop
    return height > safeBottom + 1 ? height : 0
  }

  /// Both in physical pixels; a pixel of rounding is not a stale inset.
  static func stale(engine: CGFloat, real: CGFloat) -> Bool {
    abs(engine - real) > 1
  }
}
