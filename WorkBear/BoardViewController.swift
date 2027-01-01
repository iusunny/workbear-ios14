import UIKit

/// 看板：按「进行中 / 已完成」分组。进行中置顶、卡片突出；
/// 已完成默认折叠、灰显，点头部展开。点卡片看详情，右上角新建。
final class BoardViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UIScrollViewDelegate {

    private let tableView = UITableView()
    private let statsStack = UIStackView()
    private var statLabels: [UILabel] = []          // 进行中/已完成/卡住 大数字
    private let employeeScroll = UIScrollView()
    private let employeePageControl = UIPageControl()
    private var employeeGridBuiltWidth: CGFloat = 0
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

        buildStatsHeader()
        buildEmployeeGrid()

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.register(BoardCell.self, forCellReuseIdentifier: BoardCell.reuseId)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: employeePageControl.bottomAnchor, constant: 2),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(employeesUpdated),
            name: .wbEmployeesUpdated, object: nil)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        tableView.refreshControl = refresh
    }

    // MARK: - 顶部大数字 + 员工状态 3x3

    /// 卡住 = 失败，或没结束但派了超过 48 小时还没完
    static func isStuck(_ task: BoardTask) -> Bool {
        if task.statusText == "失败" { return true }
        if task.isFinished || task.createdTs <= 0 { return false }
        return Date().timeIntervalSince1970 - task.createdTs > 48 * 3600
    }

    private func buildStatsHeader() {
        statsStack.axis = .horizontal
        statsStack.distribution = .fillEqually
        statsStack.spacing = 10
        statsStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statsStack)
        NSLayoutConstraint.activate([
            statsStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            statsStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            statsStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            statsStack.heightAnchor.constraint(equalToConstant: 82)
        ])
        let tiles: [(title: String, color: UIColor, action: Selector)] = [
            ("进行中", WBColor.busy, #selector(statActiveTapped)),
            ("已完成", WBColor.online, #selector(statFinishedTapped)),
            ("卡住", WBColor.danger, #selector(statStuckTapped))
        ]
        for tile in tiles {
            let card = UIView()
            card.backgroundColor = .white
            card.layer.cornerRadius = 14
            card.layer.shadowColor = UIColor.black.cgColor
            card.layer.shadowOpacity = 0.08
            card.layer.shadowOffset = CGSize(width: 0, height: 1)
            card.layer.shadowRadius = 3
            card.addGestureRecognizer(UITapGestureRecognizer(target: self, action: tile.action))

            let number = UILabel()
            number.text = "0"
            number.font = UIFont.boldSystemFont(ofSize: 34)
            number.textColor = tile.color
            number.textAlignment = .center
            number.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(number)
            statLabels.append(number)

            let label = UILabel()
            label.text = tile.title
            label.font = UIFont.boldSystemFont(ofSize: 14)
            label.textColor = UIColor.darkGray
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(label)

            NSLayoutConstraint.activate([
                number.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
                number.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                number.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                label.topAnchor.constraint(equalTo: number.bottomAnchor, constant: 1),
                label.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: card.trailingAnchor)
            ])
            statsStack.addArrangedSubview(card)
        }
    }

    private func buildEmployeeGrid() {
        let title = UILabel()
        title.text = "员工状态"
        title.font = UIFont.boldSystemFont(ofSize: 16)
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)

        employeeScroll.isPagingEnabled = true
        employeeScroll.showsHorizontalScrollIndicator = false
        employeeScroll.delegate = self
        employeeScroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(employeeScroll)

        employeePageControl.pageIndicatorTintColor = UIColor.lightGray
        employeePageControl.currentPageIndicatorTintColor = WBColor.accent
        employeePageControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(employeePageControl)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: statsStack.bottomAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),

            employeeScroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            employeeScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            employeeScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            employeeScroll.heightAnchor.constraint(equalToConstant: 198),

            employeePageControl.topAnchor.constraint(equalTo: employeeScroll.bottomAnchor),
            employeePageControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            employeePageControl.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = employeeScroll.bounds.width
        if w > 0 && abs(w - employeeGridBuiltWidth) > 1 {
            employeeGridBuiltWidth = w
            rebuildEmployeeGrid()
        }
    }

    @objc private func employeesUpdated() {
        employeeGridBuiltWidth = 0
        view.setNeedsLayout()
    }

    /// 员工状态 3x3 一页最多 9 个，多了左右滑分页，小圆点指示
    private func rebuildEmployeeGrid() {
        employeeScroll.subviews.forEach { $0.removeFromSuperview() }
        let employees = EmployeeStore.shared.employees
        let pageW = employeeScroll.bounds.width
        let pageH = employeeScroll.bounds.height
        guard pageW > 0 else { return }
        let pages = max(1, Int(ceil(Double(employees.count) / 9.0)))
        employeePageControl.numberOfPages = pages
        employeePageControl.isHidden = pages <= 1
        employeeScroll.contentSize = CGSize(width: pageW * CGFloat(pages), height: pageH)

        let gap: CGFloat = 8
        let cellW = (pageW - gap * 2) / 3
        let cellH = (pageH - gap * 2) / 3
        for (i, employee) in employees.enumerated() {
            let page = i / 9
            let slot = i % 9
            let col = slot % 3
            let row = slot / 3
            let x = CGFloat(page) * pageW + CGFloat(col) * (cellW + gap)
            let y = CGFloat(row) * (cellH + gap)
            let card = UIButton(type: .system)
            card.frame = CGRect(x: x, y: y, width: cellW, height: cellH)
            card.backgroundColor = .white
            card.layer.cornerRadius = 12
            card.tag = i
            card.addTarget(self, action: #selector(employeeCardTapped(_:)), for: .touchUpInside)
            employeeScroll.addSubview(card)

            let avatar = UIImageView()
            avatar.frame = CGRect(x: 10, y: 8, width: 34, height: 34)
            avatar.layer.cornerRadius = 8
            avatar.layer.masksToBounds = true
            avatar.contentMode = .scaleAspectFill
            avatar.wbLoad(urlString: employee.avatarURL,
                          placeholder: wbAvatarPlaceholder(name: employee.name, size: 68))
            avatar.isUserInteractionEnabled = false
            card.addSubview(avatar)

            let dot = UIView()
            dot.frame = CGRect(x: 38, y: 36, width: 11, height: 11)
            dot.layer.cornerRadius = 5.5
            dot.layer.borderWidth = 2
            dot.layer.borderColor = UIColor.white.cgColor
            dot.backgroundColor = employee.busy ? WBColor.busy
                : (employee.online ? WBColor.online : WBColor.offline)
            dot.isUserInteractionEnabled = false
            card.addSubview(dot)

            let name = UILabel()
            name.frame = CGRect(x: 50, y: 8, width: cellW - 56, height: 20)
            name.text = employee.name
            name.font = UIFont.boldSystemFont(ofSize: 15)
            name.textColor = .black
            name.isUserInteractionEnabled = false
            card.addSubview(name)

            let status = UILabel()
            status.frame = CGRect(x: 50, y: 28, width: cellW - 56, height: 16)
            status.text = employee.statusText
            status.font = UIFont.systemFont(ofSize: 12)
            status.textColor = dot.backgroundColor
            status.isUserInteractionEnabled = false
            card.addSubview(status)

            let quota = UILabel()
            quota.frame = CGRect(x: 10, y: cellH - 20, width: cellW - 20, height: 16)
            if let pct = employee.quotaWeekPct {
                quota.text = "周额已用 \(Int(pct.rounded()))%"
            } else {
                quota.text = "周额 —"
            }
            quota.font = UIFont.systemFont(ofSize: 12)
            quota.textColor = UIColor.gray
            quota.isUserInteractionEnabled = false
            card.addSubview(quota)
        }
        if employees.isEmpty {
            let label = UILabel()
            label.frame = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            label.text = "还没拉到员工状态"
            label.textAlignment = .center
            label.textColor = UIColor.gray
            employeeScroll.addSubview(label)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === employeeScroll, scrollView.bounds.width > 0 else { return }
        employeePageControl.currentPage =
            Int(round(scrollView.contentOffset.x / scrollView.bounds.width))
    }

    @objc private func employeeCardTapped(_ sender: UIButton) {
        let employees = EmployeeStore.shared.employees
        guard sender.tag < employees.count else { return }
        let employee = employees[sender.tag]
        let dm = ChatViewController(channel: "dm:" + employee.name,
                                    title: employee.name, isDM: true)
        navigationController?.pushViewController(dm, animated: true)
    }

    @objc private func statActiveTapped() {
        guard !activeTasks.isEmpty else { return }
        tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: true)
    }

    @objc private func statFinishedTapped() {
        if !finishedExpanded { toggleFinished() }
        if !finishedTasks.isEmpty {
            tableView.scrollToRow(at: IndexPath(row: 0, section: 1), at: .top, animated: true)
        }
    }

    @objc private func statStuckTapped() {
        if let idx = activeTasks.firstIndex(where: { BoardViewController.isStuck($0) }) {
            tableView.scrollToRow(at: IndexPath(row: idx, section: 0), at: .top, animated: true)
        } else {
            wbToast("没有卡住的任务")
        }
    }

    private func updateStats() {
        let stuck = activeTasks.filter { BoardViewController.isStuck($0) }.count
        let doing = activeTasks.count - stuck
        let done = finishedTasks.filter { $0.statusText == "已完成" }.count
        guard statLabels.count == 3 else { return }
        statLabels[0].text = "\(doing)"
        statLabels[1].text = "\(done)"
        statLabels[2].text = "\(stuck)"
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
                        if BoardViewController.isStuck(t) { return 0 }
                        switch t.statusText {
                        case "进行中": return 1
                        case "待办": return 2
                        default: return 3
                        }
                    }
                    self.activeTasks = list.filter { !$0.isFinished }.sorted {
                        if rank($0) != rank($1) { return rank($0) < rank($1) }
                        return $0.createdTs > $1.createdTs
                    }
                    self.finishedTasks = list.filter { $0.isFinished }.sorted {
                        $0.updatedTs > $1.updatedTs
                    }
                    self.updateStats()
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

        let stuck = BoardViewController.isStuck(task)
        statusLabel.text = stuck ? "卡住" : task.statusText
        let color: UIColor
        switch stuck ? "卡住" : task.statusText {
        case "进行中": color = WBColor.busy
        case "已完成": color = WBColor.online
        case "已取消": color = UIColor.gray
        case "失败", "卡住": color = WBColor.danger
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
        if !task.source.isEmpty { meta += "\n来源：" + task.source }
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
            // 催办（老板2027-01-02定）：点一下立刻叫醒负责人干活，
            // 换链活另外有一分钟自动催办，这个是手动催任何任务。
            let nudgeButton = UIButton(type: .system)
            nudgeButton.setTitle("催办", for: .normal)
            nudgeButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
            nudgeButton.backgroundColor = UIColor.systemOrange
            nudgeButton.setTitleColor(.white, for: .normal)
            nudgeButton.layer.cornerRadius = 10
            nudgeButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
            nudgeButton.addTarget(self, action: #selector(nudgeTapped), for: .touchUpInside)
            stack.addArrangedSubview(nudgeButton)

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

    @objc private func nudgeTapped() {
        APIClient.shared.nudgeBoardTask(id: task.id) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success:
                    self.wbToast("已催办" + (self.task.assignee.isEmpty ? "" : " " + self.task.assignee))
                case .failure(let e):
                    self.wbAlert("催办没发出去", e.message)
                }
            }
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
