import UIKit

/// 主界面容器：底下是群聊，左边栏抽屉盖在上面。
/// ☰ 开边栏，点空白（遮罩）收，左滑收，左边缘右滑开。
final class MainViewController: UIViewController {

    private let groupChat = ChatViewController(channel: "group", title: "群聊", isDM: false)
    private let sidebar = SidebarViewController()
    private let dimView = UIView()
    private var sidebarLeading: NSLayoutConstraint!
    private var sidebarOpen = false
    private let sidebarWidth: CGFloat = 300

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "群聊"
        view.backgroundColor = WBColor.chatBackground

        // 群聊是主界面本体，它的导航栏就是容器的导航栏
        groupChat.showMenuButton = true
        groupChat.onMenuTap = { [weak self] in self?.setSidebar(open: true) }
        addChild(groupChat)
        view.addSubview(groupChat.view)
        groupChat.view.wbPin(to: view)
        groupChat.didMove(toParent: self)
        // 把群聊的导航按钮搬到容器上（子 VC 的 navigationItem 不显示）。
        // 2027-01-01 老板截图：标题没人数、右上角只有搜索没三点——就是因为
        // 人数和三点菜单都加在子 VC 上，被容器盖住了。容器这边必须同步：
        // 标题带人数，右上角搜索 + 三点（进外观设置页）。
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "line.horizontal.3"),
            style: .plain, target: self, action: #selector(menuTapped))
        let searchItem = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            style: .plain, target: self, action: #selector(searchTapped))
        let moreItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"),
            style: .plain, target: self, action: #selector(moreTapped))
        navigationItem.rightBarButtonItems = [moreItem, searchItem]
        NotificationCenter.default.addObserver(
            self, selector: #selector(employeesUpdated),
            name: .wbEmployeesUpdated, object: nil)
        updateTitleCount()

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dimView.alpha = 0
        dimView.isHidden = true
        dimView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dimView)
        dimView.wbPin(to: view)
        dimView.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(dimTapped)))

        addChild(sidebar)
        view.addSubview(sidebar.view)
        sidebar.view.translatesAutoresizingMaskIntoConstraints = false
        sidebarLeading = sidebar.view.leadingAnchor.constraint(
            equalTo: view.leadingAnchor, constant: -sidebarWidth)
        NSLayoutConstraint.activate([
            sidebarLeading,
            sidebar.view.topAnchor.constraint(equalTo: view.topAnchor),
            sidebar.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebar.view.widthAnchor.constraint(equalToConstant: sidebarWidth)
        ])
        sidebar.view.layer.shadowColor = UIColor.black.cgColor
        sidebar.view.layer.shadowOpacity = 0.25
        sidebar.view.layer.shadowRadius = 8
        sidebar.didMove(toParent: self)

        // 左滑收边栏
        let swipeClose = UISwipeGestureRecognizer(target: self, action: #selector(swipeClosed))
        swipeClose.direction = .left
        sidebar.view.addGestureRecognizer(swipeClose)

        // 左边缘右滑开边栏
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgePanned))
        edge.edges = .left
        view.addGestureRecognizer(edge)

        sidebar.onSelectGroup = { [weak self] in
            self?.setSidebar(open: false)
        }
        sidebar.onSelectEmployee = { [weak self] employee in
            guard let self = self else { return }
            self.setSidebar(open: false)
            let dm = ChatViewController(channel: "dm:" + employee.name,
                                        title: employee.name, isDM: true)
            self.navigationController?.pushViewController(dm, animated: true)
        }
        sidebar.onSelectLibrary = { [weak self] in
            self?.pushFromSidebar(LibraryViewController())
        }
        sidebar.onSelectDownloads = { [weak self] in
            self?.pushFromSidebar(DownloadsViewController())
        }
        sidebar.onSelectFavorites = { [weak self] in
            guard let self = self else { return }
            let vc = FavoritesViewController()
            vc.onSelectFavorite = { [weak self] item in
                guard let self = self else { return }
                if item.channel == "group" {
                    self.navigationController?.popToViewController(self, animated: true)
                    self.groupChat.focusOnMessage(id: item.messageId, query: nil)
                } else {
                    let dm = ChatViewController(
                        channel: item.channel, title: item.channelTitle, isDM: true)
                    dm.focusMessageId = item.messageId
                    self.navigationController?.pushViewController(dm, animated: true)
                }
            }
            self.pushFromSidebar(vc)
        }
        sidebar.onSelectBoard = { [weak self] in
            self?.pushFromSidebar(BoardViewController())
        }
        sidebar.onSelectRules = { [weak self] in
            self?.pushFromSidebar(RulesViewController())
        }
        sidebar.onSelectSettings = { [weak self] in
            self?.pushFromSidebar(SettingsViewController())
        }

        EmployeeStore.shared.start()
        _ = DownloadManager.shared   // 提前建好下载队列，接上后台任务
    }

    private func pushFromSidebar(_ vc: UIViewController) {
        setSidebar(open: false)
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func menuTapped() { setSidebar(open: !sidebarOpen) }
    @objc private func dimTapped() { setSidebar(open: false) }
    @objc private func swipeClosed() { setSidebar(open: false) }

    @objc private func edgePanned(_ gesture: UIScreenEdgePanGestureRecognizer) {
        if gesture.state == .ended || gesture.state == .recognized {
            setSidebar(open: true)
        }
    }

    func setSidebar(open: Bool) {
        // 已经是这个状态就别重复跑动画/刷新，免得手势连触发把界面卡住
        if open == sidebarOpen && (open || dimView.isHidden) {
            if open { sidebar.sidebarWillOpen() }
            return
        }
        sidebarOpen = open
        if open {
            sidebar.sidebarWillOpen()
            dimView.isHidden = false
            view.bringSubviewToFront(dimView)
            view.bringSubviewToFront(sidebar.view)
        }
        sidebarLeading.constant = open ? 0 : -sidebarWidth
        UIView.animate(withDuration: 0.28, delay: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction],
                       animations: {
            self.view.layoutIfNeeded()
            self.dimView.alpha = open ? 1 : 0
        }) { _ in
            // 动画被打断/状态已变时别把遮罩状态写错：
            // 关着才藏遮罩，开着保持；刷新员工等动画完再做，
            // 不跟开边栏动画抢主线程（以前一开就刷，打开像死了）。
            if !self.sidebarOpen { self.dimView.isHidden = true }
            if self.sidebarOpen { EmployeeStore.shared.refresh() }
        }
    }

    /// 群聊标题：大标题「群聊」，下面小字「N位成员」（员工 + 老板自己），
    /// 名单变了跟着变。title 本身保留人数，返回按钮上还看得见。
    private func updateTitleCount() {
        let n = EmployeeStore.shared.employees.count
        title = n > 0 ? "群聊（\(n + 1)）" : "群聊"
        navigationItem.titleView = wbTitleView(
            title: "群聊", subtitle: n > 0 ? "\(n + 1)位成员" : "")
    }

    @objc private func employeesUpdated() { updateTitleCount() }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateTitleCount()
        // 从别的页回来时把边栏/遮罩状态对齐：动画被 push 打断过
        // 遮罩可能还盖着，群聊点什么都没反应，像死了。
        if !sidebarOpen {
            sidebarLeading.constant = -sidebarWidth
            dimView.alpha = 0
            dimView.isHidden = true
        }
    }

    /// 右上角三点：转给群聊页，打开外观设置页
    @objc private func moreTapped() { groupChat.moreTapped() }

    @objc private func searchTapped() {
        // 群聊里搜只搜群聊；点词条回到群聊定位到那条
        let vc = SearchViewController(channel: "group", scopeTitle: "群聊")
        vc.onSelectMessage = { [weak self] msg, query in
            guard let self = self else { return }
            self.navigationController?.popToViewController(self, animated: true)
            self.groupChat.focusOnMessage(id: msg.id, query: query)
        }
        navigationController?.pushViewController(vc, animated: true)
    }
}
