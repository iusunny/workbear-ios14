import UIKit

/// 规则列表 + 新增规则
final class RulesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let tableView = UITableView()
    private var rules: [RuleItem] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "规则"
        view.backgroundColor = UIColor.white
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addTapped))

        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(RuleCell.self, forCellReuseIdentifier: RuleCell.reuseId)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.wbPin(to: view)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        tableView.refreshControl = refresh
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        load()
    }

    @objc private func pulledToRefresh() { load() }

    private func load() {
        APIClient.shared.fetchRules { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.tableView.refreshControl?.endRefreshing()
                switch result {
                case .success(let list):
                    self.rules = list
                    self.tableView.reloadData()
                case .failure(let e):
                    self.wbToast("拉规则失败：" + e.message)
                }
            }
        }
    }

    @objc private func addTapped() {
        let form = AddRuleViewController()
        form.onAdded = { [weak self] in self?.load() }
        let nav = UINavigationController(rootViewController: form)
        present(nav, animated: true, completion: nil)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(rules.count, 1)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return rules.isEmpty ? 70 : UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView,
                   estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return 64
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if rules.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "还没有规则，点右上角 + 新增一条"
            cell.textLabel?.textColor = UIColor.gray
            cell.selectionStyle = .none
            return cell
        }
        let cell = tableView.dequeueReusableCell(
            withIdentifier: RuleCell.reuseId, for: indexPath) as! RuleCell
        cell.configure(rule: rules[indexPath.row], index: indexPath.row)
        cell.selectionStyle = .none
        return cell
    }
}

final class RuleCell: UITableViewCell {
    static let reuseId = "RuleCell"

    private let indexLabel = UILabel()
    private let textLabel2 = UILabel()
    private let timeLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        indexLabel.font = UIFont.boldSystemFont(ofSize: 15)
        indexLabel.textColor = .white
        indexLabel.backgroundColor = WBColor.accent
        indexLabel.textAlignment = .center
        indexLabel.layer.cornerRadius = 13
        indexLabel.layer.masksToBounds = true
        indexLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(indexLabel)

        textLabel2.font = UIFont.systemFont(ofSize: 16)
        textLabel2.numberOfLines = 0
        textLabel2.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(textLabel2)

        timeLabel.font = UIFont.systemFont(ofSize: 12)
        timeLabel.textColor = UIColor.gray
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(timeLabel)

        NSLayoutConstraint.activate([
            indexLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            indexLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            indexLabel.widthAnchor.constraint(equalToConstant: 26),
            indexLabel.heightAnchor.constraint(equalToConstant: 26),

            textLabel2.leadingAnchor.constraint(equalTo: indexLabel.trailingAnchor, constant: 10),
            textLabel2.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            textLabel2.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            timeLabel.leadingAnchor.constraint(equalTo: textLabel2.leadingAnchor),
            timeLabel.topAnchor.constraint(equalTo: textLabel2.bottomAnchor, constant: 4),
            timeLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(rule: RuleItem, index: Int) {
        indexLabel.text = "\(index + 1)"
        textLabel2.text = rule.text
        timeLabel.text = rule.ts > 0 ? WBFormat.time(rule.ts) : ""
    }
}

/// 新增规则（整页写，规则一般都长）
final class AddRuleViewController: UIViewController {
    var onAdded: (() -> Void)?

    private let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "新增规则"
        view.backgroundColor = UIColor.white
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "加上", style: .done, target: self, action: #selector(saveTapped))

        let hint = UILabel()
        hint.text = "写清楚一条规则，员工那边会收到并照着做。"
        hint.font = UIFont.systemFont(ofSize: 14)
        hint.textColor = UIColor.gray
        hint.numberOfLines = 0
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        textView.font = UIFont.systemFont(ofSize: 16)
        textView.layer.cornerRadius = 8
        textView.layer.borderWidth = 0.5
        textView.layer.borderColor = UIColor.lightGray.cgColor
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)

        NSLayoutConstraint.activate([
            hint.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            textView.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 10),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            textView.heightAnchor.constraint(equalToConstant: 220)
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.textView.becomeFirstResponder()
        }
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func saveTapped() {
        let text = (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            wbAlert("还没写", "写上规则内容再加上")
            return
        }
        APIClient.shared.addRule(text: text) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success:
                    self.onAdded?()
                    self.dismiss(animated: true, completion: nil)
                case .failure(let e):
                    self.wbAlert("没加上", e.message)
                }
            }
        }
    }
}
