import UIKit

/// 左边栏定版：顶部群聊入口，中间员工卡片往下滑（周额/额外X亿/视频✅❌完整），
/// 下载/看板/规则/设置固定底部一排。长按员工卡片换头像，点员工进 DM。
final class SidebarViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    var onSelectGroup: (() -> Void)?
    var onSelectLibrary: (() -> Void)?
    var onSelectEmployee: ((Employee) -> Void)?
    var onSelectDownloads: (() -> Void)?
    var onSelectFavorites: (() -> Void)?
    var onSelectBoard: (() -> Void)?
    var onSelectRules: (() -> Void)?
    var onSelectSettings: (() -> Void)?

    private var avatarTargetName: String? = nil
    private let tableView = UITableView()
    private let groupSubLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)

        // ---- 顶部：形象 + 群聊入口 ----
        let header = UIView()
        header.backgroundColor = WBColor.accent
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        let logo = UIImageView(image: UIImage(named: "Logo"))
        logo.contentMode = .scaleAspectFill
        logo.layer.cornerRadius = 10
        logo.layer.masksToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(logo)

        let titleLabel = UILabel()
        titleLabel.text = "WorkBear"
        titleLabel.font = UIFont.boldSystemFont(ofSize: 20)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        let subLabel = UILabel()
        subLabel.text = "点员工聊天派活 · 长按卡片换头像"
        subLabel.font = UIFont.systemFont(ofSize: 12)
        subLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(subLabel)

        // 群聊大入口
        let groupButton = UIButton(type: .system)
        groupButton.backgroundColor = .white
        groupButton.layer.cornerRadius = 12
        groupButton.layer.shadowColor = UIColor.black.cgColor
        groupButton.layer.shadowOpacity = 0.08
        groupButton.layer.shadowOffset = CGSize(width: 0, height: 1)
        groupButton.layer.shadowRadius = 3
        groupButton.translatesAutoresizingMaskIntoConstraints = false
        groupButton.addTarget(self, action: #selector(groupTapped), for: .touchUpInside)
        view.addSubview(groupButton)

        let groupIcon = UIImageView(image: UIImage(systemName: "person.3.fill"))
        groupIcon.tintColor = WBColor.accent
        groupIcon.contentMode = .scaleAspectFit
        groupIcon.translatesAutoresizingMaskIntoConstraints = false
        groupButton.addSubview(groupIcon)

        let groupTitle = UILabel()
        groupTitle.text = "群聊"
        groupTitle.font = UIFont.boldSystemFont(ofSize: 18)
        groupTitle.textColor = .black
        groupTitle.translatesAutoresizingMaskIntoConstraints = false
        groupButton.addSubview(groupTitle)

        groupSubLabel.font = UIFont.systemFont(ofSize: 12)
        groupSubLabel.numberOfLines = 1
        groupSubLabel.lineBreakMode = .byTruncatingTail
        groupSubLabel.adjustsFontSizeToFitWidth = true
        groupSubLabel.minimumScaleFactor = 0.8
        groupSubLabel.textColor = UIColor.gray
        groupSubLabel.translatesAutoresizingMaskIntoConstraints = false
        groupButton.addSubview(groupSubLabel)

        let groupArrow = UIImageView(image: UIImage(systemName: "chevron.right"))
        groupArrow.tintColor = UIColor.lightGray
        groupArrow.contentMode = .scaleAspectFit
        groupArrow.translatesAutoresizingMaskIntoConstraints = false
        groupArrow.isHidden = true   // 群聊只占一半宽，箭头挤掉标题，不显示
        groupButton.addSubview(groupArrow)

        // 资源库入口：边栏顶部和群聊一排，两边各占一半（老板定）
        let libraryButton = UIButton(type: .system)
        libraryButton.backgroundColor = .white
        libraryButton.layer.cornerRadius = 12
        libraryButton.layer.shadowColor = UIColor.black.cgColor
        libraryButton.layer.shadowOpacity = 0.08
        libraryButton.layer.shadowOffset = CGSize(width: 0, height: 1)
        libraryButton.layer.shadowRadius = 3
        libraryButton.translatesAutoresizingMaskIntoConstraints = false
        libraryButton.addTarget(self, action: #selector(libraryTapped), for: .touchUpInside)
        view.addSubview(libraryButton)

        let libraryIcon = UIImageView(image: UIImage(systemName: "film.fill")
            ?? UIImage(systemName: "play.rectangle.fill"))
        libraryIcon.tintColor = WBColor.accent
        libraryIcon.contentMode = .scaleAspectFit
        libraryIcon.translatesAutoresizingMaskIntoConstraints = false
        libraryButton.addSubview(libraryIcon)

        let libraryTitle = UILabel()
        libraryTitle.text = "资源库"
        libraryTitle.font = UIFont.boldSystemFont(ofSize: 18)
        libraryTitle.textColor = .black
        libraryTitle.translatesAutoresizingMaskIntoConstraints = false
        libraryButton.addSubview(libraryTitle)

        let librarySub = UILabel()
        librarySub.text = "影片海报墙"
        librarySub.font = UIFont.systemFont(ofSize: 12)
        librarySub.numberOfLines = 1
        librarySub.lineBreakMode = .byTruncatingTail
        librarySub.textColor = UIColor.gray
        librarySub.translatesAutoresizingMaskIntoConstraints = false
        libraryButton.addSubview(librarySub)

        // ---- 中间：员工卡片往下滑 ----
        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
        tableView.register(EmployeeCell.self, forCellReuseIdentifier: EmployeeCell.reuseId)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "MenuCell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        let longPress = UILongPressGestureRecognizer(
            target: self, action: #selector(longPressedEmployee(_:)))
        tableView.addGestureRecognizer(longPress)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        tableView.refreshControl = refresh

        // ---- 底部固定一排：下载 / 收藏 / 看板 / 规则 / 设置 ----
        let bottomBar = UIView()
        bottomBar.backgroundColor = .white
        bottomBar.layer.shadowColor = UIColor.black.cgColor
        bottomBar.layer.shadowOpacity = 0.08
        bottomBar.layer.shadowOffset = CGSize(width: 0, height: -1)
        bottomBar.layer.shadowRadius = 3
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        let bottomItems: [(title: String, icon: String, action: Selector)] = [
            ("下载", "arrow.down.circle.fill", #selector(downloadsTapped)),
            ("收藏", "star.fill", #selector(favoritesTapped)),
            ("看板", "square.grid.2x2.fill", #selector(boardTapped)),
            ("规则", "book.fill", #selector(rulesTapped)),
            ("设置", "gearshape.fill", #selector(settingsTapped))
        ]
        var lastButton: UIButton? = nil
        for item in bottomItems {
            let b = UIButton(type: .custom)
            // 图标名在 iOS14 上不存在时 UIImage 为 nil（看板就是这么没图标的），给兜底
            let icon = UIImage(systemName: item.icon) ?? UIImage(systemName: "square.grid.2x2.fill")
            let iconView = UIImageView(image: icon)
            iconView.tintColor = WBColor.accent
            iconView.contentMode = .scaleAspectFit
            iconView.isUserInteractionEnabled = false
            iconView.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(iconView)
            let label = UILabel()
            label.text = item.title
            label.font = UIFont.systemFont(ofSize: 12)
            label.textColor = UIColor.darkGray
            label.textAlignment = .center
            label.isUserInteractionEnabled = false
            label.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(label)
            NSLayoutConstraint.activate([
                iconView.topAnchor.constraint(equalTo: b.topAnchor, constant: 8),
                iconView.centerXAnchor.constraint(equalTo: b.centerXAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 24),
                iconView.heightAnchor.constraint(equalToConstant: 24),
                label.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 3),
                label.centerXAnchor.constraint(equalTo: b.centerXAnchor),
                label.heightAnchor.constraint(equalToConstant: 16),
                label.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -4)
            ])
            b.addTarget(self, action: item.action, for: .touchUpInside)
            b.translatesAutoresizingMaskIntoConstraints = false
            bottomBar.addSubview(b)
            if let last = lastButton {
                NSLayoutConstraint.activate([
                    b.leadingAnchor.constraint(equalTo: last.trailingAnchor),
                    b.widthAnchor.constraint(equalTo: last.widthAnchor)
                ])
            } else {
                b.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor).isActive = true
            }
            NSLayoutConstraint.activate([
                b.topAnchor.constraint(equalTo: bottomBar.topAnchor),
                // 按钮只占安全区以上的部分，不贴 Home 横条
                b.bottomAnchor.constraint(equalTo: bottomBar.safeAreaLayoutGuide.bottomAnchor, constant: -4)
            ])
            lastButton = b
        }
        lastButton?.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor).isActive = true

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 72),

            logo.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            logo.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            logo.widthAnchor.constraint(equalToConstant: 44),
            logo.heightAnchor.constraint(equalToConstant: 44),

            titleLabel.leadingAnchor.constraint(equalTo: logo.trailingAnchor, constant: 12),
            titleLabel.bottomAnchor.constraint(equalTo: logo.centerYAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),

            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            groupButton.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            groupButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            groupButton.heightAnchor.constraint(equalToConstant: 52),

            libraryButton.topAnchor.constraint(equalTo: groupButton.topAnchor),
            libraryButton.leadingAnchor.constraint(equalTo: groupButton.trailingAnchor, constant: 8),
            libraryButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            libraryButton.heightAnchor.constraint(equalTo: groupButton.heightAnchor),
            libraryButton.widthAnchor.constraint(equalTo: groupButton.widthAnchor),

            libraryIcon.leadingAnchor.constraint(equalTo: libraryButton.leadingAnchor, constant: 10),
            libraryIcon.centerYAnchor.constraint(equalTo: libraryButton.centerYAnchor),
            libraryIcon.widthAnchor.constraint(equalToConstant: 30),
            libraryIcon.heightAnchor.constraint(equalToConstant: 30),

            libraryTitle.leadingAnchor.constraint(equalTo: libraryIcon.trailingAnchor, constant: 10),
            libraryTitle.trailingAnchor.constraint(lessThanOrEqualTo: libraryButton.trailingAnchor, constant: -8),
            libraryTitle.bottomAnchor.constraint(equalTo: libraryButton.centerYAnchor, constant: 1),

            librarySub.leadingAnchor.constraint(equalTo: libraryTitle.leadingAnchor),
            librarySub.trailingAnchor.constraint(lessThanOrEqualTo: libraryButton.trailingAnchor, constant: -8),
            librarySub.topAnchor.constraint(equalTo: libraryTitle.bottomAnchor, constant: 1),

            groupIcon.leadingAnchor.constraint(equalTo: groupButton.leadingAnchor, constant: 10),
            groupIcon.centerYAnchor.constraint(equalTo: groupButton.centerYAnchor),
            groupIcon.widthAnchor.constraint(equalToConstant: 30),
            groupIcon.heightAnchor.constraint(equalToConstant: 30),

            groupTitle.leadingAnchor.constraint(equalTo: groupIcon.trailingAnchor, constant: 10),
            groupTitle.trailingAnchor.constraint(lessThanOrEqualTo: groupButton.trailingAnchor, constant: -8),
            groupTitle.bottomAnchor.constraint(equalTo: groupButton.centerYAnchor, constant: 1),

            groupSubLabel.leadingAnchor.constraint(equalTo: groupTitle.leadingAnchor),
            groupSubLabel.trailingAnchor.constraint(lessThanOrEqualTo: groupButton.trailingAnchor, constant: -8),
            groupSubLabel.topAnchor.constraint(equalTo: groupTitle.bottomAnchor, constant: 1),

            groupArrow.trailingAnchor.constraint(equalTo: groupButton.trailingAnchor, constant: -14),
            groupArrow.centerYAnchor.constraint(equalTo: groupButton.centerYAnchor),
            groupArrow.widthAnchor.constraint(equalToConstant: 14),
            groupArrow.heightAnchor.constraint(equalToConstant: 20),

            tableView.topAnchor.constraint(equalTo: groupButton.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            // 高度由按钮撑（按钮底边贴安全区），不用 height=safeArea.height+62
            // 这种自相矛盾的约束，资源库分页条就是这么撑满下半屏的
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(employeesUpdated),
            name: .wbEmployeesUpdated, object: nil)
        updateGroupSub()
    }

    private func updateGroupSub() {
        let employees = EmployeeStore.shared.employees
        let online = employees.filter { $0.online && !$0.busy }.count
        let busy = employees.filter { $0.busy }.count
        let offline = employees.count - online - busy
        groupSubLabel.text = employees.isEmpty
            ? "员工都在群里"
            : "在线\(online) · 忙\(busy)"
    }

    @objc private func groupTapped() { onSelectGroup?() }
    @objc private func libraryTapped() { onSelectLibrary?() }
    @objc private func downloadsTapped() { onSelectDownloads?() }
    @objc private func favoritesTapped() { onSelectFavorites?() }
    @objc private func boardTapped() { onSelectBoard?() }
    @objc private func rulesTapped() { onSelectRules?() }
    @objc private func settingsTapped() { onSelectSettings?() }

    private var employeesDirty = true

    /// 边栏要打开了（Main 调）：有新数据才刷一次表。
    func sidebarWillOpen() {
        if employeesDirty {
            employeesDirty = false
            tableView.reloadData()
        }
        updateGroupSub()
    }

    @objc private func employeesUpdated() {
        tableView.refreshControl?.endRefreshing()
        updateGroupSub()
        // 边栏关着的时候不刷表：以前关着也 reloadData 画员工卡、
        // 拉头像，跟开边栏动画抢主线程，打开就像死了。
        // 开着才当场刷，关着记一笔，打开时刷一次。
        if view.window != nil && view.frame.minX > -view.frame.width / 2 {
            employeesDirty = false
            tableView.reloadData()
        } else {
            employeesDirty = true
        }
    }

    @objc private func pulledToRefresh(_ sender: UIRefreshControl) {
        // 下拉不只是重拉旧数：喊在线员工悄悄报新额度，群里不刷屏
        EmployeeStore.shared.refreshQuota()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            sender.endRefreshing()
        }
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 28
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "员工（\(EmployeeStore.shared.employees.count)）"
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(EmployeeStore.shared.employees.count, 1)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if EmployeeStore.shared.employees.isEmpty { return 60 }
        return UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView,
                   estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return 68
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let employees = EmployeeStore.shared.employees
        if employees.isEmpty {
            let cell = tableView.dequeueReusableCell(withIdentifier: "MenuCell", for: indexPath)
            cell.textLabel?.text = "还没拉到员工，下拉刷新试试"
            cell.textLabel?.font = UIFont.systemFont(ofSize: 14)
            cell.textLabel?.textColor = UIColor.gray
            cell.imageView?.image = nil
            cell.accessoryType = .none
            cell.backgroundColor = .clear
            return cell
        }
        let cell = tableView.dequeueReusableCell(
            withIdentifier: EmployeeCell.reuseId, for: indexPath) as! EmployeeCell
        cell.configure(employee: employees[indexPath.row])
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let employees = EmployeeStore.shared.employees
        guard indexPath.row < employees.count else { return }
        onSelectEmployee?(employees[indexPath.row])
    }

    // MARK: - 长按员工卡片换头像

    @objc private func longPressedEmployee(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: point),
              indexPath.section == 0 else { return }
        let employees = EmployeeStore.shared.employees
        guard indexPath.row < employees.count else { return }
        let employee = employees[indexPath.row]

        let sheet = UIAlertController(title: employee.name + "的头像",
                                      message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "从相册选图换头像", style: .default) { [weak self] _ in
            self?.avatarTargetName = employee.name
            let picker = UIImagePickerController()
            picker.sourceType = .photoLibrary
            picker.mediaTypes = ["public.image"]
            picker.allowsEditing = true
            picker.delegate = self
            self?.present(picker, animated: true, completion: nil)
        })
        if let url = employee.avatarURL, !url.isEmpty {
            sheet.addAction(UIAlertAction(title: "恢复默认字头像", style: .destructive) { [weak self] _ in
                APIClient.shared.setAvatar(name: employee.name, url: "") { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success:
                            EmployeeStore.shared.applyAvatar(name: employee.name, url: nil)
                            self?.wbToast(employee.name + "头像已恢复默认")
                        case .failure(let e):
                            self?.wbAlert("没改成", e.message)
                        }
                    }
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = tableView
            pop.sourceRect = CGRect(origin: point, size: CGSize(width: 1, height: 1))
        }
        present(sheet, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        guard let name = avatarTargetName else { return }
        avatarTargetName = nil
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        guard let image = image, let data = wbAvatarJPEGData(image) else {
            wbAlert("读不到这张图", "换一张试试")
            return
        }
        wbToast("正在上传" + name + "的头像…")
        APIClient.shared.uploadAvatar(name: name, imageData: data) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let url):
                    EmployeeStore.shared.applyAvatar(name: name, url: url)
                    self?.wbToast(name + "头像换好了")
                case .failure(let e):
                    self?.wbAlert("头像没换成", e.message)
                }
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        avatarTargetName = nil
        picker.dismiss(animated: true, completion: nil)
    }
}
