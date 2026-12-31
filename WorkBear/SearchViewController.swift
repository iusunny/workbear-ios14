import UIKit

/// 搜索聊天记录
final class SearchViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UISearchBarDelegate {

    private let searchBar = UISearchBar()
    private let tableView = UITableView()
    private let emptyLabel = UILabel()
    private var results: [Message] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "搜索记录"
        view.backgroundColor = UIColor.white

        searchBar.placeholder = "输入关键词搜聊天记录"
        searchBar.delegate = self
        searchBar.returnKeyType = .search
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SearchCell.self, forCellReuseIdentifier: "SearchCell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        emptyLabel.text = "输入关键词，点搜索"
        emptyLabel.textColor = UIColor.gray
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

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let q = (searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searchBar.resignFirstResponder()
        emptyLabel.text = "正在搜…"
        emptyLabel.isHidden = false
        APIClient.shared.search(query: q) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let list):
                    self.results = list
                    self.tableView.reloadData()
                    self.emptyLabel.isHidden = !list.isEmpty
                    if list.isEmpty { self.emptyLabel.text = "没搜到「\(q)」" }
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

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchCell", for: indexPath)
        let msg = results[indexPath.row]
        let channelName: String
        if msg.channel == "group" {
            channelName = "群聊"
        } else if msg.channel.hasPrefix("dm:") {
            channelName = "和" + String(msg.channel.dropFirst(3)) + "的私聊"
        } else {
            channelName = msg.channel
        }
        var body = msg.displayText
        if body.isEmpty, let res = msg.resource {
            body = "[\(res.mediaKind)] " + res.name
        }
        if msg.recalled { body = "这条消息撤回了" }
        cell.textLabel?.text = body
        cell.textLabel?.numberOfLines = 2
        cell.detailTextLabel?.text = "\(msg.displayName) · \(channelName) · \(WBFormat.time(msg.ts))"
        cell.detailTextLabel?.textColor = UIColor.gray
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let msg = results[indexPath.row]
        // 点结果跳到对应窗口
        let vc: ChatViewController
        if msg.channel == "group" {
            vc = ChatViewController(channel: "group", title: "群聊", isDM: false)
        } else if msg.channel.hasPrefix("dm:") {
            let name = String(msg.channel.dropFirst(3))
            vc = ChatViewController(channel: msg.channel, title: name, isDM: true)
        } else {
            return
        }
        navigationController?.pushViewController(vc, animated: true)
    }
}


final class SearchCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
