import UIKit
import AVFoundation
import QuickLook
import Speech

/// 聊天窗口：群聊和 DM 共用。channel = "group" 或 "dm:员工名"
final class ChatViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate,
    UITextViewDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate,
    UIDocumentPickerDelegate, AVAudioRecorderDelegate, QLPreviewControllerDataSource {

    let channel: String
    let isDM: Bool
    var showMenuButton = false
    var onMenuTap: (() -> Void)?
    /// 搜索点词条定位：打开/回到窗口时滚到这条，搜索词高亮
    var focusMessageId: String?
    var focusQuery: String?

    private var messages: [Message] = []
    private var lastSeenId = ""
    private var pollTask: URLSessionDataTask?
    private var pollStopped = false
    private var quoteMessage: Message?
    private var didInitialLoad = false
    private var loadingOlder = false
    private var hasMoreOlder = true
    private var createTaskOn = false

    /// 选好但还没发的附件：先停在输入框上面预览，老板点「发送」才真发。
    private struct PendingAttachment {
        let data: Data
        let name: String
        let mime: String
        let kind: String
        let preview: UIImage?
    }
    private var pendingAttachments: [PendingAttachment] = []
    private var sendingAttachments = false
    /// 自己刚发了消息：不管刚才停在历史哪一页，消息推回来都必须滚到最底。
    private var forceScrollToBottomOnNextMessage = false

    private let tableView = UITableView()
    private let bgView = WBChatBackgroundView()
    private var readTimer: Timer?
    private var previewFileURL: URL?
    private var bgPickerKind = "image"
    private var pickingBgAudio = false
    private let inputContainer = UIView()
    private var inputBottomConstraint: NSLayoutConstraint!
    private let mentionScroll = UIScrollView()
    private let quoteBar = UIView()
    private let quoteBarLabel = UILabel()
    private let taskToggleButton = UIButton(type: .system)
    private let pendingScroll = UIScrollView()
    private let textView = UITextView()
    private let placeholderLabel = UILabel()
    private let sendButton = UIButton(type: .system)
    private let toBottomButton = UIButton(type: .system)

    private var audioRecorder: AVAudioRecorder?
    private var recordTimer: Timer?
    private var recordSeconds = 0
    private var recordPanel: UIView?
    private var recordLabel: UILabel?
    private var recordFileURL: URL?
    private var audioPlayer: AVAudioPlayer?
    private var playingVoiceId: String?

    private static let maxUploadBytes = 25 * 1024 * 1024   // 再大就走员工直链

    init(channel: String, title: String, isDM: Bool) {
        self.channel = channel
        self.isDM = isDM
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        pollStopped = true
        pollTask?.cancel()
        recordTimer?.invalidate()
        readTimer?.invalidate()
    }

    // MARK: - 界面

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = WBColor.chatBackground

        if showMenuButton {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                image: UIImage(systemName: "line.horizontal.3"),
                style: .plain, target: self, action: #selector(menuTapped))
        }
        // 右上角：搜索 + 三点菜单（背景/字号入口在三点里）
        let searchItem = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            style: .plain, target: self, action: #selector(searchTapped))
        let moreItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"),
            style: .plain, target: self, action: #selector(moreTapped))
        navigationItem.rightBarButtonItems = [moreItem, searchItem]
        updateTitleCount()

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        bgView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bgView)
        bgView.wbPin(to: view)
        tableView.separatorStyle = .none
        tableView.register(MessageCell.self, forCellReuseIdentifier: MessageCell.reuseId)
        tableView.keyboardDismissMode = .onDrag
        tableView.alpha = 0   // 首屏先藏起来，定位到最新消息底部再露，免得从头滚
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        longPress.delegate = self
        tableView.addGestureRecognizer(longPress)

        let tapBlank = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tapBlank.cancelsTouchesInView = false
        tableView.addGestureRecognizer(tapBlank)

        buildInputBar()
        buildJumpButtons()

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: inputContainer.topAnchor),

            inputContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inputContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        inputBottomConstraint = inputContainer.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        inputBottomConstraint.isActive = true

        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(employeesUpdated),
            name: .wbEmployeesUpdated, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(downloadNotice(_:)),
            name: .wbDownloadNotice, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(legacyResourceRegistered(_:)),
            name: .wbLegacyResourceRegistered, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appearanceChanged),
            name: .wbAppearanceChanged, object: nil)
        readTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            self?.refreshReadStatus()
        }

        loadInitial()   // 长轮询等首屏拉完再开，不然 since 为空会把最旧消息一批批补进来从头滚
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 离线消息补齐：拿上次看到的最后一条之后的
        if didInitialLoad && !lastSeenId.isEmpty {
            APIClient.shared.fetchMessages(channel: channel, since: lastSeenId) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if case .success(let list) = result, !list.isEmpty {
                        let prevLast = Int64(self.lastSeenId) ?? 0
                        let employeeReplied = self.hasEmployeeReply(list, after: prevLast)
                        self.merge(list)
                        self.tableView.reloadData()
                        // 员工回复了自动滚到底；没有新回复别动位置（搜索定位不能被冲掉）
                        if employeeReplied || self.forceScrollToBottomOnNextMessage {
                            self.forceScrollToBottomOnNextMessage = false
                            self.scrollToBottom(animated: false)
                        }
                    }
                }
            }
        }
    }

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.tableView.reloadData()
        }
    }

    /// 右边悬浮「一键到底」按钮（不要到顶按钮，只留这一个）
    private func buildJumpButtons() {
        toBottomButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        toBottomButton.tintColor = .white
        toBottomButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        toBottomButton.layer.cornerRadius = 20
        toBottomButton.translatesAutoresizingMaskIntoConstraints = false
        toBottomButton.addTarget(self, action: #selector(jumpToBottom), for: .touchUpInside)
        toBottomButton.isHidden = true
        view.addSubview(toBottomButton)
        NSLayoutConstraint.activate([
            toBottomButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            toBottomButton.bottomAnchor.constraint(equalTo: inputContainer.topAnchor, constant: -14),
            toBottomButton.widthAnchor.constraint(equalToConstant: 40),
            toBottomButton.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    /// 一键到底：点一下就到真底，不用不停按。
    /// 以前按估算总高钉一次，图片卡/长文字真实高度跟估算差一截，
    /// 停在半路还要再按。现在先跳到最后一条，再反复钉底几次，
    /// 等真实高度算稳了停在最底。
    @objc private func jumpToBottom() {
        guard !messages.isEmpty else { return }
        tableView.layoutIfNeeded()
        tableView.scrollToRow(at: IndexPath(row: messages.count - 1, section: 0),
                              at: .bottom, animated: false)
        scrollToBottom(animated: false)
        for delay in [0.05, 0.15, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, !self.messages.isEmpty else { return }
                self.tableView.layoutIfNeeded()
                self.scrollToBottom(animated: false)
            }
        }
    }

    /// 滑的时候决定到底按钮露不露：贴底就藏，离开底就露
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === tableView else { return }
        let nearBottom = isNearBottom()
        let hasMany = messages.count > 8
        toBottomButton.isHidden = !hasMany || nearBottom
        // 滑到顶自动往前翻一页旧历史：以前只拉最新100条，旧员工和老板
        // 之前说的话全被挤没了，看起来只有胖子在说话。
        if didInitialLoad && scrollView.contentOffset.y < 300 {
            loadOlder()
        }
    }

    /// 往前翻旧历史（before=当前最旧一条id），插到前面并保持看的位置不跳。
    private func loadOlder() {
        guard !loadingOlder, hasMoreOlder,
              let oldest = messages.compactMap({ Int64($0.id) }).min(), oldest > 1
        else { return }
        loadingOlder = true
        let oldHeight = tableView.contentSize.height
        let oldOffset = tableView.contentOffset.y
        APIClient.shared.fetchMessages(channel: channel, since: "", limit: 200,
                                       before: String(oldest)) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loadingOlder = false
                guard case .success(let list) = result else { return }
                if list.count < 200 { self.hasMoreOlder = false }
                let added = self.merge(list)
                guard added > 0 else { self.hasMoreOlder = false; return }
                self.tableView.reloadData()
                self.tableView.layoutIfNeeded()
                let delta = self.tableView.contentSize.height - oldHeight
                self.tableView.setContentOffset(
                    CGPoint(x: 0, y: oldOffset + delta), animated: false)
            }
        }
    }

    private func buildInputBar() {
        inputContainer.backgroundColor = UIColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)
        inputContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(inputContainer)

        // @人选择条（输入 @ 时出现）
        mentionScroll.isHidden = true
        mentionScroll.showsHorizontalScrollIndicator = false
        mentionScroll.backgroundColor = UIColor.white
        mentionScroll.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(mentionScroll)

        // 引用条
        quoteBar.isHidden = true
        quoteBar.backgroundColor = UIColor.black.withAlphaComponent(0.05)
        quoteBar.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(quoteBar)
        quoteBarLabel.font = UIFont.systemFont(ofSize: 13)
        quoteBarLabel.textColor = UIColor.darkGray
        quoteBarLabel.numberOfLines = 1
        quoteBarLabel.lineBreakMode = .byTruncatingTail
        quoteBarLabel.translatesAutoresizingMaskIntoConstraints = false
        quoteBar.addSubview(quoteBarLabel)
        let quoteCancel = UIButton(type: .system)
        quoteCancel.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        quoteCancel.tintColor = UIColor.gray
        quoteCancel.addTarget(self, action: #selector(cancelQuote), for: .touchUpInside)
        quoteCancel.translatesAutoresizingMaskIntoConstraints = false
        quoteBar.addSubview(quoteCancel)
        NSLayoutConstraint.activate([
            quoteBarLabel.leadingAnchor.constraint(equalTo: quoteBar.leadingAnchor, constant: 12),
            quoteBarLabel.centerYAnchor.constraint(equalTo: quoteBar.centerYAnchor),
            quoteBarLabel.trailingAnchor.constraint(equalTo: quoteCancel.leadingAnchor, constant: -8),
            quoteCancel.trailingAnchor.constraint(equalTo: quoteBar.trailingAnchor, constant: -10),
            quoteCancel.centerYAnchor.constraint(equalTo: quoteBar.centerYAnchor),
            quoteCancel.widthAnchor.constraint(equalToConstant: 28),
            quoteCancel.heightAnchor.constraint(equalToConstant: 28)
        ])

        // DM 派活勾选
        taskToggleButton.setTitle("☐ 这条派活进看板", for: .normal)
        taskToggleButton.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        taskToggleButton.contentHorizontalAlignment = .left
        taskToggleButton.addTarget(self, action: #selector(toggleCreateTask), for: .touchUpInside)
        taskToggleButton.isHidden = !isDM
        taskToggleButton.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(taskToggleButton)

        // 待发送附件预览条（选完图/视频/文件先停这里，点发送才发）
        pendingScroll.isHidden = true
        pendingScroll.showsHorizontalScrollIndicator = false
        pendingScroll.backgroundColor = UIColor.white
        pendingScroll.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(pendingScroll)

        let plusButton = UIButton(type: .system)
        plusButton.setImage(UIImage(systemName: "plus.circle"), for: .normal)
        plusButton.tintColor = UIColor.darkGray
        plusButton.addTarget(self, action: #selector(plusTapped), for: .touchUpInside)
        plusButton.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(plusButton)

        // 单独窗口就两个人，不用 @ 人，不显示 @ 按钮（群聊才有）
        let atButton = UIButton(type: .system)
        atButton.setTitle("@", for: .normal)
        atButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 18)
        atButton.tintColor = UIColor.darkGray
        atButton.addTarget(self, action: #selector(atTapped), for: .touchUpInside)
        atButton.isHidden = isDM
        atButton.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(atButton)

        let micButton = UIButton(type: .system)
        micButton.setImage(UIImage(systemName: "mic"), for: .normal)
        micButton.tintColor = UIColor.darkGray
        micButton.addTarget(self, action: #selector(micTapped), for: .touchUpInside)
        micButton.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(micButton)

        textView.font = UIFont.systemFont(ofSize: 16)
        textView.returnKeyType = .send   // 键盘换行键就是发送
        textView.layer.cornerRadius = 8
        textView.layer.borderWidth = 0.5
        textView.layer.borderColor = UIColor.lightGray.cgColor
        textView.delegate = self
        textView.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(textView)

        placeholderLabel.text = isDM ? "发消息…勾上派活就进看板" : "发消息…输入 @ 可以喊人"
        placeholderLabel.font = UIFont.systemFont(ofSize: 15)
        placeholderLabel.textColor = UIColor.lightGray
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(placeholderLabel)

        sendButton.setTitle("发送", for: .normal)
        sendButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        sendButton.backgroundColor = WBColor.accent
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.layer.cornerRadius = 8
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.addSubview(sendButton)

        NSLayoutConstraint.activate([
            mentionScroll.topAnchor.constraint(equalTo: inputContainer.topAnchor),
            mentionScroll.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor),
            mentionScroll.trailingAnchor.constraint(equalTo: inputContainer.trailingAnchor),

            quoteBar.topAnchor.constraint(equalTo: mentionScroll.bottomAnchor),
            quoteBar.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor),
            quoteBar.trailingAnchor.constraint(equalTo: inputContainer.trailingAnchor),

            taskToggleButton.topAnchor.constraint(equalTo: quoteBar.bottomAnchor),
            taskToggleButton.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor, constant: 12),
            taskToggleButton.heightAnchor.constraint(equalToConstant: isDM ? 30 : 0),

            pendingScroll.topAnchor.constraint(equalTo: taskToggleButton.bottomAnchor),
            pendingScroll.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor),
            pendingScroll.trailingAnchor.constraint(equalTo: inputContainer.trailingAnchor),

            plusButton.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor, constant: 6),
            plusButton.bottomAnchor.constraint(equalTo: inputContainer.bottomAnchor, constant: -8),
            plusButton.widthAnchor.constraint(equalToConstant: 36),
            plusButton.heightAnchor.constraint(equalToConstant: 36),

            atButton.leadingAnchor.constraint(equalTo: plusButton.trailingAnchor, constant: isDM ? 0 : 2),
            atButton.bottomAnchor.constraint(equalTo: inputContainer.bottomAnchor, constant: -8),
            atButton.widthAnchor.constraint(equalToConstant: isDM ? 0 : 32),
            atButton.heightAnchor.constraint(equalToConstant: 36),

            micButton.leadingAnchor.constraint(equalTo: atButton.trailingAnchor, constant: 2),
            micButton.bottomAnchor.constraint(equalTo: inputContainer.bottomAnchor, constant: -8),
            micButton.widthAnchor.constraint(equalToConstant: 36),
            micButton.heightAnchor.constraint(equalToConstant: 36),

            sendButton.trailingAnchor.constraint(equalTo: inputContainer.trailingAnchor, constant: -8),
            sendButton.bottomAnchor.constraint(equalTo: inputContainer.bottomAnchor, constant: -8),
            sendButton.widthAnchor.constraint(equalToConstant: 58),
            sendButton.heightAnchor.constraint(equalToConstant: 36),

            textView.leadingAnchor.constraint(equalTo: micButton.trailingAnchor, constant: 6),
            textView.trailingAnchor.constraint(equalTo: sendButton.leadingAnchor, constant: -6),
            textView.topAnchor.constraint(equalTo: pendingScroll.bottomAnchor, constant: 6),
            textView.bottomAnchor.constraint(equalTo: inputContainer.bottomAnchor, constant: -8),
            textView.heightAnchor.constraint(equalToConstant: 40),

            placeholderLabel.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 8),
            placeholderLabel.centerYAnchor.constraint(equalTo: textView.centerYAnchor)
        ])
        // 隐藏的条高度归零：两条高度约束二选一开关
        mentionFullHeight = mentionScroll.heightAnchor.constraint(equalToConstant: 44)
        mentionHeightConstraint = mentionScroll.heightAnchor.constraint(equalToConstant: 0)
        quoteFullHeight = quoteBar.heightAnchor.constraint(equalToConstant: 34)
        quoteHeightConstraint = quoteBar.heightAnchor.constraint(equalToConstant: 0)
        mentionHeightConstraint.isActive = true
        quoteHeightConstraint.isActive = true
        pendingFullHeight = pendingScroll.heightAnchor.constraint(equalToConstant: 84)
        pendingHeightConstraint = pendingScroll.heightAnchor.constraint(equalToConstant: 0)
        pendingHeightConstraint.isActive = true
    }

    private var mentionHeightConstraint: NSLayoutConstraint!
    private var mentionFullHeight: NSLayoutConstraint!
    private var quoteHeightConstraint: NSLayoutConstraint!
    private var quoteFullHeight: NSLayoutConstraint!
    private var pendingHeightConstraint: NSLayoutConstraint!
    private var pendingFullHeight: NSLayoutConstraint!

    private func setMentionBarVisible(_ visible: Bool) {
        mentionScroll.isHidden = !visible
        mentionHeightConstraint.isActive = !visible
        mentionFullHeight.isActive = visible
        if visible { rebuildMentionButtons() }
        view.layoutIfNeeded()
    }

    private func rebuildMentionButtons() {
        mentionScroll.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 10
        let names = ["全体"] + EmployeeStore.shared.employees.map { $0.name }
        for name in names {
            let b = UIButton(type: .system)
            b.setTitle("@" + name, for: .normal)
            b.titleLabel?.font = UIFont.systemFont(ofSize: 15)
            b.backgroundColor = UIColor.black.withAlphaComponent(0.06)
            b.layer.cornerRadius = 14
            b.contentEdgeInsets = UIEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
            b.sizeToFit()
            b.frame = CGRect(x: x, y: 7, width: b.frame.width, height: 30)
            b.addTarget(self, action: #selector(mentionPicked(_:)), for: .touchUpInside)
            b.accessibilityLabel = name
            mentionScroll.addSubview(b)
            x += b.frame.width + 8
        }
        mentionScroll.contentSize = CGSize(width: x, height: 44)
    }

    // MARK: - 按钮动作

    @objc private func dismissKeyboard() { view.endEditing(true) }

    @objc private func menuTapped() { onMenuTap?() }

    @objc private func searchTapped() {
        // 群聊里搜群聊，单独窗口搜单独的
        let scope = isDM ? (title ?? "单独窗口") : "群聊"
        let vc = SearchViewController(channel: channel, scopeTitle: scope)
        vc.onSelectMessage = { [weak self] msg, query in
            guard let self = self else { return }
            self.navigationController?.popToViewController(self, animated: true)
            self.focusOnMessage(id: msg.id, query: query)
        }
        navigationController?.pushViewController(vc, animated: true)
    }

    private func isFocusMessage(_ msg: Message) -> Bool {
        guard let fid = focusMessageId, !fid.isEmpty else { return false }
        return msg.id == fid || msg.id.hasPrefix(fid + "-legacy")
    }

    /// 搜索点词条定位：已加载就直接滚过去高亮；没加载就拉它前后一窗再滚
    func focusOnMessage(id: String, query: String?) {
        focusMessageId = id
        focusQuery = query
        if messages.contains(where: { isFocusMessage($0) }) {
            tableView.reloadData()
            scrollToFocusMessage()
            return
        }
        wbToast("正在定位…")
        APIClient.shared.fetchMessages(channel: channel, since: "", limit: 300,
                                       around: id) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let list):
                    self.messages = []
                    self.lastSeenId = ""
                    self.hasMoreOlder = true
                    self.merge(list)
                    self.tableView.reloadData()
                    self.view.layoutIfNeeded()
                    self.tableView.alpha = 1
                    self.scrollToFocusMessage()
                case .failure(let e):
                    self.wbToast("定位失败：" + e.message)
                }
            }
        }
    }

    private func scrollToFocusMessage() {
        guard let row = messages.firstIndex(where: { isFocusMessage($0) }) else {
            wbToast("没找到这条消息")
            return
        }
        tableView.layoutIfNeeded()
        tableView.scrollToRow(at: IndexPath(row: row, section: 0),
                              at: .middle, animated: false)
        // 下一帧再钉一次，防图片卡高度算完位置漂移
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let r = self.messages.firstIndex(where: { self.isFocusMessage($0) })
            else { return }
            self.tableView.scrollToRow(at: IndexPath(row: r, section: 0),
                                       at: .middle, animated: false)
        }
    }

    /// 这批里有没有员工的新回复（老板自己的、系统、换链通知不算）
    private func hasEmployeeReply(_ list: [Message], after prevLast: Int64) -> Bool {
        return list.contains {
            !$0.isMine && $0.kind != "system" && $0.kind != "resource_update"
                && (Int64($0.id) ?? 0) > prevLast
        }
    }

    private func updateTitleCount() {
        if isDM { return }
        let n = EmployeeStore.shared.employees.count
        // 群聊人数：员工 + 老板自己，像微信那样标题后面带人数
        title = n > 0 ? "群聊（\(n + 1)）" : "群聊"
    }

    @objc private func appearanceChanged() {
        bgView.reload()
        tableView.reloadData()
    }

    private func refreshReadStatus() {
        let ids = messages.filter { $0.isMine && Int64($0.id) != nil }.suffix(60).map { $0.id }
        guard !ids.isEmpty else { return }
        APIClient.shared.fetchReadStatus(ids: Array(ids)) { [weak self] reads in
            DispatchQueue.main.async {
                guard let self = self else { return }
                var changed = false
                for i in self.messages.indices {
                    if let r = reads[self.messages[i].id], r != self.messages[i].readBy {
                        self.messages[i].readBy = r
                        changed = true
                    }
                }
                if changed { self.tableView.reloadData() }
            }
        }
    }

    @objc private func employeesUpdated() {
        updateTitleCount()
        if !mentionScroll.isHidden { rebuildMentionButtons() }
        let wasAtBottom = didInitialLoad && isNearBottom()
        tableView.reloadData()   // 头像可能刚到
        if wasAtBottom { scrollToBottom(animated: false) }
    }

    @objc private func downloadNotice(_ note: Notification) {
        guard view.window != nil, let text = note.object as? String else { return }
        wbToast(text)
    }

    @objc private func keyboardWillChange(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double
        else { return }
        let overlap = max(0, view.bounds.height - frame.origin.y - view.safeAreaInsets.bottom)
        inputBottomConstraint.constant = -overlap
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        }
        if overlap > 0 { scrollToBottom(animated: true) }
    }

    @objc private func toggleCreateTask() {
        createTaskOn = !createTaskOn
        taskToggleButton.setTitle(createTaskOn ? "☑ 这条派活进看板" : "☐ 这条派活进看板",
                                  for: .normal)
    }

    @objc private func cancelQuote() {
        quoteMessage = nil
        quoteBar.isHidden = true
        quoteFullHeight.isActive = false
        quoteHeightConstraint.isActive = true
        view.layoutIfNeeded()
    }

    @objc private func atTapped() {
        textView.text = (textView.text ?? "") + "@"
        textView.becomeFirstResponder()
        textViewDidChange(textView)
    }

    @objc private func mentionPicked(_ sender: UIButton) {
        guard let name = sender.accessibilityLabel else { return }
        var text = textView.text ?? ""
        // 把正在打的 @xxx 换成 @名字
        if let atRange = text.range(of: "@", options: .backwards) {
            text = String(text[..<atRange.lowerBound]) + "@" + name + " "
        } else {
            text += "@" + name + " "
        }
        textView.text = text
        setMentionBarVisible(false)
        textViewDidChange(textView)
        textView.becomeFirstResponder()
    }

    /// 换行就是发送：按键盘换行键直接发，不往输入框里加换行
    func textView(_ textView: UITextView,
                  shouldChangeTextIn range: NSRange,
                  replacementText text: String) -> Bool {
        if text == "\n" {
            sendTapped()
            return false
        }
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholderLabel.isHidden = !(textView.text ?? "").isEmpty
        // 群聊最后一段以 @ 开头就弹选人条；单独窗口不 @ 人，手动打 @ 也不弹
        let text = textView.text ?? ""
        let lastToken = text.components(separatedBy: CharacterSet.whitespacesAndNewlines).last ?? ""
        setMentionBarVisible(!isDM && lastToken.hasPrefix("@"))
    }

    // MARK: - 收消息

    private func loadInitial() {
        // before 传最大值 = 最新 300 条，往上滑再一页页翻旧的。以前只给最新100条，
        // 长轮询再一批批往后补，看起来就是一打开从头开始滚。
        let focusId = focusMessageId ?? ""
        APIClient.shared.fetchMessages(
            channel: channel, since: "", limit: 300,
            before: focusId.isEmpty ? String(Int64.max) : "",
            around: focusId) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let list):
                    self.merge(list)
                    self.tableView.reloadData()
                    self.view.layoutIfNeeded()
                    self.tableView.layoutIfNeeded()
                    self.didInitialLoad = true
                    self.tableView.alpha = 1
                    if self.focusMessageId != nil {
                        self.scrollToFocusMessage()
                    } else {
                        self.scrollToBottom(animated: false)
                        // 下一帧再钉一次底，防图片卡片高度算完后位置漂移
                        DispatchQueue.main.async { [weak self] in
                            self?.scrollToBottom(animated: false)
                        }
                    }
                    self.refreshReadStatus()
                    self.startPolling()
                case .failure(let e):
                    self.tableView.alpha = 1
                    self.wbToast("拉消息失败：" + e.message + "，3 秒后重试")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard let self = self, !self.didInitialLoad else { return }
                        self.tableView.alpha = 0
                        self.loadInitial()
                    }
                }
            }
        }
    }

    private func startPolling() {
        guard !pollStopped else { return }
        pollTask = APIClient.shared.waitMessages(channel: channel, since: lastSeenId) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, !self.pollStopped else { return }
                switch result {
                case .success(let list):
                    if !list.isEmpty {
                        let prevLast = Int64(self.lastSeenId) ?? 0
                        let employeeReplied = self.hasEmployeeReply(list, after: prevLast)
                        let added = self.merge(list)
                        if added > 0 || !list.isEmpty {
                            self.tableView.reloadData()
                            // 自己发的推回来滚到底；员工回复也自动滚到底（老板定的）
                            if employeeReplied || self.forceScrollToBottomOnNextMessage {
                                self.forceScrollToBottomOnNextMessage = false
                                self.scrollToBottom(animated: true)
                            }
                            // 员工回复=已读，立刻刷已读别等 12 秒定时器
                            if employeeReplied { self.refreshReadStatus() }
                        }
                    }
                    self.startPolling()
                case .failure(let e):
                    if e.isCancelled { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        self?.startPolling()
                    }
                }
            }
        }
    }

    /// 旧卡登记成正式资源：把卡片资源 id 换成正式 id，
    /// 员工换链的 resource_update 回来才能原位更新显示/播放（不下载）。
    @objc private func legacyResourceRegistered(_ note: Notification) {
        guard let created = note.object as? WBResource,
              let legacyId = note.userInfo?["legacyId"] as? String else { return }
        var changed = false
        for i in messages.indices where messages[i].resource?.id == legacyId {
            messages[i].resource?.id = created.id
            if let t = created.thumbUrl { messages[i].resource?.thumbUrl = t }
            changed = true
        }
        if changed { tableView.reloadData() }
    }

    /// 合并新消息，返回真正新增的条数。resource_update 不显示，原位换链。
    @discardableResult
    private func merge(_ list: [Message]) -> Int {
        var added = 0
        for msg in list {
            // 只许往前走：翻旧页时 id 更小，不能把长轮询的 since 倒回去
            if let n = Int64(msg.id), n > (Int64(lastSeenId) ?? 0) {
                lastSeenId = msg.id
            }
            if msg.kind == "resource_update" {
                if let res = msg.resource {
                    NotificationCenter.default.post(name: .wbResourceUpdated, object: res)
                    for i in messages.indices where messages[i].resource?.id == res.id {
                        messages[i].resource?.url = res.url
                        if let t = res.thumbUrl { messages[i].resource?.thumbUrl = t }
                        if let e = res.expiresAt { messages[i].resource?.expiresAt = e }
                        messages[i].resource?.expired = res.expired
                    }
                }
                continue
            }
            // 历史【大图】/直链拆成图片视频卡片（一条多图拆多条）
            for piece in msg.expandedLegacy() {
                if let idx = messages.firstIndex(where: { $0.id == piece.id && !piece.id.isEmpty }) {
                    messages[idx] = piece   // 撤回等状态更新原位替换
                } else {
                    messages.append(piece)
                    added += 1
                }
            }
        }
        messages.sort {
            if $0.sortKey != $1.sortKey { return $0.sortKey < $1.sortKey }
            return (Int64($0.id) ?? 0) < (Int64($1.id) ?? 0)
        }
        return added
    }

    private func isNearBottom() -> Bool {
        let offset = tableView.contentOffset.y + tableView.bounds.height
        return offset >= tableView.contentSize.height - 120
    }

    private func scrollToBottom(animated: Bool) {
        guard !messages.isEmpty else { return }
        // 直接把偏移钉到最底，不走 scrollToRow 的估算（图片卡高度估不准时会差一截）
        tableView.layoutIfNeeded()
        let bottom = tableView.contentSize.height - tableView.bounds.height
            + tableView.adjustedContentInset.bottom
        tableView.setContentOffset(CGPoint(x: 0, y: max(-tableView.adjustedContentInset.top, bottom)),
                                   animated: animated)
    }

    /// 发送成功后滚到底：先滚一次，键盘收起动画结束后再钉一次，
    /// 自己这条等长轮询推回来时再由 force 标记滚一次，三重保证停在最底。
    private func scrollToBottomAfterSending() {
        forceScrollToBottomOnNextMessage = true
        view.layoutIfNeeded()
        scrollToBottom(animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.forceScrollToBottomOnNextMessage else { return }
            self.view.layoutIfNeeded()
            self.scrollToBottom(animated: false)
        }
        // 自己这条要是已经推回来了，标记别一直留着，免得过会儿别人发消息也把老板拽到底
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.forceScrollToBottomOnNextMessage = false
        }
    }

    private func quoteText(for message: Message) -> String? {
        guard let qid = message.quoteId else { return nil }
        guard let quoted = messages.first(where: { $0.id == qid }) else {
            return "引用消息（点这里定位原消息）"
        }
        let body: String
        if quoted.recalled {
            body = "这条消息撤回了"
        } else if let res = quoted.resource {
            switch res.mediaKind {
            case "image": body = "[图片]"
            case "video": body = "[视频]"
            case "link": body = res.isVideoPageLink ? "[视频链接]" : "[链接] " + res.name
            case "voice": body = "[语音]"
            default: body = "[文件] " + res.name
            }
        } else {
            body = quoted.displayText
        }
        return quoted.displayName + "：" + body
    }

    // MARK: - 表格

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return messages.count
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        let msg = messages[indexPath.row]
        return MessageCell.height(message: msg, width: tableView.bounds.width,
                                  quoteText: quoteText(for: msg))
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: MessageCell.reuseId, for: indexPath) as! MessageCell
        let msg = messages[indexPath.row]
        // 头像：消息自带的最准；其次员工表（按显示名查，sender 是席位 id
        // 比如 muse-main/peer，按 sender 查胖子/光头熊永远查不到）
        let avatarURL = msg.avatarURL ?? (msg.isMine
            ? EmployeeStore.shared.ownerAvatarURL
            : EmployeeStore.shared.employee(named: msg.displayName)?.avatarURL)
        cell.configure(message: msg, quoteText: quoteText(for: msg), avatarURL: avatarURL,
                       highlighted: isFocusMessage(msg), highlightQuery: focusQuery)
        cell.onDownload = { [weak self] in
            guard let res = msg.resource else { return }
            DownloadManager.shared.enqueue(resource: res)
            _ = self
        }
        cell.onTapResource = { [weak self] in
            self?.openResource(of: msg)
        }
        cell.onTapVoice = { [weak self] in
            self?.playVoice(message: msg)
        }
        cell.onTapQuote = { [weak self] in
            guard let qid = msg.quoteId else { return }
            self?.focusOnMessage(id: qid, query: nil)
        }
        cell.onTapLink = { url in
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
        // 长按正文文字也出菜单（正文自己的长按手势转发过来）；
        // 按 id 查当前消息，免得消息更新后菜单还拿旧的
        cell.onLongPress = { [weak self] in
            guard let self = self,
                  let current = self.messages.first(where: { $0.id == msg.id }) else { return }
            self.showMessageMenu(current, sourcePoint: nil)
        }
        return cell
    }

    private func openResource(of message: Message) {
        guard let res = message.resource else { return }
        if res.isLinkExpired {
            let sheet = UIAlertController(
                title: "链接失效了",
                message: "这是旧 bearme 直链，域名已被封，打不开。点刷新直链，喊\(res.employee ?? "员工")换个新链接发回来。",
                preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: "刷新直链（喊员工换新）", style: .default) { _ in
                DownloadManager.shared.refreshLegacy(resource: res)
            })
            sheet.addAction(UIAlertAction(title: "加入下载列表试试", style: .default) { _ in
                DownloadManager.shared.enqueue(resource: res)
            })
            sheet.addAction(UIAlertAction(title: "复制旧链接", style: .default) { _ in
                UIPasteboard.general.string = res.url
            })
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
            if let pop = sheet.popoverPresentationController {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            present(sheet, animated: true, completion: nil)
            return
        }
        switch res.mediaKind {
        case "link" where !res.isVideoPageLink:
            // 普通网页链接（麻将游戏等）：直接打开网页，不抓直链、不套播放器
            if let url = URL(string: res.url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        case "link":
            // 网上视频页（xhamster 等）：直链会过期，点卡时现抓一条新的
            // 在 App 里播；抓不到才打开原站看
            wbToast("正在抓新直链…")
            WBVideoLinkResolver.resolve(pageURL: res.url) { [weak self] direct in
                guard let self = self else { return }
                if let direct = direct, !direct.isEmpty {
                    var video = res
                    video.kind = "video"
                    video.mime = "video/mp4"
                    video.url = direct
                    video.pageUrl = res.url   // 直链过期/播失败时回原页现抓新的
                    if !video.name.hasSuffix(".mp4") { video.name += ".mp4" }
                    let viewer = MediaViewerViewController(resources: [video], startIndex: 0)
                    viewer.modalPresentationStyle = .fullScreen
                    self.view.endEditing(true)
                    var top: UIViewController = self
                    while let presented = top.presentedViewController { top = presented }
                    top.present(viewer, animated: true, completion: nil)
                } else if let url = URL(string: res.url) {
                    self.wbToast("直链没抓到，去原站看")
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
        case "image", "video":
            // 把当前聊天里所有图片/视频串起来，左右滑上下页
            let media = messages.compactMap { $0.resource }
                .filter { ($0.mediaKind == "image" || $0.mediaKind == "video") && !$0.url.isEmpty }
            let index = media.firstIndex(where: { $0.id == res.id }) ?? 0
            let viewer = MediaViewerViewController(resources: media, startIndex: index)
            viewer.modalPresentationStyle = .fullScreen
            // 先收键盘，从最顶层控制器 present，免得点了没反应
            view.endEditing(true)
            var top: UIViewController = self
            while let presented = top.presentedViewController { top = presented }
            top.present(viewer, animated: true, completion: nil)
        default:
            let sheet = UIAlertController(title: res.name,
                                          message: WBFormat.size(res.size),
                                          preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: "直接预览（不下载）", style: .default) { [weak self] _ in
                self?.previewFile(res: res)
            })
            sheet.addAction(UIAlertAction(title: "下载到下载列表", style: .default) { _ in
                DownloadManager.shared.enqueue(resource: res)
            })
            sheet.addAction(UIAlertAction(title: "复制链接", style: .default) { _ in
                UIPasteboard.general.string = res.url
            })
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
            if let pop = sheet.popoverPresentationController {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            present(sheet, animated: true, completion: nil)
        }
    }

    // 长按菜单两条路，弹的是同一个菜单，别重复弹：
    // 长按气泡/头像/资源走 tableView 这个手势；长按正文文字走正文
    // 自己的手势转发（cell.onLongPress），所以这里把正文的触摸让出去。
    // 双击正文才是选字（两头拉），跟长按菜单不冲突。
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer,
           touch.view is UITextView, touch.view !== textView {
            return false
        }
        return true
    }

    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: point) else { return }
        showMessageMenu(messages[indexPath.row], sourcePoint: point)
    }

    /// 长按消息菜单：收藏/引用回复/复制文字/撤回
    private func showMessageMenu(_ msg: Message, sourcePoint: CGPoint?) {
        guard presentedViewController == nil else { return }

        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        // 任何消息都能收藏（文字/图片/视频/文件/语音都行），边栏底部「收藏」里看
        let favorited = FavoriteStore.isFavorite(messageId: msg.id, channel: channel)
        sheet.addAction(UIAlertAction(
            title: favorited ? "取消收藏" : "收藏", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let now = FavoriteStore.toggle(
                message: msg, channel: self.channel,
                channelTitle: self.isDM ? (self.title ?? "单独窗口") : "群聊")
            self.wbToast(now ? "收藏好了，边栏底部「收藏」里看" : "取消收藏了")
        })
        if msg.kind != "system" && !msg.recalled {
        sheet.addAction(UIAlertAction(title: "引用回复", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.quoteMessage = msg
            self.quoteBarLabel.text = "引用 " + msg.displayName + "：" +
                (msg.displayText.isEmpty ? "[资源]" : msg.displayText)
            self.quoteBar.isHidden = false
            self.quoteHeightConstraint.isActive = false
            self.quoteFullHeight.isActive = true
            self.view.layoutIfNeeded()
            self.textView.becomeFirstResponder()
        })
        }
        if msg.resource?.mediaKind == "voice" {
            sheet.addAction(UIAlertAction(
                title: msg.transcript.isEmpty ? "语音转文字" : "重新转文字",
                style: .default) { [weak self] _ in
                self?.transcribeVoice(message: msg)
            })
            if !msg.transcript.isEmpty {
                sheet.addAction(UIAlertAction(title: "复制转好的文字", style: .default) { _ in
                    UIPasteboard.general.string = msg.transcript
                })
            }
        }
        if !msg.displayText.isEmpty {
            sheet.addAction(UIAlertAction(title: "复制文字", style: .default) { _ in
                UIPasteboard.general.string = msg.displayText
            })
        }
        if msg.isMine && !msg.recalled {
            sheet.addAction(UIAlertAction(title: "撤回", style: .destructive) { [weak self] _ in
                APIClient.shared.recallMessage(id: msg.id) { result in
                    DispatchQueue.main.async {
                        if case .failure(let e) = result {
                            self?.wbAlert("撤回失败", e.message)
                        }
                        // 成功后服务器会通过长轮询把 recalled 状态推回来
                    }
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = tableView
            let origin = sourcePoint
                ?? CGPoint(x: tableView.bounds.midX, y: tableView.bounds.midY)
            pop.sourceRect = CGRect(origin: origin, size: CGSize(width: 1, height: 1))
        }
        present(sheet, animated: true, completion: nil)
    }


    // MARK: - 待发送附件预览

    /// 选完先排队预览，不上传、不发送。点「发送」才逐个发。
    private func queueAttachment(data: Data, name: String, mime: String,
                                 kind: String, preview: UIImage?) {
        if sendingAttachments {
            wbToast("正在发送，等发完再选")
            return
        }
        if data.count > ChatViewController.maxUploadBytes {
            wbAlert("文件太大了",
                    "这个文件 \(WBFormat.size(Int64(data.count)))，App 里直接发只支持 25MB 以内。\n大文件让员工走各自直链发过来，或者先压缩一下。")
            return
        }
        pendingAttachments.append(PendingAttachment(
            data: data, name: name, mime: mime, kind: kind, preview: preview))
        rebuildPendingBar()
        wbToast("选好了，点发送才发")
        textView.becomeFirstResponder()
    }

    private func rebuildPendingBar() {
        pendingScroll.subviews.forEach { $0.removeFromSuperview() }
        let visible = !pendingAttachments.isEmpty
        pendingScroll.isHidden = !visible
        pendingHeightConstraint.isActive = !visible
        pendingFullHeight.isActive = visible
        var x: CGFloat = 10
        for (index, item) in pendingAttachments.enumerated() {
            let card = UIView(frame: CGRect(x: x, y: 6, width: 76, height: 72))
            let imageView = UIImageView(frame: CGRect(x: 6, y: 0, width: 64, height: 52))
            imageView.contentMode = .scaleAspectFill
            imageView.clipsToBounds = true
            imageView.layer.cornerRadius = 8
            imageView.backgroundColor = UIColor(white: 0.88, alpha: 1)
            if let preview = item.preview {
                imageView.image = preview
            } else {
                let symbol = item.kind == "video" ? "video.fill"
                    : (item.kind == "voice" ? "waveform" : "doc.fill")
                imageView.image = UIImage(systemName: symbol)
                imageView.tintColor = UIColor.gray
                imageView.contentMode = .center
            }
            card.addSubview(imageView)
            if item.kind == "video" {
                let play = UILabel(frame: imageView.frame)
                play.text = "▶"
                play.textAlignment = .center
                play.textColor = .white
                play.font = UIFont.boldSystemFont(ofSize: 22)
                play.layer.shadowColor = UIColor.black.cgColor
                play.layer.shadowOpacity = 0.7
                play.layer.shadowRadius = 3
                play.layer.shadowOffset = .zero
                card.addSubview(play)
            }
            let nameLabel = UILabel(frame: CGRect(x: 0, y: 54, width: 76, height: 16))
            nameLabel.text = item.name
            nameLabel.font = UIFont.systemFont(ofSize: 10)
            nameLabel.textColor = UIColor.darkGray
            nameLabel.textAlignment = .center
            nameLabel.lineBreakMode = .byTruncatingMiddle
            card.addSubview(nameLabel)
            let deleteButton = UIButton(type: .system)
            deleteButton.frame = CGRect(x: 52, y: -2, width: 26, height: 26)
            deleteButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
            deleteButton.tintColor = UIColor.darkGray
            deleteButton.tag = index
            deleteButton.addTarget(self, action: #selector(deletePending(_:)),
                                   for: .touchUpInside)
            card.addSubview(deleteButton)
            pendingScroll.addSubview(card)
            x += 84
        }
        pendingScroll.contentSize = CGSize(width: max(x, pendingScroll.bounds.width),
                                           height: 84)
        view.layoutIfNeeded()
        if visible {
            scrollToBottom(animated: false)
        }
    }

    @objc private func deletePending(_ sender: UIButton) {
        guard !sendingAttachments,
              pendingAttachments.indices.contains(sender.tag) else { return }
        pendingAttachments.remove(at: sender.tag)
        rebuildPendingBar()
    }

    private func videoThumbnail(url: URL) -> UIImage? {
        let asset = AVAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 256)
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        guard let cg = try? generator.copyCGImage(at: time, actualTime: nil) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    /// 点发送后逐个发待发送附件；哪个失败就停在哪个，剩下的还留在预览条里。
    private func sendPendingAttachments(caption: String) {
        guard let item = pendingAttachments.first else {
            sendingAttachments = false
            sendButton.isEnabled = true
            sendButton.setTitle("发送", for: .normal)
            textView.text = ""
            textViewDidChange(textView)
            view.endEditing(true)
            wbToast("发好了")
            return
        }
        sendingAttachments = true
        sendButton.isEnabled = false
        sendButton.setTitle("发送中", for: .normal)
        uploadAndSend(data: item.data, name: item.name, mime: item.mime,
                      kind: item.kind,
                      messageText: caption.isEmpty ? nil : caption) { [weak self] ok in
            guard let self = self else { return }
            if ok {
                if !self.pendingAttachments.isEmpty {
                    self.pendingAttachments.removeFirst()
                }
                self.rebuildPendingBar()
                self.sendPendingAttachments(caption: "")
            } else {
                self.sendingAttachments = false
                self.sendButton.isEnabled = true
                self.sendButton.setTitle("发送", for: .normal)
            }
        }
    }

    // MARK: - 发文字

    @objc private func sendTapped() {
        let text = (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // 有待发送附件时，文字当第一条附件的说明一起发；没附件才走纯文字
        if !pendingAttachments.isEmpty {
            guard !sendingAttachments else { return }
            sendPendingAttachments(caption: text)
            return
        }
        guard !text.isEmpty else { return }
        sendButton.isEnabled = false
        APIClient.shared.sendMessage(
            channel: channel, text: text, kind: "text",
            quoteId: quoteMessage?.id,
            createTask: isDM && createTaskOn) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.sendButton.isEnabled = true
                switch result {
                case .success:
                    self.view.endEditing(true)
                    self.textView.text = ""
                    self.textViewDidChange(self.textView)
                    self.cancelQuote()
                    if self.createTaskOn {
                        self.toggleCreateTask()
                        self.wbToast("发了，也进看板了")
                    }
                    // 自己这条等长轮询推回来显示，保证跟服务器一致；先滚到底，
                    // 推回来时再强制滚一次，不停在历史中间。
                    self.scrollToBottomAfterSending()
                case .failure(let e):
                    self.wbAlert("没发出去", e.message)
                }
            }
        }
    }

    // MARK: - 发附件（图片/视频/文件）

    @objc private func plusTapped() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "发图片/视频（相册）", style: .default) { [weak self] _ in
            self?.pickFromAlbum()
        })
        sheet.addAction(UIAlertAction(title: "发文件", style: .default) { [weak self] _ in
            self?.pickFile()
        })
        sheet.addAction(UIAlertAction(title: "发语音", style: .default) { [weak self] _ in
            self?.micTapped()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: 30, y: view.bounds.height - 60, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    private func pickFromAlbum() {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.image", "public.movie"]
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        let mediaType = info[.mediaType] as? String ?? ""
        if bgPickerKind == "bg-video" || bgPickerKind == "bg-image" {
            let kind = bgPickerKind == "bg-video" ? "video" : "image"
            bgPickerKind = ""
            if kind == "video", let url = info[.mediaURL] as? URL {
                wbToast("正在设视频背景…")
                WBAppearance.setLocalBackground(from: url, kind: "video") { [weak self] ok in
                    self?.wbToast(ok ? "视频背景设好了，静音循环" : "视频背景没设成，换一个试试")
                }
            } else if let image = info[.originalImage] as? UIImage {
                WBAppearance.setLocalImage(image) { [weak self] ok in
                    self?.wbToast(ok ? "图片背景设好了" : "图片背景没设成")
                }
            } else {
                wbToast("没选到，背景没改")
            }
            return
        }
        if mediaType == "public.movie", let url = info[.mediaURL] as? URL {
            let name = url.lastPathComponent
            if let data = try? Data(contentsOf: url) {
                queueAttachment(data: data, name: name, mime: "video/mp4",
                                kind: "video", preview: videoThumbnail(url: url))
            } else {
                wbAlert("读不到这个视频", "换一个试试")
            }
        } else if let image = info[.originalImage] as? UIImage,
                  let data = image.jpegData(compressionQuality: 0.85) {
            let name = "IMG_\(Int(Date().timeIntervalSince1970)).jpg"
            queueAttachment(data: data, name: name, mime: "image/jpeg",
                            kind: "image", preview: image)
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    private func pickFile() {
        let picker = UIDocumentPickerViewController(documentTypes: ["public.item"], in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        if pickingBgAudio {
            pickingBgAudio = false
            wbToast("正在设背景声音…")
            WBAppearance.setLocalAudio(from: url) { [weak self] ok in
                self?.wbToast(ok ? "背景声音设好了，和画面分开播" : "背景声音没设成，换一个文件试试")
            }
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            wbAlert("读不到这个文件", "换一个试试")
            return
        }
        let ext = url.pathExtension.lowercased()
        let kind: String
        let mime: String
        switch ext {
        case "jpg", "jpeg": kind = "image"; mime = "image/jpeg"
        case "png": kind = "image"; mime = "image/png"
        case "gif": kind = "image"; mime = "image/gif"
        case "mp4", "m4v": kind = "video"; mime = "video/mp4"
        case "mov": kind = "video"; mime = "video/quicktime"
        case "m4a": kind = "voice"; mime = "audio/mp4"
        case "mp3": kind = "voice"; mime = "audio/mpeg"
        case "pdf": kind = "file"; mime = "application/pdf"
        case "zip": kind = "file"; mime = "application/zip"
        default: kind = "file"; mime = "application/octet-stream"
        }
        let preview: UIImage? = kind == "image" ? UIImage(data: data)
            : (kind == "video" ? videoThumbnail(url: url) : nil)
        queueAttachment(data: data, name: url.lastPathComponent, mime: mime,
                        kind: kind, preview: preview)
    }

    /// 先 /upload 拿 url，再建资源，再发带 resource_id 的消息
    private func uploadAndSend(data: Data, name: String, mime: String, kind: String,
                               messageText: String? = nil,
                               completion: ((Bool) -> Void)? = nil) {
        if data.count > ChatViewController.maxUploadBytes {
            wbAlert("文件太大了",
                    "这个文件 \(WBFormat.size(Int64(data.count)))，App 里直接发只支持 25MB 以内。\n大文件让员工走各自直链发过来，或者先压缩一下。")
            completion?(false)
            return
        }
        wbToast("正在上传 \(name)…")
        APIClient.shared.upload(name: name, mime: mime, data: data) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .failure(let e):
                    self.wbAlert("上传失败", e.message)
                    completion?(false)
                case .success(let url):
                    APIClient.shared.createResource(
                        name: name, kind: kind, url: url,
                        size: Int64(data.count), mime: mime) { [weak self] resResult in
                        DispatchQueue.main.async {
                            guard let self = self else { return }
                            switch resResult {
                            case .failure(let e):
                                self.wbAlert("建资源失败", e.message)
                                completion?(false)
                            case .success(let resource):
                                APIClient.shared.sendMessage(
                                    channel: self.channel, text: messageText ?? name, kind: kind,
                                    resourceId: resource.id,
                                    quoteId: self.quoteMessage?.id,
                                    createTask: self.isDM && self.createTaskOn) { [weak self] sendResult in
                                    DispatchQueue.main.async {
                                        guard let self = self else { return }
                                        switch sendResult {
                                        case .success:
                                            self.cancelQuote()
                                            if self.createTaskOn { self.toggleCreateTask() }
                                            if completion == nil { self.wbToast("发好了") }
                                            self.scrollToBottomAfterSending()
                                            completion?(true)
                                        case .failure(let e):
                                            self.wbAlert("消息没发出去", e.message)
                                            completion?(false)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 语音录制/播放

    @objc private func micTapped() {
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !granted {
                    self.wbAlert("没给麦克风权限", "去 iPhone 设置里给 WorkBear 打开麦克风权限")
                    return
                }
                self.startRecording()
            }
        }
    }

    private func startRecording() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            wbAlert("录音起不来", error.localizedDescription)
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voice-\(Int(Date().timeIntervalSince1970)).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]
        do {
            audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            audioRecorder?.delegate = self
            audioRecorder?.record()
            recordFileURL = url
        } catch {
            wbAlert("录音起不来", error.localizedDescription)
            return
        }

        recordSeconds = 0
        let panel = UIView()
        panel.backgroundColor = UIColor.black.withAlphaComponent(0.82)
        panel.layer.cornerRadius = 16
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        recordPanel = panel

        let label = UILabel()
        label.text = "● 正在录音 0 秒"
        label.textColor = .white
        label.font = UIFont.boldSystemFont(ofSize: 17)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(label)
        recordLabel = label

        let sendBtn = UIButton(type: .system)
        sendBtn.setTitle("停止并发送", for: .normal)
        sendBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        sendBtn.backgroundColor = WBColor.accent
        sendBtn.setTitleColor(.white, for: .normal)
        sendBtn.layer.cornerRadius = 10
        sendBtn.addTarget(self, action: #selector(stopRecordingAndSend), for: .touchUpInside)
        sendBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(sendBtn)

        let cancelBtn = UIButton(type: .system)
        cancelBtn.setTitle("取消", for: .normal)
        cancelBtn.setTitleColor(.white, for: .normal)
        cancelBtn.addTarget(self, action: #selector(cancelRecording), for: .touchUpInside)
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(cancelBtn)

        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            panel.widthAnchor.constraint(equalToConstant: 260),
            label.topAnchor.constraint(equalTo: panel.topAnchor, constant: 22),
            label.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            sendBtn.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 20),
            sendBtn.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
            sendBtn.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
            sendBtn.heightAnchor.constraint(equalToConstant: 44),
            cancelBtn.topAnchor.constraint(equalTo: sendBtn.bottomAnchor, constant: 10),
            cancelBtn.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            cancelBtn.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -16)
        ])

        recordTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.recordSeconds += 1
            self.recordLabel?.text = "● 正在录音 \(self.recordSeconds) 秒"
            if self.recordSeconds >= 120 {
                self.stopRecordingAndSend()
            }
        }
    }

    @objc private func stopRecordingAndSend() {
        recordTimer?.invalidate()
        recordTimer = nil
        audioRecorder?.stop()
        audioRecorder = nil
        recordPanel?.removeFromSuperview()
        recordPanel = nil
        guard let url = recordFileURL, let data = try? Data(contentsOf: url), data.count > 0 else {
            wbAlert("录音没录上", "再试一次")
            return
        }
        uploadAndSend(data: data, name: url.lastPathComponent,
                      mime: "audio/mp4", kind: "voice")
    }

    @objc private func cancelRecording() {
        recordTimer?.invalidate()
        recordTimer = nil
        audioRecorder?.stop()
        audioRecorder = nil
        recordPanel?.removeFromSuperview()
        recordPanel = nil
        if let url = recordFileURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func playVoice(message: Message) {
        guard let res = message.resource, !res.url.isEmpty else { return }
        if playingVoiceId == message.id, audioPlayer?.isPlaying == true {
            audioPlayer?.stop()
            playingVoiceId = nil
            return
        }
        wbToast("正在加载语音…")
        guard let req = ImageLoader.request(for: res.url) else { return }
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self = self, let data = data else {
                    self?.wbToast("语音加载失败，链接可能过期了")
                    return
                }
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .default, options: [])
                    try session.setActive(true)
                    self.audioPlayer = try AVAudioPlayer(data: data)
                    self.audioPlayer?.play()
                    self.playingVoiceId = message.id
                } catch {
                    self.wbToast("语音播不出来：" + error.localizedDescription)
                }
            }
        }.resume()
    }

    // MARK: - 右上角三点菜单：聊天背景 / 字号

    // 群聊页嵌在容器里，右上角三点在容器上，容器转调这里
    @objc func moreTapped() {
        let sheet = UIAlertController(
            title: "聊天外观",
            message: WBAppearance.hasBackground
                ? "当前背景：\(WBAppearance.bgKind == "video" ? "视频" : "图片")（\(WBAppearance.bgSource)）"
                : "当前没设背景",
            preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "背景图片（本地相册）", style: .default) { [weak self] _ in
            self?.pickBackground(kind: "bg-image")
        })
        sheet.addAction(UIAlertAction(title: "背景视频（本地相册，静音循环）", style: .default) { [weak self] _ in
            self?.pickBackground(kind: "bg-video")
        })
        sheet.addAction(UIAlertAction(title: "在线背景链接（图片/视频）", style: .default) { [weak self] _ in
            self?.onlineBackgroundTapped()
        })
        sheet.addAction(UIAlertAction(
            title: WBAppearance.bgMuted ? "背景视频声音：关（点开）" : "背景视频声音：开（点关）",
            style: .default) { [weak self] _ in
            WBAppearance.bgMuted = !WBAppearance.bgMuted
            self?.wbToast(WBAppearance.bgMuted ? "背景视频静音了" : "背景视频有声音了")
        })
        sheet.addAction(UIAlertAction(title: "背景片段起止循环", style: .default) { [weak self] _ in
            self?.clipTapped()
        })
        sheet.addAction(UIAlertAction(title: "背景变暗程度", style: .default) { [weak self] _ in
            self?.dimTapped()
        })
        sheet.addAction(UIAlertAction(title: "背景声音单独选（本地音频/视频）", style: .default) { [weak self] _ in
            self?.pickBgAudio()
        })
        sheet.addAction(UIAlertAction(title: "在线背景声音链接", style: .default) { [weak self] _ in
            self?.onlineBgAudioTapped()
        })
        if WBAppearance.hasSeparateAudio {
            sheet.addAction(UIAlertAction(title: "清除单独背景声音", style: .destructive) { [weak self] _ in
                WBAppearance.clearSeparateAudio()
                self?.wbToast("单独背景声音清除了")
            })
        }
        sheet.addAction(UIAlertAction(title: "聊天字体", style: .default) { [weak self] _ in
            self?.fontFamilyTapped()
        })
        sheet.addAction(UIAlertAction(title: "聊天字号", style: .default) { [weak self] _ in
            self?.fontSizeTapped()
        })
        if WBAppearance.hasBackground {
            sheet.addAction(UIAlertAction(title: "清除背景", style: .destructive) { [weak self] _ in
                WBAppearance.clearBackground()
                self?.wbToast("背景清除了")
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.width - 40, y: 60, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    private func pickBackground(kind: String) {
        bgPickerKind = kind
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = kind == "bg-video" ? ["public.movie"] : ["public.image"]
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    private func onlineBackgroundTapped() {
        let alert = UIAlertController(
            title: "在线背景链接",
            message: "粘贴图片或视频直链（.jpg/.png/.mp4/.mov 结尾）。下载缓存到 App 里，不每次重新下。",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "https://…/bg.mp4"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "设为背景", style: .default) { [weak self, weak alert] _ in
            let text = (alert?.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            self?.wbToast("正在下载背景…")
            WBAppearance.setOnlineBackground(urlString: text) { ok, msg in
                self?.wbToast(msg)
                _ = ok
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func clipTapped() {
        let alert = UIAlertController(
            title: "背景片段起止循环",
            message: "只循环视频里这一段。开始和结束都填秒数，比如开始 5、结束 15。结束填 0 就是整段循环。",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "开始秒数"
            field.keyboardType = .decimalPad
            field.text = WBAppearance.bgClipStart > 0 ? "\(WBAppearance.bgClipStart)" : ""
        }
        alert.addTextField { field in
            field.placeholder = "结束秒数（0=整段）"
            field.keyboardType = .decimalPad
            field.text = WBAppearance.bgClipEnd > 0 ? "\(WBAppearance.bgClipEnd)" : ""
        }
        alert.addAction(UIAlertAction(title: "整段循环", style: .default) { [weak self] _ in
            WBAppearance.bgClipStart = 0
            WBAppearance.bgClipEnd = 0
            self?.wbToast("背景整段循环")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "就循环这一段", style: .default) { [weak self, weak alert] _ in
            let start = Double(alert?.textFields?[0].text ?? "") ?? 0
            let end = Double(alert?.textFields?[1].text ?? "") ?? 0
            if end > 0 && end <= start {
                self?.wbAlert("起止不对", "结束秒数要比开始秒数大")
                return
            }
            WBAppearance.bgClipStart = max(0, start)
            WBAppearance.bgClipEnd = max(0, end)
            self?.wbToast(end > 0 ? "背景只循环 \(start) 到 \(end) 秒" : "背景整段循环")
        })
        present(alert, animated: true, completion: nil)
    }

    private func pickBgAudio() {
        pickingBgAudio = true
        let picker = UIDocumentPickerViewController(
            documentTypes: ["public.audio", "public.movie"], in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    private func onlineBgAudioTapped() {
        let alert = UIAlertController(
            title: "在线背景声音链接",
            message: "粘贴音频或视频直链，只取声音播，和背景画面分开自由组合。下载缓存到 App 里。",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "https://…/sound.mp3"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "设为背景声音", style: .default) { [weak self, weak alert] _ in
            let text = (alert?.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            self?.wbToast("正在下载背景声音…")
            WBAppearance.setOnlineAudio(urlString: text) { _, msg in
                self?.wbToast(msg)
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func fontFamilyTapped() {
        let sheet = UIAlertController(title: "聊天字体",
                                      message: "内置字体，不用下载",
                                      preferredStyle: .actionSheet)
        for choice in WBAppearance.fontChoices {
            let mark = WBAppearance.fontName == choice.name ? " ✓" : ""
            sheet.addAction(UIAlertAction(title: choice.label + mark, style: .default) { _ in
                WBAppearance.fontName = choice.name
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.width - 40, y: 60, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    private func dimTapped() {
        let sheet = UIAlertController(title: "背景变暗程度",
                                      message: "越暗文字越清楚", preferredStyle: .actionSheet)
        for (label, v) in [("不变暗", CGFloat(0)), ("轻微", CGFloat(0.2)),
                           ("中等", CGFloat(0.4)), ("很暗", CGFloat(0.65))] {
            sheet.addAction(UIAlertAction(title: label, style: .default) { _ in
                WBAppearance.bgDim = v
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.width - 40, y: 60, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    private func fontSizeTapped() {
        let sheet = UIAlertController(title: "聊天字号",
                                      message: "现在 \(Int(WBAppearance.fontSize)) 号",
                                      preferredStyle: .actionSheet)
        for size in [CGFloat(14), 16, 18, 20, 22] {
            sheet.addAction(UIAlertAction(title: "\(Int(size)) 号字", style: .default) { _ in
                WBAppearance.fontSize = size
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.width - 40, y: 60, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    // MARK: - 文件直接预览（QuickLook，不进下载列表）

    private func previewFile(res: WBResource) {
        guard let req = ImageLoader.request(for: res.url) else {
            wbToast("文件链接不对"); return
        }
        wbToast("正在打开预览…")
        URLSession.shared.downloadTask(with: req) { [weak self] tmp, _, error in
            DispatchQueue.main.async {
                guard let self = self, let tmp = tmp, error == nil else {
                    self?.wbToast("预览没打开，链接可能过期了，可以点刷新或下载")
                    return
                }
                let name = res.name.isEmpty ? "文件" : res.name
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent(name)
                try? FileManager.default.removeItem(at: dest)
                do {
                    try FileManager.default.moveItem(at: tmp, to: dest)
                } catch {
                    self.wbToast("预览没打开：" + error.localizedDescription)
                    return
                }
                self.previewFileURL = dest
                let ql = QLPreviewController()
                ql.dataSource = self
                self.present(ql, animated: true, completion: nil)
            }
        }.resume()
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
        return previewFileURL == nil ? 0 : 1
    }
    func previewController(_ controller: QLPreviewController,
                           previewItemAt index: Int) -> QLPreviewItem {
        return (previewFileURL ?? URL(fileURLWithPath: "/")) as QLPreviewItem
    }

    // MARK: - 语音转文字（手机自带识别，转好存服务器）

    private func transcribeVoice(message: Message) {
        guard let res = message.resource, !res.url.isEmpty else { return }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard status == .authorized else {
                    self.wbAlert("没开语音识别权限",
                                 "在手机设置里给 WorkBear 打开语音识别权限，再长按语音转文字。")
                    return
                }
                self.wbToast("正在转文字…")
                guard let req = ImageLoader.request(for: res.url) else { return }
                URLSession.shared.downloadTask(with: req) { tmp, _, error in
                    guard let tmp = tmp, error == nil else {
                        DispatchQueue.main.async { self.wbToast("语音没下下来，链接可能过期了") }
                        return
                    }
                    let dest = FileManager.default.temporaryDirectory
                        .appendingPathComponent("voice-\(message.id).m4a")
                    try? FileManager.default.removeItem(at: dest)
                    try? FileManager.default.moveItem(at: tmp, to: dest)
                    guard let recognizer = SFSpeechRecognizer(
                        locale: Locale(identifier: "zh-CN")), recognizer.isAvailable else {
                        DispatchQueue.main.async { self.wbToast("这台手机语音识别暂时用不了") }
                        return
                    }
                    let request = SFSpeechURLRecognitionRequest(url: dest)
                    recognizer.recognitionTask(with: request) { result, err in
                        guard let result = result, result.isFinal else {
                            if err != nil {
                                DispatchQueue.main.async {
                                    self.wbToast("没转出来，语音可能太短或太吵")
                                }
                            }
                            return
                        }
                        let text = result.bestTranscription.formattedString
                        DispatchQueue.main.async {
                            if text.isEmpty {
                                self.wbToast("没听清，没转出文字")
                                return
                            }
                            for i in self.messages.indices where self.messages[i].id == message.id {
                                self.messages[i].transcript = text
                            }
                            self.tableView.reloadData()
                            APIClient.shared.saveTranscript(id: message.id, text: text) { _ in }
                            self.wbToast("转好了，语音下面能看")
                        }
                    }
                }.resume()
            }
        }
    }
}
