import UIKit

/// 看板：任务列表，点进去看详情，可以取消/完成，右上角新建。
final class BoardViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let tableView = UITableView()
    private var tasks: [BoardTask] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "看板"
        view.backgroundColor = UIColor.white
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(newTaskTapped))

        tableView.dataSource = self
        tableView.delegate = self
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
                    // 没做完的排前面，新的排前面
                    self.tasks = list.sorted {
                        if $0.isFinished != $1.isFinished { return !$0.isFinished }
                        return $0.createdTs > $1.createdTs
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

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(tasks.count, 1)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return tasks.isEmpty ? 70 : UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView,
                   estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return 78
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if tasks.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "看板上还没有任务，点右上角 + 新建，或者在 DM 里勾选派活"
            cell.textLabel?.numberOfLines = 0
            cell.textLabel?.textColor = UIColor.gray
            cell.selectionStyle = .none
            return cell
        }
        let cell = tableView.dequeueReusableCell(
            withIdentifier: BoardCell.reuseId, for: indexPath) as! BoardCell
        cell.configure(task: tasks[indexPath.row])
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < tasks.count else { return }
        let detail = BoardDetailViewController(task: tasks[indexPath.row])
        detail.onChanged = { [weak self] in self?.load() }
        navigationController?.pushViewController(detail, animated: true)
    }
}

final class BoardCell: UITableViewCell {
    static let reuseId = "BoardCell"

    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let statusLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        titleLabel.font = UIFont.boldSystemFont(ofSize: 16)
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        metaLabel.font = UIFont.systemFont(ofSize: 13)
        metaLabel.textColor = UIColor.gray
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(metaLabel)

        statusLabel.font = UIFont.boldSystemFont(ofSize: 13)
        statusLabel.textAlignment = .center
        statusLabel.layer.cornerRadius = 6
        statusLabel.layer.masksToBounds = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -34),
            statusLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            statusLabel.widthAnchor.constraint(equalToConstant: 64),
            statusLabel.heightAnchor.constraint(equalToConstant: 24),

            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: statusLabel.leadingAnchor, constant: -10),

            metaLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            metaLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            metaLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(task: BoardTask) {
        titleLabel.text = task.title.isEmpty ? "（没标题）" : task.title
        var meta = "派给：" + (task.assignee.isEmpty ? "没指定" : task.assignee)
        if task.createdTs > 0 {
            meta += " · " + WBFormat.time(task.createdTs)
        }
        metaLabel.text = meta
        statusLabel.text = task.statusText
        switch task.statusText {
        case "进行中":
            statusLabel.backgroundColor = WBColor.busy.withAlphaComponent(0.18)
            statusLabel.textColor = WBColor.busy
        case "已完成":
            statusLabel.backgroundColor = WBColor.online.withAlphaComponent(0.18)
            statusLabel.textColor = WBColor.online
        case "已取消", "失败":
            statusLabel.backgroundColor = UIColor.gray.withAlphaComponent(0.18)
            statusLabel.textColor = UIColor.gray
        default:
            statusLabel.backgroundColor = WBColor.accent.withAlphaComponent(0.15)
            statusLabel.textColor = WBColor.accent
        }
        titleLabel.textColor = task.isFinished ? UIColor.gray : UIColor.black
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
