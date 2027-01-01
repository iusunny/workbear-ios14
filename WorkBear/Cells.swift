import UIKit

// MARK: - 聊天消息格子（手动排版，高度自己算）

final class MessageCell: UITableViewCell {
    static let reuseId = "MessageCell"

    var onTapResource: (() -> Void)?
    var onDownload: (() -> Void)?
    var onTapVoice: (() -> Void)?
    var onTapLink: ((URL) -> Void)?

    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    private let timeLabel = UILabel()
    private let bubbleView = UIView()
    private let quoteLabel = UILabel()
    private let textLabel2 = UILabel()
    private let resourceContainer = UIView()
    private let mediaImageView = UIImageView()
    private let playIconView = UIImageView()
    private let fileIconView = UIImageView()
    private let fileTitleLabel = UILabel()
    private let fileSubLabel = UILabel()
    private let voiceLabel = UILabel()
    private let downloadButton = UIButton(type: .custom)
    private let expiredLabel = UILabel()
    private let coverFallbackLabel = UILabel()  // 封面没加载出来时显示文件名+大小，别纯黑
    private let systemLabel = UILabel()

    private var message: Message?
    private var quoteText: String?
    private var bodyLinks: [(range: NSRange, url: URL)] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        avatarView.layer.cornerRadius = 6
        avatarView.layer.masksToBounds = true
        avatarView.contentMode = .scaleAspectFill
        contentView.addSubview(avatarView)

        nameLabel.font = UIFont.systemFont(ofSize: 12)
        nameLabel.textColor = UIColor.darkGray
        contentView.addSubview(nameLabel)

        timeLabel.font = UIFont.systemFont(ofSize: 11)
        timeLabel.textColor = UIColor.gray
        contentView.addSubview(timeLabel)

        bubbleView.layer.cornerRadius = 10
        contentView.addSubview(bubbleView)

        quoteLabel.font = UIFont.systemFont(ofSize: 13)
        quoteLabel.textColor = UIColor.darkGray
        quoteLabel.numberOfLines = 2
        quoteLabel.backgroundColor = UIColor.black.withAlphaComponent(0.06)
        quoteLabel.layer.cornerRadius = 6
        quoteLabel.layer.masksToBounds = true
        bubbleView.addSubview(quoteLabel)

        textLabel2.font = UIFont.systemFont(ofSize: 16)
        textLabel2.numberOfLines = 0
        // 正文里的网址能点：蓝色下划线 + 点选命中判断（见 textTapped）
        textLabel2.isUserInteractionEnabled = true
        textLabel2.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(textTapped(_:))))
        bubbleView.addSubview(textLabel2)

        resourceContainer.layer.cornerRadius = 8
        resourceContainer.layer.masksToBounds = true
        bubbleView.addSubview(resourceContainer)

        mediaImageView.contentMode = .scaleAspectFill
        mediaImageView.layer.masksToBounds = true
        resourceContainer.addSubview(mediaImageView)

        playIconView.image = UIImage(systemName: "play.circle.fill")
        playIconView.tintColor = UIColor.white.withAlphaComponent(0.92)
        playIconView.contentMode = .scaleAspectFit
        resourceContainer.addSubview(playIconView)

        fileIconView.image = UIImage(systemName: "doc.fill")
        fileIconView.tintColor = WBColor.accent
        fileIconView.contentMode = .scaleAspectFit
        resourceContainer.addSubview(fileIconView)

        fileTitleLabel.font = UIFont.systemFont(ofSize: 15)
        fileTitleLabel.numberOfLines = 1
        fileTitleLabel.lineBreakMode = .byTruncatingMiddle
        resourceContainer.addSubview(fileTitleLabel)

        fileSubLabel.font = UIFont.systemFont(ofSize: 12)
        fileSubLabel.textColor = UIColor.gray
        resourceContainer.addSubview(fileSubLabel)

        voiceLabel.font = UIFont.systemFont(ofSize: 15)
        resourceContainer.addSubview(voiceLabel)

        // 每资源右下角下载按钮
        downloadButton.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        downloadButton.layer.cornerRadius = 15
        downloadButton.setImage(UIImage(systemName: "arrow.down"), for: .normal)
        downloadButton.tintColor = .white
        downloadButton.addTarget(self, action: #selector(downloadTapped), for: .touchUpInside)
        resourceContainer.addSubview(downloadButton)
        resourceContainer.bringSubviewToFront(downloadButton)

        expiredLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        expiredLabel.textColor = .white
        expiredLabel.textAlignment = .center
        expiredLabel.numberOfLines = 0
        expiredLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        expiredLabel.isHidden = true
        expiredLabel.isUserInteractionEnabled = false
        resourceContainer.addSubview(expiredLabel)

        coverFallbackLabel.font = UIFont.systemFont(ofSize: 14)
        coverFallbackLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        coverFallbackLabel.textAlignment = .center
        coverFallbackLabel.numberOfLines = 0
        coverFallbackLabel.lineBreakMode = .byTruncatingMiddle
        coverFallbackLabel.isHidden = true
        coverFallbackLabel.isUserInteractionEnabled = false
        resourceContainer.addSubview(coverFallbackLabel)
        // 封面/播放图标不吃点击，点击落到 resourceContainer 的手势上，点卡片就打开播放
        mediaImageView.isUserInteractionEnabled = false
        playIconView.isUserInteractionEnabled = false
        fileIconView.isUserInteractionEnabled = false

        let tap = UITapGestureRecognizer(target: self, action: #selector(resourceTapped))
        resourceContainer.addGestureRecognizer(tap)
        resourceContainer.isUserInteractionEnabled = true

        systemLabel.font = UIFont.systemFont(ofSize: 12)
        systemLabel.textColor = UIColor.gray
        systemLabel.textAlignment = .center
        systemLabel.numberOfLines = 0
        contentView.addSubview(systemLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onTapResource = nil
        onDownload = nil
        onTapVoice = nil
        onTapLink = nil
        bodyLinks = []
        textLabel2.attributedText = nil
        contentView.backgroundColor = .clear
        mediaImageView.image = nil
        avatarView.image = nil
        coverFallbackLabel.isHidden = true
        expiredLabel.isHidden = true
    }

    @objc private func downloadTapped() { onDownload?() }

    @objc private func resourceTapped() {
        if message?.resource?.mediaKind == "voice" {
            onTapVoice?()
        } else {
            onTapResource?()
        }
    }

    /// 正文排版：网址标蓝加下划线，并记下每段网址的位置供点选
    private func setBodyText(_ body: String?, color: UIColor = .black,
                             highlight: String? = nil) {
        bodyLinks = []
        guard let body = body, !body.isEmpty else {
            textLabel2.attributedText = nil
            return
        }
        let attr = NSMutableAttributedString(
            string: body,
            attributes: [.font: UIFont.systemFont(ofSize: 16),
                         .foregroundColor: color])
        // http(s):// 开头和 www. 开头的都算网址，www. 的补 https:// 再打开
        let pattern = "(?:https?://|www\\.)[^\\s<>\"'，。；：、）】]+"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = body as NSString
            for m in regex.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                var range = m.range
                var urlStr = ns.substring(with: range)
                while let last = urlStr.last, ".,;:!?)]".contains(last) {
                    urlStr.removeLast()
                    range.length -= 1
                }
                let openStr = urlStr.lowercased().hasPrefix("www.")
                    ? "https://" + urlStr : urlStr
                guard range.length > 0, let url = URL(string: openStr),
                      url.host != nil else { continue }
                attr.addAttributes(
                    [.foregroundColor: UIColor.systemBlue,
                     .underlineStyle: NSUnderlineStyle.single.rawValue],
                    range: range)
                bodyLinks.append((range: range, url: url))
            }
        }
        // 搜索定位：搜索词黄底高亮，一眼看到
        if let highlight = highlight, !highlight.isEmpty {
            let ns = body as NSString
            var searchRange = NSRange(location: 0, length: ns.length)
            while searchRange.length > 0 {
                let found = ns.range(of: highlight, options: .caseInsensitive,
                                     range: searchRange)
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
        }
        textLabel2.attributedText = attr
    }

    @objc private func textTapped(_ gesture: UITapGestureRecognizer) {
        guard !bodyLinks.isEmpty, let attr = textLabel2.attributedText else { return }
        // 用和 UILabel 一样的排版算点中了第几个字，再看落不落在网址段里
        let storage = NSTextStorage(attributedString: attr)
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: textLabel2.bounds.size)
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = textLabel2.numberOfLines
        container.lineBreakMode = textLabel2.lineBreakMode
        manager.addTextContainer(container)
        let point = gesture.location(in: textLabel2)
        let glyph = manager.glyphIndex(for: point, in: container)
        let charIndex = manager.characterIndexForGlyph(at: glyph)
        // 点在行尾空白处 glyphIndex 会贴到最近的字，校验点确实在该字形框内
        let glyphRect = manager.boundingRect(
            forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard glyphRect.insetBy(dx: -2, dy: -4).contains(point) else { return }
        for link in bodyLinks where NSLocationInRange(charIndex, link.range) {
            if let onTapLink = onTapLink {
                onTapLink(link.url)
            } else {
                UIApplication.shared.open(link.url, options: [:], completionHandler: nil)
            }
            return
        }
    }

    func configure(message: Message, quoteText: String?, avatarURL: String?,
                   highlighted: Bool = false, highlightQuery: String? = nil) {
        contentView.backgroundColor = highlighted
            ? UIColor.systemYellow.withAlphaComponent(0.28) : .clear
        self.message = message
        self.quoteText = quoteText

        let isSystem = message.kind == "system"
        systemLabel.isHidden = !isSystem
        avatarView.isHidden = isSystem
        nameLabel.isHidden = isSystem || message.isMine
        timeLabel.isHidden = isSystem
        bubbleView.isHidden = isSystem
        if isSystem {
            systemLabel.text = message.text
            setNeedsLayout()
            return
        }

        nameLabel.text = message.displayName + (message.ownerVerified && !message.isMine ? " ✓" : "")
        timeLabel.text = WBFormat.time(message.ts)
        avatarView.wbLoad(urlString: avatarURL,
                          placeholder: wbAvatarPlaceholder(name: message.displayName, size: 72))

        bubbleView.backgroundColor = message.isMine ? WBColor.bubbleMine : WBColor.bubbleOther

        if message.recalled {
            setBodyText("这条消息撤回了", color: .gray)
            quoteLabel.isHidden = true
            resourceContainer.isHidden = true
            setNeedsLayout()
            return
        }
        textLabel2.textColor = UIColor.black  // 正文颜色在 setBodyText 里定

        if let q = quoteText, !q.isEmpty {
            quoteLabel.isHidden = false
            quoteLabel.text = "  " + q
        } else {
            quoteLabel.isHidden = true
        }

        let res = message.resource
        let body = message.displayText
        let showText = !body.isEmpty && body != (res?.name ?? "")
        setBodyText(showText ? body : nil,
                    highlight: highlighted ? highlightQuery : nil)
        textLabel2.isHidden = !showText

        if let res = res, !res.url.isEmpty {
            resourceContainer.isHidden = false
            // 网上视频页链接下不了文件，不给下载按钮，点卡去原站看
            downloadButton.isHidden = res.mediaKind == "link"
            coverFallbackLabel.isHidden = true
            expiredLabel.isHidden = !res.isLinkExpired
            if res.isLinkExpired {
                expiredLabel.text = "链接失效\n点这里刷新直链"
            }
            switch res.mediaKind {
            case "image":
                mediaImageView.isHidden = false
                playIconView.isHidden = true
                fileIconView.isHidden = true
                fileTitleLabel.isHidden = true
                fileSubLabel.isHidden = true
                voiceLabel.isHidden = true
                resourceContainer.backgroundColor = UIColor(white: 0.16, alpha: 1)
                mediaImageView.wbLoad(urlString: res.thumbUrl ?? res.url) { [weak self] ok in
                    guard let self = self, self.message?.resource?.id == res.id else { return }
                    if !ok && res.thumbUrl != nil {
                        self.mediaImageView.wbLoad(urlString: res.url) { [weak self] ok2 in
                            guard let self = self,
                                  self.message?.resource?.id == res.id else { return }
                            self.showCoverFallback(res: res, failed: !ok2)
                        }
                    } else {
                        self.showCoverFallback(res: res, failed: !ok)
                    }
                }
            case "link" where !res.isVideoPageLink:
                // 普通网页链接（麻将游戏等）：链接卡，点开去网页，不是视频
                mediaImageView.isHidden = true
                playIconView.isHidden = true
                fileIconView.isHidden = false
                fileIconView.image = UIImage(systemName: "link.circle.fill")
                fileTitleLabel.isHidden = false
                fileSubLabel.isHidden = false
                voiceLabel.isHidden = true
                let host = URL(string: res.url)?.host ?? ""
                fileTitleLabel.text = res.name.isEmpty ? host : res.name
                fileSubLabel.text = host.isEmpty ? "点这里打开网页"
                    : host + " · 点这里打开网页"
                resourceContainer.backgroundColor = UIColor.black.withAlphaComponent(0.05)
            case "video", "link":
                mediaImageView.isHidden = false
                playIconView.isHidden = false
                fileIconView.isHidden = true
                fileTitleLabel.isHidden = true
                fileSubLabel.isHidden = true
                voiceLabel.isHidden = true
                resourceContainer.backgroundColor = UIColor(white: 0.16, alpha: 1)
                if res.mediaKind == "link" {
                    // 网上视频页：卡面就是员工给的封面图，别去网页里抽帧
                    if let thumb = res.thumbUrl, !thumb.isEmpty {
                        mediaImageView.wbLoad(urlString: thumb) { [weak self] ok in
                            guard let self = self,
                                  self.message?.resource?.id == res.id else { return }
                            self.showCoverFallback(res: res, failed: !ok)
                        }
                    } else {
                        mediaImageView.image = nil
                        showCoverFallback(res: res, failed: true)
                    }
                } else {
                    mediaImageView.wbLoadVideoCover(thumbUrl: res.thumbUrl,
                                                    videoUrl: res.url) { [weak self] ok in
                        guard let self = self, self.message?.resource?.id == res.id else { return }
                        self.showCoverFallback(res: res, failed: !ok)
                    }
                }
            case "voice":
                mediaImageView.isHidden = true
                playIconView.isHidden = true
                fileIconView.isHidden = true
                fileTitleLabel.isHidden = true
                fileSubLabel.isHidden = true
                voiceLabel.isHidden = false
                voiceLabel.text = "▶ 语音  " + WBFormat.size(res.size)
                resourceContainer.backgroundColor = UIColor.black.withAlphaComponent(0.05)
            default: // file
                mediaImageView.isHidden = true
                playIconView.isHidden = true
                fileIconView.isHidden = false
                fileIconView.image = UIImage(systemName: "doc.fill")
                fileTitleLabel.isHidden = false
                fileSubLabel.isHidden = false
                voiceLabel.isHidden = true
                fileTitleLabel.text = res.name
                let sizeText = WBFormat.size(res.size)
                fileSubLabel.text = sizeText.isEmpty ? "文件" : "文件 · " + sizeText
                resourceContainer.backgroundColor = UIColor.black.withAlphaComponent(0.05)
            }
            resourceContainer.bringSubviewToFront(coverFallbackLabel)
            resourceContainer.bringSubviewToFront(playIconView)
            resourceContainer.bringSubviewToFront(expiredLabel)
            resourceContainer.bringSubviewToFront(downloadButton)
        } else {
            resourceContainer.isHidden = true
        }
        setNeedsLayout()
    }

    /// 封面没出来：显示文件名+大小，卡片不是一块黑，点下去照样能播
    private func showCoverFallback(res: WBResource, failed: Bool) {
        guard failed else {
            coverFallbackLabel.isHidden = true
            return
        }
        var text = res.name.isEmpty ? "视频" : res.name
        let sizeText = WBFormat.size(res.size)
        if !sizeText.isEmpty { text += "\n" + sizeText }
        if res.mediaKind == "video" { text += "\n点这里播放" }
        if res.mediaKind == "link" { text += "\n点这里去原站看" }
        coverFallbackLabel.text = text
        coverFallbackLabel.isHidden = false
        resourceContainer.bringSubviewToFront(coverFallbackLabel)
        resourceContainer.bringSubviewToFront(playIconView)
        resourceContainer.bringSubviewToFront(downloadButton)
        setNeedsLayout()
    }

    // MARK: 尺寸计算（高度和排版共用一套数）

    private struct Metrics {
        var headerH: CGFloat = 0
        var bubbleW: CGFloat = 0
        var bubbleH: CGFloat = 0
        var quoteH: CGFloat = 0
        var textH: CGFloat = 0
        var textW: CGFloat = 0
        var resourceW: CGFloat = 0
        var resourceH: CGFloat = 0
        var totalH: CGFloat = 0
    }

    private static func metrics(message: Message, width: CGFloat, quoteText: String?) -> Metrics {
        var m = Metrics()
        if message.kind == "system" {
            let h = message.text.boundingRect(
                with: CGSize(width: width - 60, height: 200),
                options: [.usesLineFragmentOrigin],
                attributes: [.font: UIFont.systemFont(ofSize: 12)], context: nil).height
            m.totalH = h + 16
            return m
        }
        m.headerH = message.isMine ? 14 : 18
        let bubbleMaxW = width - 104
        let contentMaxW = bubbleMaxW - 20

        if !message.recalled, let q = quoteText, !q.isEmpty {
            m.quoteH = 30
        }

        let res = message.recalled ? nil : message.resource
        let showText: String
        if message.recalled {
            showText = "这条消息撤回了"
        } else if !message.displayText.isEmpty && message.displayText != (res?.name ?? "") {
            showText = message.displayText
        } else {
            showText = ""
        }
        if !showText.isEmpty {
            let rect = showText.boundingRect(
                with: CGSize(width: contentMaxW, height: 4000),
                options: [.usesLineFragmentOrigin],
                attributes: [.font: UIFont.systemFont(ofSize: 16)], context: nil)
            m.textW = ceil(rect.width)
            m.textH = ceil(rect.height)
        }

        if let res = res, !res.url.isEmpty {
            switch res.mediaKind {
            case "link" where !res.isVideoPageLink:
                m.resourceW = min(240, contentMaxW)
                m.resourceH = 52
            case "image", "video", "link":
                m.resourceW = min(220, contentMaxW)
                m.resourceH = 165
            case "voice":
                m.resourceW = min(180, contentMaxW)
                m.resourceH = 40
            default:
                m.resourceW = min(240, contentMaxW)
                m.resourceH = 52
            }
        }

        let contentW = max(m.textW, m.resourceW, m.quoteH > 0 ? min(200, contentMaxW) : 0)
        m.bubbleW = min(bubbleMaxW, contentW + 20)

        var h: CGFloat = 10 // 上边距
        if m.quoteH > 0 { h += m.quoteH + 6 }
        if m.textH > 0 { h += m.textH }
        if m.textH > 0 && m.resourceH > 0 { h += 6 }
        if m.resourceH > 0 { h += m.resourceH }
        h += 10 // 下边距
        m.bubbleH = h
        m.totalH = 6 + m.headerH + 2 + m.bubbleH + 8
        return m
    }

    static func height(message: Message, width: CGFloat, quoteText: String?) -> CGFloat {
        return metrics(message: message, width: width, quoteText: quoteText).totalH
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let message = message else { return }
        let width = contentView.bounds.width
        let m = MessageCell.metrics(message: message, width: width, quoteText: quoteText)

        if message.kind == "system" {
            systemLabel.frame = CGRect(x: 30, y: 8, width: width - 60, height: m.totalH - 16)
            return
        }

        let headerY: CGFloat = 6
        let bubbleY = headerY + m.headerH + 2
        let bubbleX: CGFloat
        if message.isMine {
            avatarView.frame = CGRect(x: width - 48, y: headerY, width: 36, height: 36)
            bubbleX = width - 56 - m.bubbleW
            timeLabel.frame = CGRect(x: width - 160, y: headerY, width: 100, height: 14)
            timeLabel.textAlignment = .right
        } else {
            avatarView.frame = CGRect(x: 12, y: headerY, width: 36, height: 36)
            nameLabel.frame = CGRect(x: 56, y: headerY, width: width - 160, height: 16)
            timeLabel.frame = CGRect(x: width - 112, y: headerY, width: 100, height: 14)
            timeLabel.textAlignment = .right
            bubbleX = 56
        }
        bubbleView.frame = CGRect(x: bubbleX, y: bubbleY, width: m.bubbleW, height: m.bubbleH)

        var y: CGFloat = 10
        if m.quoteH > 0 {
            quoteLabel.frame = CGRect(x: 10, y: y, width: m.bubbleW - 20, height: m.quoteH)
            y += m.quoteH + 6
        }
        if m.textH > 0 {
            textLabel2.frame = CGRect(x: 10, y: y, width: m.bubbleW - 20, height: m.textH)
            y += m.textH
            if m.resourceH > 0 { y += 6 }
        }
        if m.resourceH > 0 {
            resourceContainer.frame = CGRect(x: 10, y: y, width: m.resourceW, height: m.resourceH)
            mediaImageView.frame = resourceContainer.bounds
            playIconView.frame = CGRect(x: (m.resourceW - 52) / 2, y: (m.resourceH - 52) / 2,
                                        width: 52, height: 52)
            fileIconView.frame = CGRect(x: 10, y: 10, width: 32, height: 32)
            // 链接卡没有下载按钮，标题可以宽一点
            let titleW = (message.resource?.mediaKind == "link")
                ? m.resourceW - 60 : m.resourceW - 92
            fileTitleLabel.frame = CGRect(x: 50, y: 7, width: titleW, height: 20)
            fileSubLabel.frame = CGRect(x: 50, y: 28, width: titleW, height: 16)
            voiceLabel.frame = CGRect(x: 12, y: 0, width: m.resourceW - 54, height: m.resourceH)
            expiredLabel.frame = resourceContainer.bounds
            coverFallbackLabel.frame = CGRect(x: 12, y: 10,
                                              width: m.resourceW - 24,
                                              height: m.resourceH - 20)
            downloadButton.frame = CGRect(x: m.resourceW - 36, y: m.resourceH - 36,
                                          width: 30, height: 30)
        }
    }
}

// MARK: - 边栏员工卡片（一排：头像/状态/额度/进度条）

final class EmployeeCell: UITableViewCell {
    static let reuseId = "EmployeeCell"

    private let avatarView = UIImageView()
    private let statusDot = UIView()
    private let nameLabel = UILabel()
    private let statusLabel = UILabel()
    private let quotaLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let extraLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .default
        backgroundColor = .clear

        avatarView.layer.cornerRadius = 18
        avatarView.layer.masksToBounds = true
        avatarView.contentMode = .scaleAspectFill
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatarView)

        statusDot.layer.cornerRadius = 5
        statusDot.layer.borderWidth = 2
        statusDot.layer.borderColor = UIColor.white.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statusDot)

        nameLabel.font = UIFont.boldSystemFont(ofSize: 15)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        statusLabel.font = UIFont.systemFont(ofSize: 12)
        statusLabel.textAlignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statusLabel)

        quotaLabel.font = UIFont.systemFont(ofSize: 11)
        quotaLabel.textColor = UIColor.darkGray
        quotaLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(quotaLabel)

        progressView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(progressView)

        extraLabel.font = UIFont.systemFont(ofSize: 11)
        extraLabel.textColor = UIColor.darkGray
        extraLabel.numberOfLines = 0
        extraLabel.lineBreakMode = .byWordWrapping
        extraLabel.adjustsFontSizeToFitWidth = true
        extraLabel.minimumScaleFactor = 0.85
        extraLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(extraLabel)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 36),
            avatarView.heightAnchor.constraint(equalToConstant: 36),

            statusDot.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 3),
            statusDot.bottomAnchor.constraint(equalTo: avatarView.bottomAnchor, constant: 3),
            statusDot.widthAnchor.constraint(equalToConstant: 10),
            statusDot.heightAnchor.constraint(equalToConstant: 10),

            nameLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 10),
            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 7),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -6),

            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            statusLabel.widthAnchor.constraint(equalToConstant: 86),

            quotaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            quotaLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            quotaLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),

            progressView.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            progressView.topAnchor.constraint(equalTo: quotaLabel.bottomAnchor, constant: 4),
            progressView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            progressView.heightAnchor.constraint(equalToConstant: 4),

            extraLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            extraLabel.topAnchor.constraint(equalTo: progressView.bottomAnchor, constant: 4),
            extraLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            extraLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -7)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(employee: Employee) {
        nameLabel.text = employee.name
        statusLabel.text = employee.statusText
        let dotColor: UIColor
        if employee.busy {
            dotColor = WBColor.busy
        } else if employee.online {
            dotColor = WBColor.online
        } else {
            dotColor = WBColor.offline
        }
        statusDot.backgroundColor = dotColor
        statusLabel.textColor = dotColor
        avatarView.wbLoad(urlString: employee.avatarURL,
                          placeholder: wbAvatarPlaceholder(name: employee.name, size: 72))

        if let pct = employee.quotaWeekPct {
            var text = "周额度已用 \(Int(pct.rounded()))%"
            if let refresh = employee.quotaRefresh, !refresh.isEmpty {
                text += " · " + refresh
            }
            quotaLabel.text = text
            progressView.isHidden = false
            progressView.progress = Float(min(max(pct / 100.0, 0), 1))
            if pct >= 90 {
                progressView.progressTintColor = WBColor.danger
            } else if pct >= 70 {
                progressView.progressTintColor = WBColor.busy
            } else {
                progressView.progressTintColor = WBColor.online
            }
        } else {
            quotaLabel.text = "周额度：—"
            progressView.isHidden = true
        }

        var parts: [String] = []
        if let extra = employee.extraTokens, !extra.isEmpty {
            parts.append("额外 " + EmployeeCell.shortExtra(extra))
        }
        parts.append(employee.videoUsedUp ? "视频❌已用完" : "视频✅未用完")
        extraLabel.text = parts.joined(separator: " · ")
        extraLabel.textColor = employee.videoUsedUp ? WBColor.danger : UIColor.darkGray
    }

    /// 额外词元简洁显示："还剩 303亿词元" -> "303亿"；纯数字按亿换算；认不出就去掉啰嗦词
    static func shortExtra(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespaces)
        // 找 "数字亿"
        if let r = text.range(of: "[0-9]+(\\.[0-9]+)?\\s*亿", options: .regularExpression) {
            return String(text[r]).replacingOccurrences(of: " ", with: "")
        }
        // 纯数字（个位词元数）-> 亿
        if let v = Double(text), v > 0 {
            let yi = v / 100_000_000.0
            if yi >= 100 { return String(format: "%.0f亿", yi) }
            if yi >= 1 { return String(format: "%.1f亿", yi) }
            return String(format: "%.0f万", v / 10_000.0)
        }
        if text.contains("看不到") { return "看不到" }
        var t = text
        for w in ["还剩", "剩余", "词元", "tokens", "token"] {
            t = t.replacingOccurrences(of: w, with: "")
        }
        t = t.trimmingCharacters(in: .whitespaces)
        // 太长的说明截短，别把视频额度挤没（label 本身可换行，这是兜底）
        if t.count > 10 { t = String(t.prefix(10)) }
        return t.isEmpty ? "—" : t
    }
}
