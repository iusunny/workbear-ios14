import UIKit

/// 设置：服务器地址 / 记录备份导出 / 退出登录
final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private let tableView = UITableView()
    private let serverField = UITextField()
    private let ownAvatarView = UIImageView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        view.backgroundColor = UIColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.wbPin(to: view)
        NotificationCenter.default.addObserver(
            self, selector: #selector(employeesUpdated),
            name: .wbEmployeesUpdated, object: nil)
    }

    @objc private func employeesUpdated() {
        ownAvatarView.wbLoad(urlString: EmployeeStore.shared.ownerAvatarURL,
                             placeholder: wbAvatarPlaceholder(name: "我", size: 88))
    }

    func numberOfSections(in tableView: UITableView) -> Int { return 6 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "我的头像"
        case 1: return "服务器"
        case 2: return "记录备份"
        case 3: return "手势解锁"
        case 4: return "账号"
        default: return "聊天外观"
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 2: return 1
        case 4: return 3
        case 5: return 2
        default: return 2
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            cell.textLabel?.text = "换我的头像"
            cell.detailTextLabel?.text = "点这里从相册选图，聊天里自己消息右边显示"
            cell.detailTextLabel?.textColor = UIColor.gray
            ownAvatarView.layer.cornerRadius = 8
            ownAvatarView.layer.masksToBounds = true
            ownAvatarView.contentMode = .scaleAspectFill
            ownAvatarView.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
            ownAvatarView.wbLoad(urlString: EmployeeStore.shared.ownerAvatarURL,
                                 placeholder: wbAvatarPlaceholder(name: "我", size: 88))
            cell.accessoryView = ownAvatarView
        case (1, 0):
            cell.selectionStyle = .none
            serverField.text = APIClient.shared.baseURLString
            serverField.font = UIFont.systemFont(ofSize: 15)
            serverField.keyboardType = .URL
            serverField.autocapitalizationType = .none
            serverField.autocorrectionType = .no
            serverField.placeholder = APIClient.defaultBase
            serverField.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(serverField)
            NSLayoutConstraint.activate([
                serverField.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                serverField.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                serverField.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                serverField.heightAnchor.constraint(equalToConstant: 40)
            ])
        case (1, 1):
            cell.textLabel?.text = "保存服务器地址"
            cell.detailTextLabel?.text = "改了地址要重新登录（token 是跟服务器绑的）"
            cell.detailTextLabel?.textColor = UIColor.gray
        case (2, 0):
            cell.textLabel?.text = "导出全部记录（JSON 备份）"
            cell.detailTextLabel?.text = "把聊天/看板/规则记录打包分享出去存着"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.accessoryType = .disclosureIndicator
        case (3, 0):
            cell.selectionStyle = .none
            cell.textLabel?.text = "手势解锁"
            cell.detailTextLabel?.text = "开：打开 App、切后台回来都要画手势；忘了可以走密码登录"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.detailTextLabel?.numberOfLines = 0
            let toggle = UISwitch()
            toggle.isOn = WBGestureLock.isEnabled
            toggle.onTintColor = WBColor.accent
            toggle.addTarget(self, action: #selector(gestureToggleChanged(_:)),
                             for: .valueChanged)
            cell.accessoryView = toggle
        case (3, 1):
            cell.textLabel?.text = "修改手势"
            cell.detailTextLabel?.text = WBGestureLock.isEnabled
                ? "先画旧手势，再画新的"
                : "先把上面的手势解锁打开"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.accessoryType = .disclosureIndicator
        case (4, 0):
            cell.selectionStyle = .none
            cell.textLabel?.text = "启用登录密码"
            cell.detailTextLabel?.text = "开：每次打开先输密码；关：用已存登录直接进群聊（首次仍要登录一次）"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.detailTextLabel?.numberOfLines = 0
            let toggle = UISwitch()
            toggle.isOn = APIClient.shared.requirePassword
            toggle.onTintColor = WBColor.accent
            toggle.addTarget(self, action: #selector(passwordToggleChanged(_:)),
                             for: .valueChanged)
            cell.accessoryView = toggle
        case (4, 1):
            cell.textLabel?.text = "修改启动密码"
            cell.detailTextLabel?.text = "改登录用的密码，旧密码作废，这台不用重新登录"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.accessoryType = .disclosureIndicator
        case (5, 0):
            cell.selectionStyle = .none
            cell.textLabel?.text = "聊天背景"
            cell.detailTextLabel?.text = "在聊天窗口右上角三点菜单里设：本地/在线图片和视频都行"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.detailTextLabel?.numberOfLines = 0
        case (5, 1):
            cell.textLabel?.text = "聊天字号"
            cell.detailTextLabel?.text = "现在 \(Int(WBAppearance.fontSize)) 号，点这里换"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.accessoryType = .disclosureIndicator
        default:
            cell.textLabel?.text = "退出登录"
            cell.textLabel?.textColor = WBColor.danger
            cell.detailTextLabel?.text = "只清掉登录 token，下载列表和文件都留着"
            cell.detailTextLabel?.textColor = UIColor.gray
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            pickOwnAvatar()
        case (1, 1):
            saveServer()
        case (2, 0):
            exportRecords()
        case (3, 1):
            modifyGesture()
        case (4, 1):
            changePasswordTapped()
        case (4, 2):
            confirmLogout()
        case (5, 1):
            let sizes: [CGFloat] = [14, 16, 18, 20, 22]
            let i = sizes.firstIndex(of: WBAppearance.fontSize) ?? 1
            WBAppearance.fontSize = sizes[(i + 1) % sizes.count]
            tableView.reloadData()
            wbToast("字号换成 \(Int(WBAppearance.fontSize)) 号")
        default:
            break
        }
    }

    @objc private func passwordToggleChanged(_ toggle: UISwitch) {
        APIClient.shared.requirePassword = toggle.isOn
        wbToast(toggle.isOn
            ? "已开启：下次打开 App 先输密码"
            : "已关闭：下次打开 App 直接进群聊")
    }

    // MARK: - 手势解锁

    @objc private func gestureToggleChanged(_ toggle: UISwitch) {
        if toggle.isOn {
            let vc = GestureLockViewController(mode: .setup)
            vc.onSuccess = { [weak self, weak vc] in
                vc?.dismiss(animated: true) {
                    self?.tableView.reloadData()
                    self?.wbToast("手势解锁开好了，下次打开先画手势")
                }
            }
            vc.onCancel = { [weak self, weak vc] in
                vc?.dismiss(animated: true) { self?.tableView.reloadData() }
            }
            present(vc, animated: true, completion: nil)
        } else {
            let vc = GestureLockViewController(mode: .verify)
            vc.onSuccess = { [weak self, weak vc] in
                WBGestureLock.clear()
                vc?.dismiss(animated: true) {
                    self?.tableView.reloadData()
                    self?.wbToast("手势解锁关了")
                }
            }
            vc.onCancel = { [weak self, weak vc] in
                vc?.dismiss(animated: true) { self?.tableView.reloadData() }
            }
            present(vc, animated: true, completion: nil)
        }
    }

    private func modifyGesture() {
        guard WBGestureLock.isEnabled else {
            wbToast("先把手势解锁打开")
            return
        }
        let verify = GestureLockViewController(mode: .verify)
        verify.onCancel = { [weak verify] in
            verify?.dismiss(animated: true, completion: nil)
        }
        verify.onSuccess = { [weak self, weak verify] in
            verify?.dismiss(animated: true) {
                guard let self = self else { return }
                let setup = GestureLockViewController(mode: .setup)
                setup.onSuccess = { [weak self, weak setup] in
                    setup?.dismiss(animated: true) {
                        self?.tableView.reloadData()
                        self?.wbToast("新手势设好了")
                    }
                }
                setup.onCancel = { [weak setup] in
                    setup?.dismiss(animated: true, completion: nil)
                }
                self.present(setup, animated: true, completion: nil)
            }
        }
        present(verify, animated: true, completion: nil)
    }

    // MARK: - 修改启动密码

    private func changePasswordTapped() {
        let alert = UIAlertController(
            title: "修改启动密码",
            message: "输旧密码，再输新密码。新密码至少 4 位。",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "旧密码"
            field.isSecureTextEntry = true
        }
        alert.addTextField { field in
            field.placeholder = "新密码"
            field.isSecureTextEntry = true
        }
        alert.addTextField { field in
            field.placeholder = "再输一遍新密码"
            field.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "改密码", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let fields = alert?.textFields, fields.count == 3 else { return }
            let oldPw = fields[0].text ?? ""
            let newPw = fields[1].text ?? ""
            let again = fields[2].text ?? ""
            if oldPw.isEmpty {
                self.wbAlert("没改成", "旧密码还没输")
                return
            }
            if newPw.count < 4 {
                self.wbAlert("没改成", "新密码太短了，至少 4 位")
                return
            }
            if newPw != again {
                self.wbAlert("没改成", "两遍新密码不一样")
                return
            }
            if newPw == oldPw {
                self.wbAlert("没改成", "新密码跟旧的一样，不用改")
                return
            }
            self.wbToast("正在改密码…")
            APIClient.shared.changePassword(oldPassword: oldPw, newPassword: newPw) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        self.wbToast("启动密码改好了，下次用新密码")
                    case .failure(let e):
                        self.wbAlert("没改成", e.message)
                    }
                }
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func saveServer() {
        var text = (serverField.text ?? "").trimmingCharacters(in: .whitespaces)
        if text.isEmpty { text = APIClient.defaultBase }
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
            text = "https://" + text
        }
        if text == APIClient.shared.baseURLString {
            wbToast("地址没变，不用保存")
            return
        }
        let alert = UIAlertController(
            title: "换服务器地址？",
            message: "新地址：\(text)\n换完要重新输密码登录。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "先不换", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "换，重新登录", style: .destructive) { _ in
            APIClient.shared.baseURLString = text
            APIClient.shared.logout()
            EmployeeStore.shared.stop()
            NotificationCenter.default.post(name: .wbLoggedOut, object: nil)
        })
        present(alert, animated: true, completion: nil)
    }

    private func exportRecords() {
        wbToast("正在打包记录…")
        APIClient.shared.exportAll { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .failure(let e):
                    self.wbAlert("导出失败", e.message)
                case .success(let data):
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyyMMdd-HHmm"
                    let name = "workbear-备份-\(formatter.string(from: Date())).json"
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent(name)
                    do {
                        try data.write(to: url)
                    } catch {
                        self.wbAlert("导出失败", "写文件失败：" + error.localizedDescription)
                        return
                    }
                    let sheet = UIActivityViewController(activityItems: [url],
                                                         applicationActivities: nil)
                    if let pop = sheet.popoverPresentationController {
                        pop.sourceView = self.view
                        pop.sourceRect = CGRect(x: self.view.bounds.midX,
                                                y: self.view.bounds.midY, width: 1, height: 1)
                    }
                    self.present(sheet, animated: true, completion: nil)
                }
            }
        }
    }

    private func confirmLogout() {
        let alert = UIAlertController(title: "退出登录？",
                                      message: "下次打开要重新输密码。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "先不退", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "退出", style: .destructive) { _ in
            APIClient.shared.logout()
            EmployeeStore.shared.stop()
            NotificationCenter.default.post(name: .wbLoggedOut, object: nil)
        })
        present(alert, animated: true, completion: nil)
    }

    // MARK: - 我的头像

    private func pickOwnAvatar() {
        let sheet = UIAlertController(title: "我的头像", message: nil,
                                      preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "从相册选图", style: .default) { [weak self] _ in
            let picker = UIImagePickerController()
            picker.sourceType = .photoLibrary
            picker.mediaTypes = ["public.image"]
            picker.allowsEditing = true
            picker.delegate = self
            self?.present(picker, animated: true, completion: nil)
        })
        if let url = EmployeeStore.shared.ownerAvatarURL, !url.isEmpty {
            sheet.addAction(UIAlertAction(title: "恢复默认字头像", style: .destructive) { [weak self] _ in
                APIClient.shared.setAvatar(name: "owner", url: "") { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success:
                            EmployeeStore.shared.applyAvatar(name: "owner", url: nil)
                            self?.wbToast("头像已恢复默认")
                        case .failure(let e):
                            self?.wbAlert("没改成", e.message)
                        }
                    }
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        guard let image = image, let data = wbAvatarJPEGData(image) else {
            wbAlert("读不到这张图", "换一张试试")
            return
        }
        wbToast("正在上传头像…")
        APIClient.shared.uploadAvatar(name: "owner", imageData: data) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let url):
                    EmployeeStore.shared.applyAvatar(name: "owner", url: url)
                    self?.wbToast("头像换好了")
                case .failure(let e):
                    self?.wbAlert("头像没换成", e.message)
                }
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }
}
