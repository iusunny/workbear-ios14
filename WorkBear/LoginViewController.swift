import UIKit

/// 登录页：服务器地址 + 密码。密码不存，只存服务器给的 token。
final class LoginViewController: UIViewController, UITextFieldDelegate {

    var onLoggedIn: (() -> Void)?

    private let serverField = UITextField()
    private let passwordField = UITextField()
    private let loginButton = UIButton(type: .system)
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.white

        let logo = UIImageView(image: UIImage(named: "Logo"))
        logo.contentMode = .scaleAspectFill
        logo.layer.cornerRadius = 24
        logo.layer.masksToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logo)

        let titleLabel = UILabel()
        titleLabel.text = "WorkBear"
        titleLabel.font = UIFont.boldSystemFont(ofSize: 30)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        let serverTitle = UILabel()
        serverTitle.text = "服务器地址"
        serverTitle.font = UIFont.systemFont(ofSize: 14)
        serverTitle.textColor = UIColor.gray
        serverTitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(serverTitle)

        serverField.text = APIClient.shared.baseURLString
        serverField.placeholder = APIClient.defaultBase
        serverField.font = UIFont.systemFont(ofSize: 16)
        serverField.borderStyle = .roundedRect
        serverField.keyboardType = .URL
        serverField.autocapitalizationType = .none
        serverField.autocorrectionType = .no
        serverField.delegate = self
        serverField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(serverField)

        let passwordTitle = UILabel()
        passwordTitle.text = "密码"
        passwordTitle.font = UIFont.systemFont(ofSize: 14)
        passwordTitle.textColor = UIColor.gray
        passwordTitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(passwordTitle)

        passwordField.placeholder = "输入登录密码"
        passwordField.font = UIFont.systemFont(ofSize: 16)
        passwordField.borderStyle = .roundedRect
        passwordField.isSecureTextEntry = true
        passwordField.returnKeyType = .go
        passwordField.delegate = self
        passwordField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(passwordField)

        loginButton.setTitle("登录", for: .normal)
        loginButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 18)
        loginButton.backgroundColor = WBColor.accent
        loginButton.setTitleColor(.white, for: .normal)
        loginButton.layer.cornerRadius = 12
        loginButton.addTarget(self, action: #selector(loginTapped), for: .touchUpInside)
        loginButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(loginButton)

        statusLabel.font = UIFont.systemFont(ofSize: 14)
        statusLabel.textColor = WBColor.danger
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            logo.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 56),
            logo.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logo.widthAnchor.constraint(equalToConstant: 128),
            logo.heightAnchor.constraint(equalToConstant: 128),

            titleLabel.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 14),
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            serverTitle.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 36),
            serverTitle.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),

            serverField.topAnchor.constraint(equalTo: serverTitle.bottomAnchor, constant: 6),
            serverField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            serverField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            serverField.heightAnchor.constraint(equalToConstant: 48),

            passwordTitle.topAnchor.constraint(equalTo: serverField.bottomAnchor, constant: 18),
            passwordTitle.leadingAnchor.constraint(equalTo: serverTitle.leadingAnchor),

            passwordField.topAnchor.constraint(equalTo: passwordTitle.bottomAnchor, constant: 6),
            passwordField.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            passwordField.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            passwordField.heightAnchor.constraint(equalToConstant: 48),

            loginButton.topAnchor.constraint(equalTo: passwordField.bottomAnchor, constant: 28),
            loginButton.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            loginButton.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            loginButton.heightAnchor.constraint(equalToConstant: 52),

            statusLabel.topAnchor.constraint(equalTo: loginButton.bottomAnchor, constant: 16),
            statusLabel.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: serverField.trailingAnchor)
        ])
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField == serverField {
            passwordField.becomeFirstResponder()
        } else {
            loginTapped()
        }
        return true
    }

    @objc private func loginTapped() {
        var server = (serverField.text ?? "").trimmingCharacters(in: .whitespaces)
        if server.isEmpty { server = APIClient.defaultBase }
        if !server.hasPrefix("http://") && !server.hasPrefix("https://") {
            server = "https://" + server
        }
        let password = passwordField.text ?? ""
        guard !password.isEmpty else {
            statusLabel.text = "密码还没输"
            return
        }
        APIClient.shared.baseURLString = server
        loginButton.isEnabled = false
        loginButton.setTitle("正在登录…", for: .normal)
        statusLabel.text = ""
        view.endEditing(true)

        APIClient.shared.login(password: password) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loginButton.isEnabled = true
                self.loginButton.setTitle("登录", for: .normal)
                switch result {
                case .success:
                    self.passwordField.text = ""
                    self.onLoggedIn?()
                case .failure(let e):
                    self.statusLabel.text = e.message
                }
            }
        }
    }
}
