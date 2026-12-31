import UIKit

/// 左边栏：上面入口（群聊/下载列表/看板/规则/设置），下面员工卡片一排排。
/// 点员工进 DM。员工忙闲颜色靠 EmployeeStore 定时刷新自动变。
final class SidebarViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private var avatarTargetName: String? = nil   // 正在给谁换头像

    var onSelectGroup: (() -> Void)?
    var onSelectEmployee: ((Employee) -> Void)?
    var onSelectDownloads: (() -> Void)?
    var onSelectBoard: (() -> Void)?
    var onSelectRules: (() -> Void)?
    var onSelectSettings: (() -> Void)?

    private let tableView = UITableView()
    private let menuItems: [(title: String, icon: String)] = [
        ("群聊", "person.3.fill"),
        ("下载列表", "arrow.down.circle.fill"),
        ("看板", "list.bullet.rectangle"),
        ("规则", "book.fill"),
        ("设置", "gearshape.fill")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)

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

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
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

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 108),

            logo.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            logo.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -14),
            logo.widthAnchor.constraint(equalToConstant: 48),
            logo.heightAnchor.constraint(equalToConstant: 48),

            titleLabel.leadingAnchor.constraint(equalTo: logo.trailingAnchor, constant: 12),
            titleLabel.bottomAnchor.constraint(equalTo: logo.centerYAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),

            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            tableView.topAnchor.constraint(equalTo: header.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(employeesUpdated),
            name: .wbEmployeesUpdated, object: nil)
    }

    @objc private func employeesUpdated() {
        tableView.reloadData()
        tableView.refreshControl?.endRefreshing()
    }

    @objc private func pulledToRefresh(_ sender: UIRefreshControl) {
        EmployeeStore.shared.refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            sender.endRefreshing()
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { return 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? nil : "员工（\(EmployeeStore.shared.employees.count)）"
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return menuItems.count }
        return max(EmployeeStore.shared.employees.count, 1)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 0 { return 50 }
        if EmployeeStore.shared.employees.isEmpty { return 60 }
        return UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView,
                   estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return indexPath.section == 0 ? 50 : 96
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "MenuCell", for: indexPath)
            let item = menuItems[indexPath.row]
            cell.textLabel?.text = item.title
            cell.textLabel?.font = UIFont.systemFont(ofSize: 16)
            cell.imageView?.image = UIImage(systemName: item.icon)
            cell.imageView?.tintColor = WBColor.accent
            cell.accessoryType = .disclosureIndicator
            cell.backgroundColor = .clear
            return cell
        }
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
        if indexPath.section == 0 {
            switch indexPath.row {
            case 0: onSelectGroup?()
            case 1: onSelectDownloads?()
            case 2: onSelectBoard?()
            case 3: onSelectRules?()
            default: onSelectSettings?()
            }
            return
        }
        let employees = EmployeeStore.shared.employees
        guard indexPath.row < employees.count else { return }
        onSelectEmployee?(employees[indexPath.row])
    }

    // MARK: - 长按员工卡片换头像

    @objc private func longPressedEmployee(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: point),
              indexPath.section == 1 else { return }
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
