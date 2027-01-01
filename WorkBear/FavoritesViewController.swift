import UIKit

/// 收藏：长按任何消息点「收藏」，存在手机本地，边栏底部「收藏」进来，
/// 点一条回到原窗口定位到那条消息。左滑删掉收藏。
struct FavoriteItem: Codable {
    var messageId: String
    var channel: String        // group / dm:员工名
    var channelTitle: String   // 群聊 / 员工名
    var senderName: String
    var body: String           // 正文，或 [视频] 名字这类
    var thumbUrl: String?
    var ts: Double
    var savedAt: Double
}

enum FavoriteStore {
    private static let key = "wb_favorites_v1"

    static func all() -> [FavoriteItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([FavoriteItem].self, from: data)
        else { return [] }
        return list.sorted { $0.savedAt > $1.savedAt }
    }

    private static func save(_ list: [FavoriteItem]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func isFavorite(messageId: String, channel: String) -> Bool {
        return all().contains { $0.messageId == messageId && $0.channel == channel }
    }

    /// 收藏/取消收藏，返回现在是不是收藏了
    @discardableResult
    static func toggle(message: Message, channel: String, channelTitle: String) -> Bool {
        var list = all()
        if let idx = list.firstIndex(where: {
            $0.messageId == message.id && $0.channel == channel
        }) {
            list.remove(at: idx)
            save(list)
            return false
        }
        var body = message.displayText
        var thumb: String? = nil
        if let res = message.resource {
            thumb = res.thumbUrl
            if thumb == nil || thumb!.isEmpty {
                thumb = res.mediaKind == "image" ? res.url : nil
            }
            let label: String
            switch res.mediaKind {
            case "image": label = "[图片]"
            case "video": label = "[视频]"
            case "voice": label = "[语音]"
            case "link": label = "[链接]"
            default: label = "[文件]"
            }
            body = body.isEmpty ? label + " " + res.name
                                : body + "\n" + label + " " + res.name
        }
        if body.isEmpty { body = message.text }
        list.append(FavoriteItem(
            messageId: message.id,
            channel: channel,
            channelTitle: channelTitle,
            senderName: message.displayName,
            body: body,
            thumbUrl: thumb,
            ts: message.ts,
            savedAt: Date().timeIntervalSince1970))
        save(list)
        return true
    }

    static func remove(_ item: FavoriteItem) {
        save(all().filter {
            !($0.messageId == item.messageId && $0.channel == item.channel)
        })
    }
}

final class FavoritesViewController: UIViewController,
    UITableViewDataSource, UITableViewDelegate {

    /// 点收藏条回调（回到原窗口定位）
    var onSelectFavorite: ((FavoriteItem) -> Void)?

    private let tableView = UITableView()
    private let emptyLabel = UILabel()
    private var items: [FavoriteItem] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "收藏"
        view.backgroundColor = UIColor.white

        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(FavoriteCell.self, forCellReuseIdentifier: "FavoriteCell")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 72
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        emptyLabel.text = "还没有收藏\n长按任何消息，点「收藏」就存到这里"
        emptyLabel.numberOfLines = 0
        emptyLabel.textColor = UIColor.gray
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30)
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        items = FavoriteStore.all()
        tableView.reloadData()
        emptyLabel.isHidden = !items.isEmpty
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: "FavoriteCell", for: indexPath) as! FavoriteCell
        cell.configure(item: items[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelectFavorite?(items[indexPath.row])
    }

    func tableView(_ tableView: UITableView,
                   commit editingStyle: UITableViewCell.EditingStyle,
                   forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        FavoriteStore.remove(items[indexPath.row])
        items.remove(at: indexPath.row)
        tableView.deleteRows(at: [indexPath], with: .automatic)
        emptyLabel.isHidden = !items.isEmpty
    }

    func tableView(_ tableView: UITableView,
                   titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        return "取消收藏"
    }
}

final class FavoriteCell: UITableViewCell {
    private let thumbView = UIImageView()
    private let bodyLabel = UILabel()
    private let metaLabel = UILabel()
    private var thumbUrl: String?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
        thumbView.contentMode = .scaleAspectFill
        thumbView.clipsToBounds = true
        thumbView.layer.cornerRadius = 8
        thumbView.backgroundColor = UIColor(white: 0.92, alpha: 1)
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumbView)

        bodyLabel.font = UIFont.systemFont(ofSize: 16)
        bodyLabel.numberOfLines = 3
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bodyLabel)

        metaLabel.font = UIFont.systemFont(ofSize: 13)
        metaLabel.textColor = UIColor.gray
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(metaLabel)

        NSLayoutConstraint.activate([
            thumbView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            thumbView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 56),
            thumbView.heightAnchor.constraint(equalToConstant: 56),
            thumbView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 8),
            thumbView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -8),

            bodyLabel.leadingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: 12),
            bodyLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            bodyLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),

            metaLabel.leadingAnchor.constraint(equalTo: bodyLabel.leadingAnchor),
            metaLabel.trailingAnchor.constraint(equalTo: bodyLabel.trailingAnchor),
            metaLabel.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 4),
            metaLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumbView.image = nil
        thumbUrl = nil
    }

    func configure(item: FavoriteItem) {
        bodyLabel.text = item.body
        metaLabel.text = "\(item.senderName) · \(item.channelTitle) · \(WBFormat.time(item.ts))"
        thumbUrl = item.thumbUrl
        if let url = item.thumbUrl, !url.isEmpty {
            thumbView.isHidden = false
            ImageLoader.shared.loadImage(urlString: url) { [weak self] image in
                DispatchQueue.main.async {
                    guard let self = self, self.thumbUrl == url else { return }
                    self.thumbView.image = image
                }
            }
        } else {
            // 没图的收藏放个星星占位，排版不乱
            thumbView.isHidden = false
            thumbView.image = UIImage(systemName: "star.fill")
            thumbView.tintColor = UIColor.systemYellow
            thumbView.contentMode = .center
        }
        if item.thumbUrl != nil && !(item.thumbUrl!.isEmpty) {
            thumbView.contentMode = .scaleAspectFill
        }
    }
}
