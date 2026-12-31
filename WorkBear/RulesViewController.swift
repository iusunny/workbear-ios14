import UIKit

/// 规则定版：大字大卡片，左边色条，标签看要点；点开全文，可编辑、保存并推送到群。
final class RulesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let tableView = UITableView()
    private var rules: [RuleItem] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "规则"
        view.backgroundColor = UIColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addTapped))

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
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
        return 170
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if rules.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "还没有规则，点右上角 + 新增一条"
            cell.textLabel?.textColor = UIColor.gray
            cell.backgroundColor = .clear
            cell.selectionStyle = .none
            return cell
        }
        let cell = tableView.dequeueReusableCell(
            withIdentifier: RuleCell.reuseId, for: indexPath) as! RuleCell
        cell.configure(rule: rules[indexPath.row], index: indexPath.row)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < rules.count else { return }
        let detail = RuleDetailViewController(rule: rules[indexPath.row])
        detail.onChanged = { [weak self] in self?.load() }
        navigationController?.pushViewController(detail, animated: true)
    }
}

/// 规则大卡片：左边色条 + 大标题 + 要点标签 + 正文预览
final class RuleCell: UITableViewCell {
    static let reuseId = "RuleCell"

    private let cardView = UIView()
    private let colorBar = UIView()
    private let titleLabel = UILabel()
    private let tagStack = UIStackView()
    private let previewLabel = UILabel()
    private let timeLabel = UILabel()

    private static let barColors: [UIColor] = [
        WBColor.accent,
        WBColor.busy,
        UIColor(red: 0.20, green: 0.45, blue: 0.90, alpha: 1),
        UIColor(red: 0.55, green: 0.35, blue: 0.85, alpha: 1)
    ]

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = .white
        cardView.layer.cornerRadius = 14
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOpacity = 0.08
        cardView.layer.shadowOffset = CGSize(width: 0, height: 1)
        cardView.layer.shadowRadius = 3
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        colorBar.layer.cornerRadius = 3
        colorBar.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(colorBar)

        titleLabel.font = UIFont.boldSystemFont(ofSize: 20)
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(titleLabel)

        tagStack.axis = .horizontal
        tagStack.spacing = 6
        tagStack.alignment = .leading
        tagStack.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(tagStack)

        previewLabel.font = UIFont.systemFont(ofSize: 16)
        previewLabel.textColor = UIColor.darkGray
        previewLabel.numberOfLines = 3
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(previewLabel)

        timeLabel.font = UIFont.systemFont(ofSize: 12)
        timeLabel.textColor = UIColor.gray
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(timeLabel)

        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 7),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -7),

            colorBar.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 10),
            colorBar.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 14),
            colorBar.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -14),
            colorBar.widthAnchor.constraint(equalToConstant: 6),

            titleLabel.leadingAnchor.constraint(equalTo: colorBar.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),

            tagStack.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            tagStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            tagStack.trailingAnchor.constraint(lessThanOrEqualTo: cardView.trailingAnchor, constant: -14),
            tagStack.heightAnchor.constraint(equalToConstant: 26),

            previewLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            previewLabel.topAnchor.constraint(equalTo: tagStack.bottomAnchor, constant: 10),
            previewLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),

            timeLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            timeLabel.topAnchor.constraint(equalTo: previewLabel.bottomAnchor, constant: 8),
            timeLabel.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 从正文里挑要点标签：关键词命中 + 编号条数
    static func tags(for text: String) -> [String] {
        let keywords = ["看板", "自动派单", "额度", "视频", "直链", "下载",
                        "群聊", "记忆", "汇报", "规则", "派活", "员工"]
        var tags = keywords.filter { text.contains($0) }
        tags = Array(tags.prefix(3))
        let numbered = text.components(separatedBy: .newlines)
            .filter { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                return t.range(of: "^[0-9]+[.、）)]", options: .regularExpression) != nil
            }.count
        if numbered > 0 { tags.append("共\(numbered)条要点") }
        if tags.isEmpty { tags = ["规则"] }
        return tags
    }

    func configure(rule: RuleItem, index: Int) {
        let color = RuleCell.barColors[index % RuleCell.barColors.count]
        colorBar.backgroundColor = color

        let lines = rule.text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        titleLabel.text = lines.first ?? "规则"
        previewLabel.text = lines.dropFirst().joined(separator: "\n")
        previewLabel.isHidden = lines.count <= 1
        timeLabel.text = (rule.ts > 0 ? WBFormat.time(rule.ts) + " · " : "") + "点开看全文，可编辑推送"

        tagStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for tag in RuleCell.tags(for: rule.text) {
            let label = UILabel()
            label.text = "  \(tag)  "
            label.font = UIFont.boldSystemFont(ofSize: 13)
            label.textColor = color
            label.backgroundColor = color.withAlphaComponent(0.14)
            label.layer.cornerRadius = 13
            label.layer.masksToBounds = true
            label.textAlignment = .center
            tagStack.addArrangedSubview(label)
        }
    }
}

/// 规则全文：大字看全文，编辑后保存，或保存并推送到群让员工照新版执行
final class RuleDetailViewController: UIViewController {
    var onChanged: (() -> Void)?

    private let rule: RuleItem
    private let textView = UITextView()
    private var isEditingRule = false

    init(rule: RuleItem) {
        self.rule = rule
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "规则全文"
        view.backgroundColor = .white
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "编辑", style: .plain, target: self, action: #selector(editTapped))

        textView.text = rule.text
        textView.font = UIFont.systemFont(ofSize: 18)
        textView.isEditable = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)

        let saveButton = UIButton(type: .system)
        saveButton.setTitle("保存", for: .normal)
        saveButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        saveButton.backgroundColor = UIColor.black.withAlphaComponent(0.06)
        saveButton.setTitleColor(UIColor.darkGray, for: .normal)
        saveButton.layer.cornerRadius = 10
        saveButton.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(saveButton)

        let pushButton = UIButton(type: .system)
        pushButton.setTitle("保存并推送到群", for: .normal)
        pushButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        pushButton.backgroundColor = WBColor.accent
        pushButton.setTitleColor(.white, for: .normal)
        pushButton.layer.cornerRadius = 10
        pushButton.addTarget(self, action: #selector(pushTapped), for: .touchUpInside)
        pushButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pushButton)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),

            saveButton.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: 10),
            saveButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            saveButton.widthAnchor.constraint(equalToConstant: 110),
            saveButton.heightAnchor.constraint(equalToConstant: 48),
            saveButton.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),

            pushButton.topAnchor.constraint(equalTo: saveButton.topAnchor),
            pushButton.leadingAnchor.constraint(equalTo: saveButton.trailingAnchor, constant: 10),
            pushButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            pushButton.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    @objc private func editTapped() {
        isEditingRule = true
        textView.isEditable = true
        textView.layer.borderWidth = 0.5
        textView.layer.borderColor = UIColor.lightGray.cgColor
        textView.layer.cornerRadius = 8
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "编辑中", style: .done, target: nil, action: nil)
        textView.becomeFirstResponder()
        wbToast("改完点下面保存，或保存并推送到群")
    }

    @objc private func saveTapped() { save(push: false) }
    @objc private func pushTapped() { save(push: true) }

    private func save(push: Bool) {
        let text = (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            wbAlert("规则不能空", "写上内容再保存")
            return
        }
        if !isEditingRule && text == rule.text && !push {
            wbToast("没改动，不用保存")
            return
        }
        APIClient.shared.updateRule(id: rule.id, text: text, push: push) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success:
                    self.onChanged?()
                    self.wbToast(push ? "保存好了，也推送到群里了" : "保存好了")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self.navigationController?.popViewController(animated: true)
                    }
                case .failure(let e):
                    self.wbAlert("没保存上", e.message)
                }
            }
        }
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
