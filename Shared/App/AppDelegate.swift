import UIKit

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // 순서가 중요하다: 파일 기록을 먼저 열어야 그 뒤 로그가 남는다.
        DiagFileSink.shared.start()
        DiagWebDAVSink.shared.start()
        DiagLog.info(.lifecycle, "app launch", detail: "app=\(AppProfile.current.name) screenScale=\(UIScreen.main.scale)")
        FontBook.register()
        KeyRouter.shared.start()
        AppKeyboard.install()
        GCMouseProbe.shared.start()
        PointerController.shared.start()
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.overrideUserInterfaceStyle = .dark
        w.tintColor = AppProfile.current.accent
        // 메뉴 글자는 흰색(한글 앱과 같다). 강조색 글자는 회색 판 위에서 멀리서 읽기 어렵다.
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = .white
        let nav = UINavigationController(rootViewController: HomeViewController())
        nav.setNavigationBarHidden(true, animated: false)
        w.rootViewController = nav
        w.makeKeyAndVisible()
        window = w
        Autopilot.startIfAsked()
        TestPort.startIfAsked()
        return true
    }
    func applicationDidEnterBackground(_ a: UIApplication) { DiagLog.info(.lifecycle, "app background", detail: "footprintMB=\(DiagScreenViewController.footprintMB())") }
    func applicationWillTerminate(_ a: UIApplication) { DiagLog.info(.lifecycle, "app terminate", detail: "footprintMB=\(DiagScreenViewController.footprintMB())") }
}
