import UIKit
import AVFoundation
import AVKit

/// 下载列表：排队下载，进度条，暂停/继续/删除。
/// 下完的图片/视频可以存相册、直接播放；文件分享打开。
final class DownloadsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let tableView = UITableView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "下载列表"
        view.backgroundColor = UIColor.white

        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(DownloadCell.self, forCellReuseIdentifier: DownloadCell.reuseId)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.wbPin(to: view)

        NotificationCenter.default.addObserver(
            self, selector: #selector(downloadsChanged),
            name: .wbDownloadsChanged, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(downloadNotice(_:)),
            name: .wbDownloadNotice, object: nil)
    }

    @objc private func downloadsChanged() {
        tableView.reloadData()
    }

    @objc private func downloadNotice(_ note: Notification) {
        guard view.window != nil, let text = note.object as? String else { return }
        wbToast(text)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(DownloadManager.shared.items.count, 1)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return DownloadManager.shared.items.isEmpty ? 80 : 92
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let items = DownloadManager.shared.items
        if items.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "下载列表是空的。\n在聊天里点图片/视频/文件右下角的下载按钮，就会排到这里下。"
            cell.textLabel?.numberOfLines = 0
            cell.textLabel?.textColor = UIColor.gray
            cell.selectionStyle = .none
            return cell
        }
        let item = items[indexPath.row]
        let cell = tableView.dequeueReusableCell(
            withIdentifier: DownloadCell.reuseId, for: indexPath) as! DownloadCell
        cell.configure(item: item)
        cell.onPause = { DownloadManager.shared.pause(itemId: item.id) }
        cell.onResume = { DownloadManager.shared.resume(itemId: item.id) }
        cell.onDelete = { [weak self] in self?.confirmDelete(item: item) }
        cell.onSaveAlbum = { [weak self] in
            DownloadManager.shared.saveToAlbum(item: item) { ok, text in
                self?.wbToast(text)
                _ = ok
            }
        }
        cell.onShare = { [weak self] in self?.share(item: item) }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let items = DownloadManager.shared.items
        guard indexPath.row < items.count else { return }
        let item = items[indexPath.row]
        guard item.state == "done", let url = DownloadManager.shared.localURL(for: item) else {
            if item.state == "waiting" {
                wbToast("链接过期了，已经喊员工换新，等新链接回来自动接着下")
            }
            return
        }
        switch item.kind {
        case "image":
            var res = WBResource()
            res.id = item.resourceId
            res.name = item.name
            res.kind = "image"
            res.url = url.absoluteString
            let viewer = MediaViewerViewController(resources: [res], startIndex: 0)
            viewer.modalPresentationStyle = .fullScreen
            present(viewer, animated: true, completion: nil)
        case "video":
            let player = AVPlayer(url: url)
            let playerVC = AVPlayerViewController()
            playerVC.player = player
            present(playerVC, animated: true) { player.play() }
        default:
            share(item: item)
        }
    }

    private func confirmDelete(item: DownloadItem) {
        let alert = UIAlertController(
            title: "删掉这条下载？",
            message: item.state == "done" ? "下好的文件也会一起删掉（相册里的不受影响）" : item.name,
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "先不删", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "删掉", style: .destructive) { _ in
            DownloadManager.shared.remove(itemId: item.id)
        })
        present(alert, animated: true, completion: nil)
    }

    private func share(item: DownloadItem) {
        guard let url = DownloadManager.shared.localURL(for: item) else {
            wbToast("文件不在了，重新下载吧")
            return
        }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }
}

final class DownloadCell: UITableViewCell {
    static let reuseId = "DownloadCell"

    var onPause: (() -> Void)?
    var onResume: (() -> Void)?
    var onDelete: (() -> Void)?
    var onSaveAlbum: (() -> Void)?
    var onShare: (() -> Void)?

    private let thumbView = UIImageView()
    private let thumbFallbackLabel = UILabel()
    private let nameLabel = UILabel()
    private let stateLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let pauseButton = UIButton(type: .system)
    private let resumeButton = UIButton(type: .system)
    private let albumButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .default

        thumbView.contentMode = .scaleAspectFill
        thumbView.layer.cornerRadius = 8
        thumbView.layer.masksToBounds = true
        thumbView.backgroundColor = UIColor(white: 0.16, alpha: 1)
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumbView)

        thumbFallbackLabel.font = UIFont.systemFont(ofSize: 9)
        thumbFallbackLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        thumbFallbackLabel.textAlignment = .center
        thumbFallbackLabel.numberOfLines = 0
        thumbFallbackLabel.lineBreakMode = .byTruncatingMiddle
        thumbFallbackLabel.isHidden = true
        thumbFallbackLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(thumbFallbackLabel)
        NSLayoutConstraint.activate([
            thumbFallbackLabel.leadingAnchor.constraint(equalTo: thumbView.leadingAnchor, constant: 2),
            thumbFallbackLabel.trailingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: -2),
            thumbFallbackLabel.centerYAnchor.constraint(equalTo: thumbView.centerYAnchor)
        ])

        nameLabel.font = UIFont.systemFont(ofSize: 15)
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        stateLabel.font = UIFont.systemFont(ofSize: 12)
        stateLabel.textColor = UIColor.gray
        stateLabel.numberOfLines = 1
        stateLabel.lineBreakMode = .byTruncatingTail
        stateLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stateLabel)

        progressView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(progressView)

        for (button, title, action) in [
            (pauseButton, "暂停", #selector(pauseTapped)),
            (resumeButton, "继续", #selector(resumeTapped)),
            (albumButton, "存相册", #selector(albumTapped)),
            (shareButton, "分享打开", #selector(shareTapped)),
            (deleteButton, "删除", #selector(deleteTapped))
        ] {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 13)
            button.addTarget(self, action: action, for: .touchUpInside)
            button.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(button)
        }
        deleteButton.setTitleColor(WBColor.danger, for: .normal)

        NSLayoutConstraint.activate([
            thumbView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            thumbView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 56),
            thumbView.heightAnchor.constraint(equalToConstant: 56),

            nameLabel.leadingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: 10),
            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),

            stateLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            stateLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),
            stateLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),

            progressView.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            progressView.topAnchor.constraint(equalTo: stateLabel.bottomAnchor, constant: 6),
            progressView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            progressView.heightAnchor.constraint(equalToConstant: 5),

            pauseButton.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            pauseButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            resumeButton.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            resumeButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            albumButton.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            albumButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            shareButton.leadingAnchor.constraint(equalTo: albumButton.trailingAnchor, constant: 16),
            shareButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            deleteButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            deleteButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onPause = nil
        onResume = nil
        onDelete = nil
        onSaveAlbum = nil
        onShare = nil
        thumbView.image = nil
        thumbFallbackLabel.isHidden = true
    }

    @objc private func pauseTapped() { onPause?() }
    @objc private func resumeTapped() { onResume?() }
    @objc private func albumTapped() { onSaveAlbum?() }
    @objc private func shareTapped() { onShare?() }
    @objc private func deleteTapped() { onDelete?() }

    func configure(item: DownloadItem) {
        nameLabel.text = item.name
        var state = item.stateText
        if item.size > 0 {
            state += " · " + WBFormat.size(item.size)
        }
        stateLabel.text = state
        stateLabel.textColor = item.state == "waiting" ? WBColor.busy
            : item.state == "failed" ? WBColor.danger : UIColor.gray

        progressView.progress = Float(item.progress)
        progressView.isHidden = item.state == "done"
        progressView.progressTintColor = WBColor.accent

        pauseButton.isHidden = !(item.state == "downloading" || item.state == "queued")
        resumeButton.isHidden = !(item.state == "paused" || item.state == "failed"
                                  || item.state == "waiting")
        let isMedia = item.kind == "image" || item.kind == "video"
        albumButton.isHidden = !(item.state == "done" && isMedia)
        shareButton.isHidden = item.state != "done"
        if item.state == "done" && !isMedia {
            // 文件没存相册按钮，分享按钮挪到最左
            shareButton.isHidden = false
        }

        thumbFallbackLabel.isHidden = true
        switch item.kind {
        case "image":
            if item.state == "done", let url = DownloadManager.shared.localURL(for: item) {
                thumbView.image = UIImage(contentsOfFile: url.path)
                showThumbFallback(item: item, failed: thumbView.image == nil)
            } else {
                thumbView.wbLoad(urlString: item.thumbUrl ?? item.url) { [weak self] ok in
                    guard let self = self, self.nameLabel.text == item.name else { return }
                    if !ok && item.thumbUrl != nil {
                        self.thumbView.wbLoad(urlString: item.url) { [weak self] ok2 in
                            self?.showThumbFallback(item: item, failed: !ok2)
                        }
                    } else {
                        self.showThumbFallback(item: item, failed: !ok)
                    }
                }
            }
        case "video":
            if item.state == "done", let url = DownloadManager.shared.localURL(for: item) {
                thumbView.wbLoadVideoCover(thumbUrl: item.thumbUrl,
                                           videoUrl: url.absoluteString) { [weak self] ok in
                    guard let self = self, self.nameLabel.text == item.name else { return }
                    self.showThumbFallback(item: item, failed: !ok)
                }
            } else {
                thumbView.wbLoadVideoCover(thumbUrl: item.thumbUrl,
                                           videoUrl: item.url) { [weak self] ok in
                    guard let self = self, self.nameLabel.text == item.name else { return }
                    self.showThumbFallback(item: item, failed: !ok)
                }
            }
        case "voice":
            thumbView.image = UIImage(systemName: "mic.fill")
            thumbView.tintColor = WBColor.accent
            thumbView.contentMode = .center
        default:
            thumbView.image = UIImage(systemName: "doc.fill")
            thumbView.tintColor = WBColor.accent
            thumbView.contentMode = .center
        }
        if item.kind == "image" || item.kind == "video" {
            thumbView.contentMode = .scaleAspectFill
        }
    }

    /// 封面没出来：小图位置显示文件名+大小，别纯黑（右边本来也有名字，这里兜底）
    private func showThumbFallback(item: DownloadItem, failed: Bool) {
        guard failed else {
            thumbFallbackLabel.isHidden = true
            return
        }
        var text = item.name
        let sizeText = WBFormat.size(item.size)
        if !sizeText.isEmpty { text += "\n" + sizeText }
        thumbFallbackLabel.text = text
        thumbFallbackLabel.isHidden = false
        contentView.bringSubviewToFront(thumbFallbackLabel)
    }
}
