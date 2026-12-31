import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var backgroundSessionCompletionHandler: (() -> Void)?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = SplashViewController()
        window.makeKeyAndVisible()
        self.window = window

        NotificationCenter.default.addObserver(
            self, selector: #selector(loggedOut),
            name: .wbLoggedOut, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(unauthorized),
            name: .wbUnauthorized, object: nil)
        return true
    }

    /// 后台下载完成时系统把 App 叫醒，这里接住
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        backgroundSessionCompletionHandler = completionHandler
        _ = DownloadManager.shared
    }

    func showMain() {
        let main = MainViewController()
        let nav = UINavigationController(rootViewController: main)
        nav.navigationBar.tintColor = WBColor.accent
        window?.rootViewController = nav
    }

    func showLogin() {
        let login = LoginViewController()
        login.onLoggedIn = { [weak self] in
            self?.showMain()
        }
        window?.rootViewController = login
    }

    @objc private func loggedOut() {
        showLogin()
    }

    @objc private func unauthorized() {
        // token 过期/被踢：清掉回登录页，别在原地一直报错
        guard APIClient.shared.isLoggedIn else { return }
        APIClient.shared.logout()
        EmployeeStore.shared.stop()
        showLogin()
    }
}

/// 启动界面：站着挥手版形象全屏显示，右上角「跳过」，
/// 不跳过停 2 秒自动进群聊/登录。
/// （系统 LaunchScreen 也是同一张图全屏，接得上不闪）
final class SplashViewController: UIViewController {
    private var routed = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.white

        let imageView = UIImageView(image: UIImage(named: "Splash"))
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)
        imageView.wbPin(to: view)

        let skipButton = UIButton(type: .system)
        skipButton.setTitle("跳过", for: .normal)
        skipButton.titleLabel?.font = UIFont.systemFont(ofSize: 15)
        skipButton.setTitleColor(.white, for: .normal)
        skipButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        skipButton.layer.cornerRadius = 16
        skipButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
        skipButton.addTarget(self, action: #selector(skipTapped), for: .touchUpInside)
        skipButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(skipButton)
        NSLayoutConstraint.activate([
            skipButton.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            skipButton.trailingAnchor.constraint(
                equalTo: view.trailingAnchor, constant: -16),
            skipButton.heightAnchor.constraint(equalToConstant: 32)
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.route()
        }
    }

    @objc private func skipTapped() {
        route()
    }

    private func route() {
        guard !routed else { return }
        routed = true
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        // 有 token 且没开「启用登录密码」：直接进群聊。
        // 没 token（首次）或开了密码开关：先去登录页输密码。
        if APIClient.shared.isLoggedIn && !APIClient.shared.requirePassword {
            appDelegate.showMain()
        } else {
            appDelegate.showLogin()
        }
    }
}
