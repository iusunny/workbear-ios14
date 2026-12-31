import UIKit

/// 看板：按「进行中 / 已完成」分组。进行中置顶、卡片突出；
/// 已完成默认折叠、灰显，点头部展开。点卡片看详情，右上角新建。
final class BoardViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let tableView = UITableView()
    private var activeTasks: [BoardTask] = []     // 进行中 + 待办 + 失败（没结束的）
    private var finishedTasks: [BoardTask] = []   // 已完成 + 已取消
    private var finishedExpanded = false          // 已完成默认折叠
    private var loaded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "看板"
        view.backgroundColor = UIColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(newTaskTapped))

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.register(BoardCell.self, forCellReuseIdentifier: BoardCell.reuseId)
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
        APIClient.shared.fetchBoard { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.tableView.refreshControl?.endRefreshing()
                switch result {
                case .success(let list):
                    self.loaded = true
                    // 进行中的排最前，其次待办/失败，组内新的在前
                    func rank(_ t: BoardTask) -> Int {
                        switch t.statusText {
                        case "进行中": return 0
                        case "待办": return 1
                        default: return 2
                        }
                    }
                    self.activeTasks = list.filter { !$0.isFinished }.sorted {
                        if rank($0) != rank($1) { return rank($0) < rank($1) }
                        return $0.createdTs > $1.createdTs
                    }
                    self.finishedTasks = list.filter { $0.isFinished }.sorted {
                        $0.updatedTs > $1.updatedTs
                    }
                    self.tableView.reloadData()
                case .failure(let e):
                    self.wbToast("拉看板失败：" + e.message)
                }
            }
        }
    }

    @objc private func newTaskTapped() {
        let form = NewTaskViewController()
        form.onCreated = { [weak self] in self?.load() }
        let nav = UINavigationController(rootViewController: form)
        present(nav, animated: true, completion: nil)
    }

    @objc private func toggleFinished() {
        finishedExpanded = !finishedExpanded
        tableView.reloadSections(IndexSet(integer: 1), with: .automatic)
    }

    // MARK: - 分组

    func numberOfSections(in tableView: UITableView) -> Int { return 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return max(activeTasks.count, 1) }
        return finishedExpanded ? finishedTasks.count : 0
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 44
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let header = UIView()
        let label = UILabel()
        label.font = UIFont.boldSystemFont(ofSize: 16)
        label.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            label.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            label.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16)
        ])
        if section == 0 {
            header.backgroundColor = WBColor.busy.withAlphaComponent(0.16)
            label.textColor = UIColor(red: 0.75, green: 0.38, blue: 0.0, alpha: 1)
            label.text = activeTasks.isEmpty
                ? "🔴 进行中 · 没有"
                : "🔴 进行中 · \(activeTasks.count) 条"
        } else {
            header.backgroundColor = UIColor.black.withAlphaComponent(0.06)
            label.textColor = UIColor.darkGray
            let arrow = finishedExpanded ? "▾ 收起" : "▸ 点开看"
            label.text = "✅ 已完成 · \(finishedTasks.count) 条    \(arrow)"
            let tap = UITapGestureRecognizer(target: self, action: #selector(toggleFinished))
            header.addGestureRecognizer(tap)
            header.isUserInteractionEnabled = true
        }
        return header
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 0 && activeTasks.isEmpty { return 64 }
        return UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView,
                   estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return 92
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 && activeTasks.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = loaded
                ? "现在没有进行中的活，点右上角 + 新建，或者在 DM 里勾选派活"
                : "正在拉看板…"
            cell.textLabel?.numberOfLines = 0
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15)
            cell.textLabel?.textColor = UIColor.gray
            cell.backgroundColor = .clear
            cell.selectionStyle = .none
            return cell
        }
        let task = indexPath.section == 0
            ? activeTasks[indexPath.row] : finishedTasks[indexPath.row]
        let cell = tableView.dequeueReusableCell(
            withIdentifier: BoardCell.reuseId, for: indexPath) as! BoardCell
        cell.configure(task: task)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let task: BoardTask
        if indexPath.section == 0 {
            guard indexPath.row < activeTasks.count else { return }
            task = activeTasks[indexPath.row]
        } else {
            guard indexPath.row < finishedTasks.count else { return }
            task = finishedTasks[indexPath.row]
        }
        let detail = BoardDetailViewController(task: task)
        detail.onChanged = { [weak self] in self?.load() }
        navigationController?.pushViewController(detail, animated: true)
    }
}

/// 看板卡片：白底圆角 + 左边状态色条 + 状态色块，派给谁/时间一行看清，已完成灰显
final class BoardCell: UITableViewCell {
    static let reuseId = "BoardCell"

    private let cardView = UIView()
    private let colorBar = UIView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let metaLabel = UILabel()
    private let statusLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = .white
        cardView.layer.cornerRadius = 12
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOpacity = 0.08
        cardView.layer.shadowOffset = CGSize(width: 0, height: 1)
        cardView.layer.shadowRadius = 3
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        colorBar.layer.cornerRadius = 3
        colorBar.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(colorBar)

        titleLabel.font = UIFont.boldSystemFont(ofSize: 17)
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(titleLabel)

        detailLabel.font = UIFont.systemFont(ofSize: 14)
        detailLabel.textColor = UIColor.gray
        detailLabel.numberOfLines = 1
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(detailLabel)

        metaLabel.font = UIFont.systemFont(ofSize: 14)
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(metaLabel)

        statusLabel.font = UIFont.boldSystemFont(ofSize: 13)
        statusLabel.textAlignment = .center
        statusLabel.textColor = .white
        statusLabel.layer.cornerRadius = 11
        statusLabel.layer.masksToBounds = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),

            colorBar.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 10),
            colorBar.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 12),
            colorBar.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -12),
            colorBar.widthAnchor.constraint(equalToConstant: 5),

            statusLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
            statusLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 12),
            statusLabel.widthAnchor.constraint(equalToConstant: 68),
            statusLabel.heightAnchor.constraint(equalToConstant: 24),

            titleLabel.leadingAnchor.constraint(equalTo: colorBar.trailingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: statusLabel.leadingAnchor, constant: -10),

            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),

            metaLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            metaLabel.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 6),
            metaLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
            metaLabel.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(task: BoardTask) {
        titleLabel.text = task.title.isEmpty ? "（没标题）" : task.title
        let detail = task.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        detailLabel.text = detail.isEmpty ? nil : detail
        detailLabel.isHidden = detail.isEmpty

        var meta = "👤 派给 " + (task.assignee.isEmpty ? "没指定" : task.assignee)
        if task.createdTs > 0 {
            meta += "    🕐 " + WBFormat.time(task.createdTs)
        }
        metaLabel.text = meta

        statusLabel.text = task.statusText
        let color: UIColor
        switch task.statusText {
        case "进行中": color = WBColor.busy
        case "已完成": color = WBColor.online
        case "已取消": color = UIColor.gray
        case "失败": color = WBColor.danger
        default: color = WBColor.accent
        }
        statusLabel.backgroundColor = color
        colorBar.backgroundColor = color

        // 已完成灰显，进行中突出
        if task.isFinished {
            cardView.backgroundColor = UIColor(white: 0.97, alpha: 1)
            titleLabel.textColor = UIColor.gray
            metaLabel.textColor = UIColor.gray
            cardView.alpha = 0.75
        } else {
            cardView.backgroundColor = .white
            titleLabel.textColor = UIColor.black
            metaLabel.textColor = UIColor.darkGray
            cardView.alpha = 1
        }
    }
}

/// 任务详情：看全部内容，取消任务 / 标记完成
final class BoardDetailViewController: UIViewController {
    var onChanged: (() -> Void)?

    private let task: BoardTask

    init(task: BoardTask) {
        self.task = task
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "任务详情"
        view.backgroundColor = UIColor.white

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.wbPin(to: view)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -18),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -18),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -36)
        ])

        let titleLabel = UILabel()
        titleLabel.text = task.title.isEmpty ? "（没标题）" : task.title
        titleLabel.font = UIFont.boldSystemFont(ofSize: 20)
        titleLabel.numberOfLines = 0
        stack.addArrangedSubview(titleLabel)

        let metaLabel = UILabel()
        var meta = "状态：\(task.statusText)\n派给：\(task.assignee.isEmpty ? "没指定" : task.assignee)"
        if task.createdTs > 0 { meta += "\n建于：" + WBFormat.time(task.createdTs) }
        if task.updatedTs > 0 { meta += "\n更新：" + WBFormat.time(task.updatedTs) }
        metaLabel.text = meta
        metaLabel.font = UIFont.systemFont(ofSize: 15)
        metaLabel.textColor = UIColor.darkGray
        metaLabel.numberOfLines = 0
        stack.addArrangedSubview(metaLabel)

        let detailLabel = UILabel()
        detailLabel.text = task.detail.isEmpty ? "（没写详情）" : task.detail
        detailLabel.font = UIFont.systemFont(ofSize: 16)
        detailLabel.numberOfLines = 0
        stack.addArrangedSubview(detailLabel)

        if !task.isFinished {
            let doneButton = UIButton(type: .system)
            doneButton.setTitle("标记完成", for: .normal)
            doneButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
            doneButton.backgroundColor = WBColor.accent
            doneButton.setTitleColor(.white, for: .normal)
            doneButton.layer.cornerRadius = 10
            doneButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
            doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
            stack.addArrangedSubview(doneButton)

            let cancelButton = UIButton(type: .system)
            cancelButton.setTitle("取消这个任务", for: .normal)
            cancelButton.titleLabel?.font = UIFont.systemFont(ofSize: 16)
            cancelButton.setTitleColor(WBColor.danger, for: .normal)
            cancelButton.layer.cornerRadius = 10
            cancelButton.layer.borderWidth = 1
            cancelButton.layer.borderColor = WBColor.danger.cgColor
            cancelButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
            cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
            stack.addArrangedSubview(cancelButton)
        }
    }

    @objc private func doneTapped() {
        update(status: "done", confirmText: nil)
    }

    @objc private func cancelTapped() {
        let alert = UIAlertController(title: "取消这个任务？",
                                      message: task.title, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "先不取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "取消任务", style: .destructive) { [weak self] _ in
            self?.update(status: "cancelled", confirmText: "任务已取消")
        })
        present(alert, animated: true, completion: nil)
    }

    private func update(status: String, confirmText: String?) {
        APIClient.shared.updateBoardTask(id: task.id, status: status) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success:
                    self.onChanged?()
                    self.navigationController?.popViewController(animated: true)
                case .failure(let e):
                    self.wbAlert("没改成", e.message)
                }
            }
        }
    }
}

/// 新建任务
final class NewTaskViewController: UIViewController {
    var onCreated: (() -> Void)?

    private let titleField = UITextField()
    private let detailView = UITextView()
    private let assigneeButton = UIButton(type: .system)
    private var assignee = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "新建任务"
        view.backgroundColor = UIColor.white
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "建好", style: .done, target: self, action: #selector(createTapped))

        titleField.placeholder = "任务标题"
        titleField.font = UIFont.systemFont(ofSize: 17)
        titleField.borderStyle = .roundedRect
        titleField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleField)

        assigneeButton.setTitle("派给谁：点这里选", for: .normal)
        assigneeButton.titleLabel?.font = UIFont.systemFont(ofSize: 16)
        assigneeButton.contentHorizontalAlignment = .left
        assigneeButton.layer.cornerRadius = 8
        assigneeButton.layer.borderWidth = 0.5
        assigneeButton.layer.borderColor = UIColor.lightGray.cgColor
        assigneeButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        assigneeButton.addTarget(self, action: #selector(assigneeTapped), for: .touchUpInside)
        assigneeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(assigneeButton)

        let detailTitle = UILabel()
        detailTitle.text = "详情"
        detailTitle.font = UIFont.systemFont(ofSize: 14)
        detailTitle.textColor = UIColor.gray
        detailTitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(detailTitle)

        detailView.font = UIFont.systemFont(ofSize: 16)
        detailView.layer.cornerRadius = 8
        detailView.layer.borderWidth = 0.5
        detailView.layer.borderColor = UIColor.lightGray.cgColor
        detailView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(detailView)

        NSLayoutConstraint.activate([
            titleField.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            titleField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            titleField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            titleField.heightAnchor.constraint(equalToConstant: 46),

            assigneeButton.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 14),
            assigneeButton.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            assigneeButton.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            assigneeButton.heightAnchor.constraint(equalToConstant: 46),

            detailTitle.topAnchor.constraint(equalTo: assigneeButton.bottomAnchor, constant: 16),
            detailTitle.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),

            detailView.topAnchor.constraint(equalTo: detailTitle.bottomAnchor, constant: 6),
            detailView.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            detailView.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            detailView.heightAnchor.constraint(equalToConstant: 180)
        ])
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func assigneeTapped() {
        let sheet = UIAlertController(title: "派给谁", message: nil, preferredStyle: .actionSheet)
        for employee in EmployeeStore.shared.employees {
            sheet.addAction(UIAlertAction(title: employee.name, style: .default) { [weak self] _ in
                self?.assignee = employee.name
                self?.assigneeButton.setTitle("派给谁：" + employee.name, for: .normal)
            })
        }
        sheet.addAction(UIAlertAction(title: "不指定（服务器自动派）", style: .default) { [weak self] _ in
            self?.assignee = ""
            self?.assigneeButton.setTitle("派给谁：不指定，服务器自动派", for: .normal)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = assigneeButton
            pop.sourceRect = assigneeButton.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func createTapped() {
        let title = (titleField.text ?? "").trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else {
            wbAlert("标题还没写", "写个标题再建")
            return
        }
        APIClient.shared.createBoardTask(title: title, detail: detailView.text ?? "",
                                         assignee: assignee) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success:
                    self.onCreated?()
                    self.dismiss(animated: true, completion: nil)
                case .failure(let e):
                    self.wbAlert("没建上", e.message)
                }
            }
        }
    }
}
