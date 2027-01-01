import UIKit

/// 搜索聊天记录：从哪个窗口进来就只搜哪个窗口
/// （群聊搜群聊，单独窗口搜单独的），搜索词高亮，点词条定位到原消息。
final class SearchViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UISearchBarDelegate {

    let channel: String
    let scopeTitle: String
    /// 点词条时回调（回到原窗口定位）；没设就自己推一个定位好的窗口
    var onSelectMessage: ((Message, String) -> Void)?

    /// 搜索页也显示聊天背景（全局一份，点搜索不打断播放）
    private let bgView = WBChatBackgroundView()
    private let searchBar = UISearchBar()
    private let tableView = UITableView()
    private let emptyLabel = UILabel()
    private var results: [Message] = []
    private var currentQuery = ""

    init(channel: String, scopeTitle: String) {
        self.channel = channel
        self.scopeTitle = scopeTitle
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "搜索记录"
        view.backgroundColor = UIColor.white
        bgView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bgView)
        bgView.wbPin(to: view)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appearanceChanged),
            name: .wbAppearanceChanged, object: nil)

        searchBar.placeholder = "在\(scopeTitle)里搜"
        // 搜索框半透明，底下背景看得见
        searchBar.backgroundImage = UIImage()
        searchBar.barTintColor = UIColor.white.withAlphaComponent(0.85)
        searchBar.delegate = self
        searchBar.returnKeyType = .search
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.register(SearchCell.self, forCellReuseIdentifier: "SearchCell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        emptyLabel.text = "输入关键词，点搜索\n只搜\(scopeTitle)里的记录"
        emptyLabel.numberOfLines = 0
        emptyLabel.textColor = UIColor.white
        emptyLabel.layer.shadowColor = UIColor.black.cgColor
        emptyLabel.layer.shadowOpacity = 0.6
        emptyLabel.layer.shadowRadius = 3
        emptyLabel.layer.shadowOffset = .zero
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30)
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.searchBar.becomeFirstResponder()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        bgView.setActive(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        bgView.setActive(false)
    }

    @objc private func appearanceChanged() {
        bgView.reload()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let q = (searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        currentQuery = q
        searchBar.resignFirstResponder()
        emptyLabel.text = "正在搜…"
        emptyLabel.isHidden = false
        APIClient.shared.search(query: q, channel: channel) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let list):
                    // 服务器已按窗口过滤，这里再兜一层，绝不混进别的窗口
                    self.results = list.filter { $0.channel == self.channel && $0.kind != "resource_update" && $0.kind != "system" && $0.kind != "quota" }
                    self.tableView.reloadData()
                    self.emptyLabel.isHidden = !self.results.isEmpty
                    if self.results.isEmpty {
                        self.emptyLabel.text = "\(self.scopeTitle)里没搜到「\(q)」"
                    }
                case .failure(let e):
                    self.emptyLabel.isHidden = false
                    self.emptyLabel.text = "搜索失败：" + e.message
                }
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return results.count
    }

    /// 正文片段：搜索词在长文深处时截到词附近，不然高亮看不见
    private func snippet(body: String, query: String) -> String {
        let ns = body as NSString
        let found = ns.range(of: query, options: .caseInsensitive)
        guard found.location != NSNotFound, ns.length > 120 else { return body }
        let start = max(0, found.location - 40)
        let end = min(ns.length, found.location + found.length + 80)
        var text = ns.substring(with: NSRange(location: start, length: end - start))
        if start > 0 { text = "…" + text }
        if end < ns.length { text += "…" }
        return text
    }

    /// 搜索词黄底高亮（所有出现处）
    private func highlightedText(_ body: String, query: String) -> NSAttributedString {
        let attr = NSMutableAttributedString(
            string: body,
            attributes: [.font: UIFont.systemFont(ofSize: 16),
                         .foregroundColor: UIColor.black])
        guard !query.isEmpty else { return attr }
        let ns = body as NSString
        var searchRange = NSRange(location: 0, length: ns.length)
        while searchRange.length > 0 {
            let found = ns.range(of: query, options: .caseInsensitive, range: searchRange)
            if found.location == NSNotFound { break }
            attr.addAttributes(
                [.backgroundColor: UIColor.systemYellow,
                 .foregroundColor: UIColor.black,
                 .font: UIFont.boldSystemFont(ofSize: 16)],
                range: found)
            let next = found.location + max(found.length, 1)
            if next >= ns.length { break }
            searchRange = NSRange(location: next, length: ns.length - next)
        }
        return attr
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchCell", for: indexPath)
        let msg = results[indexPath.row]
        var body = msg.displayText
        if body.isEmpty, let res = msg.resource {
            body = "[\(res.mediaKind)] " + res.name
        }
        if msg.recalled { body = "这条消息撤回了" }
        cell.textLabel?.attributedText = highlightedText(
            snippet(body: body, query: currentQuery), query: currentQuery)
        cell.textLabel?.numberOfLines = 2
        cell.detailTextLabel?.text = "\(msg.displayName) · \(scopeTitle) · \(WBFormat.time(msg.ts))"
        cell.detailTextLabel?.textColor = UIColor.darkGray
        // 结果行半透明白底，压在背景上字看得清，背景也透得出来
        cell.backgroundColor = UIColor.white.withAlphaComponent(0.82)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let msg = results[indexPath.row]
        if let onSelectMessage = onSelectMessage {
            onSelectMessage(msg, currentQuery)
            return
        }
        // 没回调就推一个窗口，打开直接定位到这条
        let isDM = channel.hasPrefix("dm:")
        let vc = ChatViewController(channel: channel, title: scopeTitle, isDM: isDM)
        vc.focusMessageId = msg.id
        vc.focusQuery = currentQuery
        navigationController?.pushViewController(vc, animated: true)
    }
}


final class SearchCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
