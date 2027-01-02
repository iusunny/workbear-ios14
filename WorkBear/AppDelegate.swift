import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var backgroundSessionCompletionHandler: (() -> Void)?
    private var needsGestureUnlock = false
    private var gestureShowing = false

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

    /// 手势解锁页（启动时当根页面用）
    func showGestureUnlock() {
        let vc = GestureLockViewController(mode: .unlock)
        vc.onSuccess = { [weak self] in
            guard let self = self else { return }
            if APIClient.shared.requirePassword {
                self.showLogin()
            } else {
                self.showMain()
            }
        }
        vc.onForgot = { [weak self] in
            self?.forgotGesture()
        }
        window?.rootViewController = vc
    }

    /// 忘了手势：走密码登录，登成功手势自动关掉，不会锁死在外面
    private func forgotGesture() {
        let login = LoginViewController()
        login.onLoggedIn = { [weak self] in
            WBGestureLock.clear()
            self?.showMain()
        }
        window?.rootViewController = login
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // 切到后台再回来，要重新画手势（只在已进群聊时）
        if WBGestureLock.isEnabled, APIClient.shared.isLoggedIn,
           window?.rootViewController is UINavigationController {
            needsGestureUnlock = true
        }
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        guard needsGestureUnlock, !gestureShowing,
              WBGestureLock.isEnabled, APIClient.shared.isLoggedIn,
              let root = window?.rootViewController,
              root is UINavigationController else { return }
        needsGestureUnlock = false
        gestureShowing = true
        var top = root
        while let presented = top.presentedViewController { top = presented }
        let vc = GestureLockViewController(mode: .unlock)
        vc.onSuccess = { [weak self, weak vc] in
            self?.gestureShowing = false
            vc?.dismiss(animated: true, completion: nil)
        }
        vc.onForgot = { [weak self, weak vc] in
            self?.gestureShowing = false
            vc?.dismiss(animated: false) { self?.forgotGesture() }
        }
        top.present(vc, animated: false, completion: nil)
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

/// 启动界面：三张图横向滚动（挥手 / 可爱抱小熊喝咖啡 / 搞笑抱文件跑），
/// 每张停 1 秒自动滚下一张，第三张停满 1 秒自动进群聊/登录；
/// 也能手左右滑，右上角「跳过」一直都在，点跳过立刻进。
/// （系统 LaunchScreen 还是第一张挥手图全屏，接得上不闪）
final class SplashViewController: UIViewController, UIScrollViewDelegate {
    private var routed = false
    private let scrollView = UIScrollView()
    private let pageControl = UIPageControl()
    private let imageNames = ["Splash", "Splash2", "Splash3"]
    private var page = 0
    private var advanceWork: DispatchWorkItem?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.white

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bounces = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.wbPin(to: view)

        for name in imageNames {
            let imageView = UIImageView(image: UIImage(named: name))
            imageView.contentMode = .scaleAspectFill
            imageView.clipsToBounds = true
            scrollView.addSubview(imageView)
        }

        pageControl.numberOfPages = imageNames.count
        pageControl.currentPage = 0
        pageControl.currentPageIndicatorTintColor = WBColor.accent
        pageControl.pageIndicatorTintColor = UIColor.black.withAlphaComponent(0.25)
        pageControl.isUserInteractionEnabled = false
        pageControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageControl)
        NSLayoutConstraint.activate([
            pageControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageControl.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18)
        ])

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

        scheduleAdvance()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = scrollView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        for (index, subview) in scrollView.subviews.enumerated() {
            subview.frame = CGRect(x: CGFloat(index) * size.width, y: 0,
                                   width: size.width, height: size.height)
        }
        scrollView.contentSize = CGSize(width: size.width * CGFloat(imageNames.count),
                                        height: size.height)
        scrollView.setContentOffset(CGPoint(x: CGFloat(page) * size.width, y: 0),
                                    animated: false)
    }

    /// 每张停 1 秒：没到最后一张就滚下一张，最后一张停满就进 App
    private func scheduleAdvance() {
        advanceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.routed else { return }
            if self.page < self.imageNames.count - 1 {
                self.page += 1
                self.pageControl.currentPage = self.page
                let width = self.scrollView.bounds.width
                self.scrollView.setContentOffset(
                    CGPoint(x: CGFloat(self.page) * width, y: 0), animated: true)
                self.scheduleAdvance()
            } else {
                self.route()
            }
        }
        advanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        let width = scrollView.bounds.width
        guard width > 0 else { return }
        page = max(0, min(imageNames.count - 1,
                          Int(round(scrollView.contentOffset.x / width))))
        pageControl.currentPage = page
        // 手滑到哪张，就从这张重新计 1 秒
        scheduleAdvance()
    }

    @objc private func skipTapped() {
        route()
    }

    private func route() {
        guard !routed else { return }
        routed = true
        advanceWork?.cancel()
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        // 开了手势且已登录：先画手势。
        // 有 token 且没开「启用登录密码」：直接进群聊。
        // 没 token（首次）或开了密码开关：先去登录页输密码。
        if APIClient.shared.isLoggedIn && WBGestureLock.isEnabled {
            appDelegate.showGestureUnlock()
        } else if APIClient.shared.isLoggedIn && !APIClient.shared.requirePassword {
            appDelegate.showMain()
        } else {
            appDelegate.showLogin()
        }
    }
}
