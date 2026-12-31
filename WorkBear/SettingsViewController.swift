import UIKit

/// 设置：服务器地址 / 记录备份导出 / 退出登录
final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let tableView = UITableView()
    private let serverField = UITextField()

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
    }

    func numberOfSections(in tableView: UITableView) -> Int { return 3 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "服务器"
        case 1: return "记录备份"
        default: return "账号"
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 1 ? 1 : 2
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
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
        case (0, 1):
            cell.textLabel?.text = "保存服务器地址"
            cell.detailTextLabel?.text = "改了地址要重新登录（token 是跟服务器绑的）"
            cell.detailTextLabel?.textColor = UIColor.gray
        case (1, 0):
            cell.textLabel?.text = "导出全部记录（JSON 备份）"
            cell.detailTextLabel?.text = "把聊天/看板/规则记录打包分享出去存着"
            cell.detailTextLabel?.textColor = UIColor.gray
            cell.accessoryType = .disclosureIndicator
        case (2, 0):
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
        case (0, 1):
            saveServer()
        case (1, 0):
            exportRecords()
        case (2, 1):
            confirmLogout()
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
}
