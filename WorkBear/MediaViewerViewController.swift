import UIKit
import AVFoundation
import AVKit

/// 全屏看图/视频：左右滑上下页，图片可双指放大。
/// 视频页打开就自动内嵌播放（AVPlayerViewController 做子控制器嵌在页面里，
/// 带系统播放控件），不再靠 present 一个新页面——以前 present 层级/强引用
/// 出问题时点播放没反应、黑屏。现在播放器和控制器都强引用在本页，
/// 播放失败把真实错误原因写在界面上，点一下重试。
/// 每页右下角有下载按钮。
final class MediaViewerViewController: UIViewController, UIScrollViewDelegate {

    private struct Page {
        let container: UIView
        var zoomScroll: UIScrollView? = nil
        var imageView: UIImageView? = nil
        var thumbView: UIImageView? = nil
        var fallbackLabel: UILabel? = nil
        var playButton: UIButton? = nil
        var spinner: UIActivityIndicatorView? = nil
        var errorButton: UIButton? = nil
    }

    private var resources: [WBResource]
    private var currentIndex: Int

    private let scrollView = UIScrollView()
    private let closeButton = UIButton(type: .system)
    private var loadedPages = Set<Int>()
    private var audioSessionReady = false
    private let pageLabel = UILabel()
    private let nameLabel = UILabel()
    private let downloadButton = UIButton(type: .custom)
    private let saveButton = UIButton(type: .custom)
    private let rateButton = UIButton(type: .custom)
    private var chosenRate: Float = 1
    private var positionTimer: Timer?
    private var pages: [Page] = []
    private var lastLayoutSize: CGSize = .zero
    // 横竖屏切换期间锁住当前页：旋转时 bounds 先变、contentOffset 还是旧值，
    // scrollViewDidScroll 拿旧 offset 除新宽度会算出随机页码把 currentIndex 改掉，
    // 之后 layoutPages 再按错页码定位，看着就是横屏/竖屏资源乱跳。
    private var isRotating = false
    private var rotationPinnedIndex: Int? = nil

    // 当前正在播的视频：强引用钉住，别被释放（释放了就是点了没反应/黑屏）
    private var activePlayer: AVPlayer? = nil
    private var activePlayerVC: AVPlayerViewController? = nil
    private var activeVideoIndex: Int? = nil
    private var statusObservation: NSKeyValueObservation? = nil
    private var playbackRetriedWithoutHeaders = false
    private var autoRefreshAsked = Set<String>()   // 播失败自动喊员工换链，每条只喊一次
    private var rateObservation: NSKeyValueObservation? = nil
    // 续播 seek 进行中：这期间不许存位置（会把上次位置冲掉），
    // generation 用来作废超时/换页之后迟到的 seek 回调，只续播一次
    private var resumeSeekInFlight = false
    private var resumeSeekGeneration = 0
    private var resumeSeekTimeout: DispatchWorkItem? = nil
    // 播放加载超时：以前 status 一直 unknown 就转圈到天荒地老，
    // 没错误没重试没换链（老板 2027-01-02 资源库小熊片一直加载）。
    // 15 秒没 ready 就按失败处理：去头重试一次/喊员工换链/给重试按钮。
    private var playbackLoadTimeout: DispatchWorkItem? = nil
    private var playbackGeneration = 0
    private var backgroundSuspended = false
    private var lastProgressSeconds: Double = -1
    private var frozenChecks = 0
    private var frozenRestartCount = 0

    init(resources: [WBResource], startIndex: Int) {
        self.resources = resources
        self.currentIndex = min(max(startIndex, 0), max(resources.count - 1, 0))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.wbPin(to: view)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        closeButton.layer.cornerRadius = 18
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)

        pageLabel.textColor = .white
        pageLabel.font = UIFont.systemFont(ofSize: 14)
        pageLabel.textAlignment = .center
        pageLabel.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        pageLabel.layer.cornerRadius = 10
        pageLabel.layer.masksToBounds = true
        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageLabel)

        nameLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        nameLabel.font = UIFont.systemFont(ofSize: 13)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(nameLabel)

        downloadButton.setImage(UIImage(systemName: "arrow.down.circle.fill"), for: .normal)
        downloadButton.tintColor = .white
        downloadButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        downloadButton.layer.cornerRadius = 24
        downloadButton.addTarget(self, action: #selector(downloadTapped), for: .touchUpInside)
        downloadButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(downloadButton)

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            pageLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            pageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),
            pageLabel.heightAnchor.constraint(equalToConstant: 24),

            nameLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            nameLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -202),
            nameLabel.trailingAnchor.constraint(equalTo: downloadButton.leadingAnchor, constant: -12),

            downloadButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            downloadButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -142),
            downloadButton.widthAnchor.constraint(equalToConstant: 48),
            downloadButton.heightAnchor.constraint(equalToConstant: 48)
        ])

        saveButton.setImage(UIImage(systemName: "square.and.arrow.down"), for: .normal)
        saveButton.tintColor = .white
        saveButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        saveButton.layer.cornerRadius = 24
        saveButton.addTarget(self, action: #selector(saveOriginalTapped), for: .touchUpInside)
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(saveButton)
        rateButton.setTitle("1x", for: .normal)
        rateButton.setTitleColor(.white, for: .normal)
        rateButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        rateButton.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        rateButton.layer.cornerRadius = 24
        rateButton.addTarget(self, action: #selector(rateTapped), for: .touchUpInside)
        rateButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rateButton)
        NSLayoutConstraint.activate([
            saveButton.trailingAnchor.constraint(equalTo: downloadButton.leadingAnchor, constant: -12),
            saveButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -142),
            saveButton.widthAnchor.constraint(equalToConstant: 48),
            saveButton.heightAnchor.constraint(equalToConstant: 48),
            rateButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -12),
            rateButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -142),
            rateButton.widthAnchor.constraint(equalToConstant: 56),
            rateButton.heightAnchor.constraint(equalToConstant: 48)
        ])

        buildPages()
        updateLabels()
        NotificationCenter.default.addObserver(
            self, selector: #selector(downloadNotice(_:)),
            name: .wbDownloadNotice, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(playerItemFailed(_:)),
            name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(resourceUpdated(_:)),
            name: .wbResourceUpdated, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 全屏看视频时暂停聊天背景画面和单独音乐，避免两个视频
        // 解码器加音乐同时抢资源，出现画面不动、声音停、界面卡。
        if !backgroundSuspended {
            backgroundSuspended = true
            WBSharedBackground.shared.suspendForMediaViewer()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 视频卡点开直接播，不用再点一下
        startPlaybackIfVideo(index: currentIndex)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopPlayback()
        if backgroundSuspended {
            backgroundSuspended = false
            WBSharedBackground.shared.resumeAfterMediaViewer()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutPages()
    }

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // 旋转开始前先把当前页钉死，横竖来回都还是这一张/这一条视频
        syncCurrentIndex()
        rotationPinnedIndex = currentIndex
        isRotating = true
        coordinator.animate(alongsideTransition: { _ in
            self.view.layoutIfNeeded()
            self.pinToPinnedIndex()
        }, completion: { _ in
            self.pinToPinnedIndex()
            self.isRotating = false
            self.rotationPinnedIndex = nil
            self.updateLabels()
        })
    }

    /// 旋转后把偏移量钉回钉住的那一页（新宽度 × 页码）
    private func pinToPinnedIndex() {
        guard let idx = rotationPinnedIndex, scrollView.bounds.width > 0 else { return }
        currentIndex = min(max(idx, 0), max(resources.count - 1, 0))
        scrollView.contentOffset = CGPoint(
            x: scrollView.bounds.width * CGFloat(currentIndex), y: 0)
    }

    private func buildPages() {
        for (i, res) in resources.enumerated() {
            let container = UIView()
            container.backgroundColor = UIColor(white: 0.08, alpha: 1)
            var page = Page(container: container)

            let spinner = UIActivityIndicatorView(style: .large)
            spinner.color = .white
            spinner.hidesWhenStopped = true
            page.spinner = spinner

            let errorButton = UIButton(type: .system)
            errorButton.setTitle(res.isLinkExpired
                ? "链接失效了\n点这里刷新直链（不会下载）"
                : "没加载出来\n点这里重试", for: .normal)
            errorButton.titleLabel?.numberOfLines = 0
            errorButton.titleLabel?.textAlignment = .center
            errorButton.titleLabel?.font = UIFont.systemFont(ofSize: 16)
            errorButton.setTitleColor(.white, for: .normal)
            errorButton.backgroundColor = UIColor.black.withAlphaComponent(0.55)
            errorButton.layer.cornerRadius = 10
            errorButton.contentEdgeInsets = UIEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
            errorButton.tag = i
            errorButton.isHidden = true
            errorButton.addTarget(self, action: #selector(retryTapped(_:)), for: .touchUpInside)
            page.errorButton = errorButton

            if res.mediaKind == "video" {
                let thumb = UIImageView()
                thumb.contentMode = .scaleAspectFit
                thumb.backgroundColor = UIColor(white: 0.12, alpha: 1)
                thumb.isUserInteractionEnabled = false
                container.addSubview(thumb)
                page.thumbView = thumb

                // 封面没出来时显示文件名+大小，别纯黑
                let fallback = UILabel()
                fallback.font = UIFont.systemFont(ofSize: 16)
                fallback.textColor = UIColor.white.withAlphaComponent(0.92)
                fallback.textAlignment = .center
                fallback.numberOfLines = 0
                fallback.lineBreakMode = .byTruncatingMiddle
                fallback.isHidden = true
                fallback.isUserInteractionEnabled = false
                container.addSubview(fallback)
                page.fallbackLabel = fallback
                fallback.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    fallback.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                    fallback.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -70),
                    fallback.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
                    fallback.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24)
                ])

                let play = UIButton(type: .system)
                play.setImage(UIImage(systemName: "play.circle.fill"), for: .normal)
                play.tintColor = UIColor.white.withAlphaComponent(0.95)
                play.tag = i
                play.addTarget(self, action: #selector(playTapped(_:)), for: .touchUpInside)
                container.addSubview(play)
                page.playButton = play
                play.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    play.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                    play.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                    play.widthAnchor.constraint(equalToConstant: 84),
                    play.heightAnchor.constraint(equalToConstant: 84)
                ])
                play.imageView?.contentMode = .scaleAspectFit
            } else {
                let zoomScroll = UIScrollView()
                zoomScroll.delegate = self
                zoomScroll.minimumZoomScale = 1
                zoomScroll.maximumZoomScale = 4
                zoomScroll.showsVerticalScrollIndicator = false
                zoomScroll.showsHorizontalScrollIndicator = false
                zoomScroll.contentInsetAdjustmentBehavior = .never
                zoomScroll.backgroundColor = .black
                container.addSubview(zoomScroll)
                page.zoomScroll = zoomScroll

                let imageView = UIImageView()
                imageView.contentMode = .scaleAspectFit
                imageView.backgroundColor = .black
                zoomScroll.addSubview(imageView)
                page.imageView = imageView

                let longPress = UILongPressGestureRecognizer(
                    target: self, action: #selector(imageLongPressed(_:)))
                zoomScroll.addGestureRecognizer(longPress)
                let doubleTap = UITapGestureRecognizer(target: self,
                                                       action: #selector(imageDoubleTapped(_:)))
                doubleTap.numberOfTapsRequired = 2
                zoomScroll.addGestureRecognizer(doubleTap)
            }

            container.addSubview(spinner)
            container.addSubview(errorButton)
            spinner.translatesAutoresizingMaskIntoConstraints = false
            errorButton.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                spinner.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                spinner.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: 64),
                errorButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                errorButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                errorButton.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
                errorButton.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24)
            ])

            scrollView.addSubview(container)
            pages.append(page)
        }
        // 只加载当前页和左右邻页：以前群里几十条媒体一打开就全页抽封面，
        // 慢隧道被抽帧抢光、主线程回调排队，播放和按钮都像死了
        loadNearbyPages()
    }

    private func loadNearbyPages() {
        for i in (currentIndex - 1)...(currentIndex + 1) {
            loadPage(i)
        }
    }

    private func loadPage(_ i: Int, force: Bool = false) {
        guard i >= 0, i < pages.count, i < resources.count else { return }
        if !force && loadedPages.contains(i) { return }
        loadedPages.insert(i)
        let page = pages[i]
        let res = resources[i]
        page.errorButton?.isHidden = true
        if res.mediaKind == "video" {
            // 查看器里绝不抽帧：抽帧和播放抢同一条慢隧道，每段请求都等
            // 约1秒首字节，互相排队播放就出不来。有封面小图用小图，
            // 没有就显示文件名，隧道全留给播放。
            if let thumb = res.thumbUrl, !thumb.isEmpty {
                page.thumbView?.wbLoad(urlString: thumb) { [weak self] ok in
                guard let self = self, i < self.pages.count else { return }
                // 正在播就不动转圈，播放状态自己管
                if self.activeVideoIndex != i {
                    self.pages[i].spinner?.stopAnimating()
                }
                if ok {
                    self.pages[i].fallbackLabel?.isHidden = true
                } else {
                    var text = res.name.isEmpty ? "视频" : res.name
                    let sizeText = WBFormat.size(res.size)
                    if !sizeText.isEmpty { text += "\n" + sizeText }
                    self.pages[i].fallbackLabel?.text = text
                    self.pages[i].fallbackLabel?.isHidden = false
                }
                }
            } else {
                page.spinner?.stopAnimating()
                var text = res.name.isEmpty ? "视频" : res.name
                let sizeText = WBFormat.size(res.size)
                if !sizeText.isEmpty { text += "\n" + sizeText }
                page.fallbackLabel?.text = text
                page.fallbackLabel?.isHidden = false
            }
        } else {
            page.spinner?.startAnimating()
            page.imageView?.wbLoad(urlString: res.url) { [weak self] ok in
                guard let self = self, i < self.pages.count else { return }
                self.pages[i].spinner?.stopAnimating()
                self.pages[i].errorButton?.isHidden = ok
                if !ok {
                    self.pages[i].errorButton?.setTitle(
                        "图片没加载出来\n\(res.name)\n点这里重试", for: .normal)
                }
            }
        }
    }

    // MARK: - 视频内嵌播放

    private func startPlaybackIfVideo(index: Int) {
        guard index >= 0, index < resources.count,
              resources[index].mediaKind == "video" else {
            stopPlayback()
            return
        }
        if activeVideoIndex == index, activePlayer != nil {
            activePlayer?.play()
            return
        }
        playbackRetriedWithoutHeaders = false
        startPlayback(index: index)
    }

    private func startPlayback(index: Int, useHeaders: Bool = true) {
        guard index >= 0, index < resources.count, index < pages.count else { return }
        let res = resources[index]
        stopPlayback()
        lastProgressSeconds = -1
        frozenChecks = 0
        pages[index].errorButton?.isHidden = true
        pages[index].playButton?.isHidden = true
        pages[index].spinner?.startAnimating()

        guard let url = URL(string: res.url), !res.url.isEmpty else {
            showPlaybackError(index: index, message: "视频链接是空的或格式不对")
            return
        }
        // 静音开关拨着也要有声音；只设一次，每次重试同步 setActive 会卡主线程
        if !audioSessionReady {
            audioSessionReady = true
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .moviePlayback, options: [])
            try? session.setActive(true)
        }

        var headers: [String: String] = [:]
        if useHeaders && ImageLoader.isServeo(url) {
            headers["serveo-skip-browser-warning"] = "true"
        }
        if useHeaders {
            for (k, v) in WBVideoLinkResolver.playbackHeaders(for: url) {
                headers[k] = v
            }
        }
        if let base = URL(string: APIClient.shared.baseURLString),
           url.host == base.host,
           let t = APIClient.shared.token, !t.isEmpty {
            headers["X-Token"] = t
        }
        let options: [String: Any]? = headers.isEmpty ? nil
            : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        // 播放前把封面抽帧全取消：同一条慢隧道，抽帧和播放抢带宽
        // 会谁都加载不出来（小熊片没封面，海报墙/群聊卡都在抽帧）
        ImageLoader.shared.cancelAllVideoThumbnails()
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        // 慢隧道更不能关掉自动等缓冲：关掉后缓冲一空 rate 直接掉到 0，
        // 画面停在某一帧、声音停掉，系统也不会自己恢复（老板实测
        // 打开视频画面不动、音乐有、不到10秒全卡）。让系统等到
        // 不容易卡再播，缓冲目标 8 秒，不设 60 秒那种大缓冲。
        item.preferredForwardBufferDuration = 8
        player.automaticallyWaitsToMinimizeStalling = true

        let playerVC = AVPlayerViewController()
        playerVC.player = player
        playerVC.showsPlaybackControls = true
        playerVC.videoGravity = .resizeAspect
        playerVC.view.backgroundColor = .black
        // 嵌进这一页（子控制器），不 present 新页面，层级不会出问题
        addChild(playerVC)
        let container = pages[index].container
        playerVC.view.frame = container.bounds
        playerVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // 播放器必须在封面图上面！以前 insertSubview(at: 0) 把播放器压在
        // 封面底下：声音在播，画面和播放控件全被封面图盖住，看着像停在封面。
        if let thumb = pages[index].thumbView {
            container.insertSubview(playerVC.view, aboveSubview: thumb)
        } else {
            container.addSubview(playerVC.view)
        }
        // 转圈和错误重试按钮再压到播放器上面
        if let spinner = pages[index].spinner {
            container.bringSubviewToFront(spinner)
        }
        if let errorButton = pages[index].errorButton {
            container.bringSubviewToFront(errorButton)
        }
        playerVC.didMove(toParent: self)
        bringControlsToFront()

        activePlayer = player
        activePlayerVC = playerVC
        activeVideoIndex = index

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self, self.activeVideoIndex == index else { return }
                switch item.status {
                case .readyToPlay:
                    self.playbackLoadTimeout?.cancel()
                    self.playbackLoadTimeout = nil
                    self.pages[index].spinner?.stopAnimating()
                    // 能播了就把封面/文件名/播放键全藏掉，别盖画面
                    self.pages[index].thumbView?.isHidden = true
                    self.pages[index].fallbackLabel?.isHidden = true
                    self.pages[index].playButton?.isHidden = true
                    self.pages[index].errorButton?.isHidden = true
                    if let playerView = self.activePlayerVC?.view {
                        self.pages[index].container.bringSubviewToFront(playerView)
                        if let spinner = self.pages[index].spinner {
                            self.pages[index].container.bringSubviewToFront(spinner)
                        }
                        if let errorButton = self.pages[index].errorButton {
                            self.pages[index].container.bringSubviewToFront(errorButton)
                        }
                    }
                    // 有上次位置：先 seek 到附近、seek 完再播（resumeIfNeeded
                    // 内部负责 play 和存位置定时器），不再先播开头再精确跳
                    if !self.resumeIfNeeded(index: index) {
                        self.playActivePlayer(index: index)
                    }
                case .failed:
                    // 带跳警告头播失败（无法完成操作）就去掉自定义头自动重试一次：
                    // AVPlayer 不是浏览器，Serveo 警告页本来就不拦它
                    // 只有 Serveo 跳警告头才值得去掉重试；xhamster CDN 的
                    // Referer/UA 是必需的，去掉只会再失败一次
                    if !self.playbackRetriedWithoutHeaders,
                       let u = URL(string: self.resources[index].url),
                       ImageLoader.isServeo(u) {
                        self.playbackRetriedWithoutHeaders = true
                        self.startPlayback(index: index, useHeaders: false)
                        return
                    }
                    // 网上视频现抓的直链播失败（过期/CDN拒）：回原页现抓一条
                    // 新的自动播，每条只自动抓一次，不进下载列表
                    if let page = self.resources[index].pageUrl, !page.isEmpty,
                       !self.autoRefreshAsked.contains("page-" + self.resources[index].id) {
                        self.autoRefreshAsked.insert("page-" + self.resources[index].id)
                        self.pages[index].spinner?.startAnimating()
                        WBVideoLinkResolver.resolve(pageURL: page) { [weak self] direct in
                            guard let self = self, index < self.resources.count else { return }
                            if let direct = direct, !direct.isEmpty,
                               direct != self.resources[index].url {
                                self.resources[index].url = direct
                                self.playbackRetriedWithoutHeaders = false
                                self.startPlayback(index: index)
                            } else {
                                self.showPlaybackError(index: index,
                                    message: "直链现抓也没播成，点重试再抓一次")
                            }
                        }
                        return
                    }
                    let err = item.error ?? self.activePlayer?.error
                    let msg = err.map { "\($0.localizedDescription)（\(($0 as NSError).domain) \(($0 as NSError).code)）" }
                        ?? "未知错误"
                    // 隧道链接断了播不了：自动喊员工换新链，换好 resourceUpdated
                    // 会原位更新并自动播，老板不用点刷新、不会下载
                    let res = self.resources[index]
                    if !res.id.isEmpty, !self.autoRefreshAsked.contains(res.id),
                       res.url.contains("serveousercontent") || res.url.contains("pinggy") {
                        self.autoRefreshAsked.insert(res.id)
                        DownloadManager.shared.refreshOnly(resource: res)
                        self.showPlaybackError(index: index,
                            message: msg + "\n链接断了，已喊员工换新链，换好自动播")
                    } else {
                        self.showPlaybackError(index: index, message: msg)
                    }
                default:
                    break
                }
            }
        }
        // 有上次位置就先别播开头：等 ready 后直接 seek 到上次位置附近再播，
        // 不然开头先缓冲一遍、再精确跳中间重新拉，隧道慢就卡死在那一帧
        let savedPos = UserDefaults.standard.double(forKey: positionKey(res))
        if savedPos <= 5 {
            player.play()
        }
        // 加载超时兜底：15 秒还没 ready 就明说并给路，别一直转圈装死
        playbackGeneration += 1
        let generation = playbackGeneration
        playbackLoadTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, generation == self.playbackGeneration,
                  self.activeVideoIndex == index,
                  self.activePlayer?.currentItem?.status != .readyToPlay else { return }
            if !self.playbackRetriedWithoutHeaders,
               let u = URL(string: self.resources[index].url),
               ImageLoader.isServeo(u) {
                self.playbackRetriedWithoutHeaders = true
                self.startPlayback(index: index, useHeaders: false)
                return
            }
            let res = self.resources[index]
            if !res.id.isEmpty, !self.autoRefreshAsked.contains(res.id),
               res.url.contains("serveousercontent") {
                self.autoRefreshAsked.insert(res.id)
                DownloadManager.shared.refreshOnly(resource: res)
                self.showPlaybackError(index: index,
                    message: "加载 15 秒还没出来，隧道可能断了\n已喊员工换新链，换好自动播")
            } else {
                self.showPlaybackError(index: index,
                    message: "加载 15 秒还没出来，链接可能失效或太慢")
            }
        }
        playbackLoadTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timeout)
    }

    private func stopPlayback() {
        playbackGeneration += 1
        playbackLoadTimeout?.cancel()
        playbackLoadTimeout = nil
        savePosition()
        // 作废还没回来的续播 seek，免得换页/关掉之后它又把播放器叫起来
        resumeSeekGeneration += 1
        resumeSeekTimeout?.cancel()
        resumeSeekTimeout = nil
        resumeSeekInFlight = false
        positionTimer?.invalidate()
        positionTimer = nil
        statusObservation?.invalidate()
        statusObservation = nil
        rateObservation?.invalidate()
        rateObservation = nil
        if let idx = activeVideoIndex, idx < pages.count {
            pages[idx].spinner?.stopAnimating()
            // 停播把封面恢复出来，下次点开还是封面+播放键
            pages[idx].thumbView?.isHidden = false
            if pages[idx].errorButton?.isHidden == true {
                pages[idx].playButton?.isHidden = false
            }
        }
        activePlayer?.pause()
        activePlayerVC?.willMove(toParent: nil)
        activePlayerVC?.view.removeFromSuperview()
        activePlayerVC?.removeFromParent()
        activePlayerVC = nil
        activePlayer = nil
        activeVideoIndex = nil
    }

    /// 播放失败：界面上写清真实原因 + 点重试，别静默黑屏
    private func showPlaybackError(index: Int, message: String) {
        guard index < pages.count else { return }
        playbackGeneration += 1
        playbackLoadTimeout?.cancel()
        playbackLoadTimeout = nil
        resumeSeekGeneration += 1
        resumeSeekTimeout?.cancel()
        resumeSeekTimeout = nil
        resumeSeekInFlight = false
        let res = resources[index]
        pages[index].spinner?.stopAnimating()
        pages[index].thumbView?.isHidden = false
        pages[index].playButton?.isHidden = true
        var text = "播放失败：\(message)"
        if res.isLinkExpired {
            text += "\n链接失效了，点这里刷新直链（不会下载）"
        }
        text += "\n点这里重试"
        pages[index].errorButton?.setTitle(text, for: .normal)
        pages[index].errorButton?.isHidden = false
        if let btn = pages[index].errorButton {
            pages[index].container.bringSubviewToFront(btn)
        }
        // 失败的播放器拆掉，重试点下去重新建
        statusObservation?.invalidate()
        statusObservation = nil
        activePlayer?.pause()
        activePlayerVC?.willMove(toParent: nil)
        activePlayerVC?.view.removeFromSuperview()
        activePlayerVC?.removeFromParent()
        activePlayerVC = nil
        activePlayer = nil
        activeVideoIndex = nil
    }

    @objc private func playerItemFailed(_ note: Notification) {
        guard let idx = activeVideoIndex,
              let item = note.object as? AVPlayerItem,
              item === activePlayer?.currentItem else { return }
        let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
        showPlaybackError(index: idx,
                          message: err?.localizedDescription ?? "播放中断了")
    }

    // MARK: - 排版/翻页

    private func layoutPages() {
        let w = scrollView.bounds.width
        let h = scrollView.bounds.height
        guard w > 0, h > 0 else { return }
        let sizeChanged = lastLayoutSize != scrollView.bounds.size
        scrollView.contentSize = CGSize(width: w * CGFloat(resources.count), height: h)
        for (i, page) in pages.enumerated() {
            page.container.frame = CGRect(x: w * CGFloat(i), y: 0, width: w, height: h)
            page.thumbView?.frame = page.container.bounds
            if i == activeVideoIndex {
                activePlayerVC?.view.frame = page.container.bounds
            }
            if let zoomScroll = page.zoomScroll, let imageView = page.imageView {
                zoomScroll.frame = page.container.bounds
                if zoomScroll.zoomScale == 1 {
                    imageView.frame = zoomScroll.bounds
                    zoomScroll.contentSize = zoomScroll.bounds.size
                    zoomScroll.contentOffset = .zero
                }
            }
        }
        if sizeChanged {
            lastLayoutSize = scrollView.bounds.size
            // 尺寸变了（旋转）按钉住的页码定位，没有钉就用当前页，绝不按旧偏移量猜
            let idx = rotationPinnedIndex ?? currentIndex
            currentIndex = min(max(idx, 0), max(resources.count - 1, 0))
            scrollView.contentOffset = CGPoint(x: w * CGFloat(currentIndex), y: 0)
        }
        bringControlsToFront()
    }

    /// 自定义按钮永远在播放器和系统播放条上面，点下去不被抢
    private func bringControlsToFront() {
        view.bringSubviewToFront(closeButton)
        view.bringSubviewToFront(downloadButton)
        view.bringSubviewToFront(saveButton)
        view.bringSubviewToFront(rateButton)
        view.bringSubviewToFront(pageLabel)
        view.bringSubviewToFront(nameLabel)
    }

    private func updateLabels() {
        pageLabel.text = resources.count > 1
            ? "\(currentIndex + 1) / \(resources.count)" : ""
        pageLabel.isHidden = resources.count <= 1
        if currentIndex < resources.count {
            let r = resources[currentIndex]
            nameLabel.text = r.isLinkExpired ? "链接失效，点中间刷新直链 · " + r.name : r.name
            saveButton.isHidden = r.mediaKind != "image"
            rateButton.isHidden = r.mediaKind != "video"
        }
    }

    private func syncCurrentIndex() {
        // 旋转中偏移量和宽度对不上，这时候算页码必乱跳，直接跳过
        guard !isRotating, scrollView.bounds.width > 0, !resources.isEmpty else { return }
        let idx = Int(round(scrollView.contentOffset.x / scrollView.bounds.width))
        let clamped = min(max(idx, 0), resources.count - 1)
        if clamped != currentIndex {
            currentIndex = clamped
            frozenRestartCount = 0
            lastProgressSeconds = -1
            frozenChecks = 0
            updateLabels()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView else { return }
        syncCurrentIndex()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView, !isRotating else { return }
        syncCurrentIndex()
        updateLabels()
        loadNearbyPages()
        startPlaybackIfVideo(index: currentIndex)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView, !isRotating else { return }
        syncCurrentIndex()
        updateLabels()
        loadNearbyPages()
        startPlaybackIfVideo(index: currentIndex)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        if scrollView == self.scrollView { return nil }
        return pages.first(where: { $0.zoomScroll === scrollView })?.imageView
    }

    @objc private func imageDoubleTapped(_ gesture: UITapGestureRecognizer) {
        guard let zoomScroll = gesture.view as? UIScrollView else { return }
        if zoomScroll.zoomScale > 1 {
            zoomScroll.setZoomScale(1, animated: true)
        } else {
            zoomScroll.setZoomScale(2.5, animated: true)
        }
    }

    /// 员工换好新链接：原位更新这一页，图片重新显示、视频直接播，不下载
    @objc private func resourceUpdated(_ note: Notification) {
        guard let res = note.object as? WBResource else { return }
        for i in resources.indices where resources[i].id == res.id {
            resources[i].url = res.url
            if let t = res.thumbUrl { resources[i].thumbUrl = t }
            if let e = res.expiresAt { resources[i].expiresAt = e }
            resources[i].expired = res.expired
            if i == currentIndex {
                updateLabels()
                loadPage(i, force: true)
                if resources[i].mediaKind == "video" {
                    playbackRetriedWithoutHeaders = false
                    startPlayback(index: i)
                }
            }
        }
    }

    @objc private func retryTapped(_ sender: UIButton) {
        let i = sender.tag
        guard i < resources.count else { return }
        if resources[i].isLinkExpired {
            // 只刷新换链显示/播放，不进下载列表
            DownloadManager.shared.refreshOnly(resource: resources[i])
            return
        }
        if let page = resources[i].pageUrl, !page.isEmpty {
            // 网上视频：重试就是回原页现抓一条新直链再播
            pages[i].errorButton?.isHidden = true
            pages[i].spinner?.startAnimating()
            autoRefreshAsked.remove("page-" + resources[i].id)
            WBVideoLinkResolver.resolve(pageURL: page) { [weak self] direct in
                guard let self = self, i < self.resources.count else { return }
                if let direct = direct, !direct.isEmpty {
                    self.resources[i].url = direct
                    self.playbackRetriedWithoutHeaders = false
                    self.startPlayback(index: i)
                } else if let u = URL(string: page) {
                    self.pages[i].spinner?.stopAnimating()
                    wbToast("直链没抓到，去原站看")
                    UIApplication.shared.open(u, options: [:], completionHandler: nil)
                }
            }
        } else if resources[i].mediaKind == "video" {
            loadPage(i, force: true)
            playbackRetriedWithoutHeaders = false
            startPlayback(index: i)
        } else {
            loadPage(i, force: true)
        }
    }

    @objc private func playTapped(_ sender: UIButton) {
        frozenRestartCount = 0
        startPlayback(index: sender.tag)
    }

    @objc private func downloadTapped() {
        syncCurrentIndex()
        guard currentIndex < resources.count else { return }
        DownloadManager.shared.enqueue(resource: resources[currentIndex])
    }

    @objc private func downloadNotice(_ note: Notification) {
        guard let text = note.object as? String else { return }
        wbToast(text)
    }

    // MARK: - 倍速 / 续播 / 存原图

    private func positionKey(_ res: WBResource) -> String {
        return "wb.playPos." + (res.id.isEmpty ? res.url : res.id)
    }
    private func savePosition() {
        // 续播 seek 还没落点时当前位置是 0/旧值，存了会冲掉上次位置
        guard !resumeSeekInFlight,
              let idx = activeVideoIndex, idx < resources.count,
              let player = activePlayer else { return }
        let t = player.currentTime().seconds
        guard t.isFinite else { return }
        let dur = player.currentItem?.duration.seconds ?? 0
        if t <= 3 || (dur.isFinite && dur > 0 && t >= dur - 5) {
            // 拖回开头或播到结尾：清掉，下次打开从头播
            UserDefaults.standard.removeObject(forKey: positionKey(resources[idx]))
        } else {
            UserDefaults.standard.set(t, forKey: positionKey(resources[idx]))
        }
    }
    private func startPositionTimer(index: Int) {
        positionTimer?.invalidate()
        positionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.savePosition()
            self.checkFrozenPlayback(index: index)
        }
    }

    /// 画面冻住兜底：已经 ready、用户没暂停，但进度连续约 9 秒不动，
    /// 就从当前位置重建播放器。最多自动重建 2 次，仍不行就明说失败，
    /// 不让它黑着卡死、按钮也点不动。
    private func checkFrozenPlayback(index: Int) {
        guard activeVideoIndex == index, let player = activePlayer,
              let item = player.currentItem,
              item.status == .readyToPlay,
              !resumeSeekInFlight else { return }
        let now = player.currentTime().seconds
        let duration = item.duration.seconds
        guard now.isFinite else { return }
        if duration.isFinite, duration > 0, now >= duration - 2 {
            frozenChecks = 0
            lastProgressSeconds = now
            return
        }
        // 用户自己按暂停时进度不动是正常的，绝不自动重建。
        if player.timeControlStatus == .paused {
            frozenChecks = 0
            lastProgressSeconds = now
            pages[index].spinner?.stopAnimating()
            return
        }
        // 系统正在等缓冲时先给它时间，转圈提示；但等约 12 秒进度
        // 还是一点不动，就走下面的重建兜底，不无限黑着等。
        if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            pages[index].spinner?.startAnimating()
            if lastProgressSeconds >= 0,
               abs(now - lastProgressSeconds) < 0.25 {
                frozenChecks += 1
            } else {
                frozenChecks = 0
            }
            lastProgressSeconds = now
            guard frozenChecks >= 4 else { return }
        } else {
            pages[index].spinner?.stopAnimating()
        }
        if player.timeControlStatus != .waitingToPlayAtSpecifiedRate {
            if lastProgressSeconds >= 0,
               abs(now - lastProgressSeconds) < 0.25 {
                frozenChecks += 1
            } else {
                frozenChecks = 0
                frozenRestartCount = 0
            }
            lastProgressSeconds = now
            guard frozenChecks >= 3 else { return }
        }
        frozenChecks = 0
        if frozenRestartCount < 2 {
            frozenRestartCount += 1
            savePosition()
            wbToast("画面卡住了，正在恢复播放")
            startPlayback(index: index)
        } else {
            showPlaybackError(index: index,
                              message: "画面一直不动，链接太慢或文件解码有问题")
        }
    }
    private func playActivePlayer(index: Int) {
        activePlayer?.play()
        if chosenRate != 1 { activePlayer?.rate = chosenRate }
        startPositionTimer(index: index)
    }

    /// 续播：返回 true 表示已接管播放（先 seek、落点后再 play），
    /// 调用方不要再自己 play。seek 给 ±2 秒宽容、跳到附近就播，
    /// 不死等精确帧；8 秒跳不动或 seek 失败就清掉上次位置从头播，
    /// 绝不卡死在转圈。同一条只续播一次（generation 作废迟到回调）。
    private func resumeIfNeeded(index: Int) -> Bool {
        guard index < resources.count, let player = activePlayer,
              let item = player.currentItem else { return false }
        let saved = UserDefaults.standard.double(forKey: positionKey(resources[index]))
        guard saved > 5 else { return false }
        let dur = item.duration.seconds
        if dur.isFinite, dur > 0, saved >= dur - 10 {
            UserDefaults.standard.removeObject(forKey: positionKey(resources[index]))
            return false
        }
        resumeSeekGeneration += 1
        let generation = resumeSeekGeneration
        resumeSeekInFlight = true
        player.pause()
        pages[index].spinner?.startAnimating()
        let tolerance = CMTime(seconds: 2, preferredTimescale: 600)
        // 超时兜底：seek 回调一直不来也不能卡死
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.resumeSeekGeneration == generation,
                  self.activeVideoIndex == index else { return }
            self.resumeSeekFallback(index: index)
        }
        resumeSeekTimeout?.cancel()
        resumeSeekTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
        player.seek(to: CMTime(seconds: saved, preferredTimescale: 600),
                    toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            DispatchQueue.main.async {
                guard let self = self, self.resumeSeekGeneration == generation,
                      self.activeVideoIndex == index else { return }
                self.resumeSeekTimeout?.cancel()
                self.resumeSeekTimeout = nil
                if finished {
                    self.resumeSeekInFlight = false
                    self.pages[index].spinner?.stopAnimating()
                    self.wbToast("接着上次 \(Int(saved/60)):\(String(format: "%02d", Int(saved)%60)) 播")
                    self.playActivePlayer(index: index)
                } else {
                    self.resumeSeekFallback(index: index)
                }
            }
        }
        return true
    }

    /// 续播位置拉不动：清掉记住的位置、取消挂着的 seek、从头播
    private func resumeSeekFallback(index: Int) {
        resumeSeekGeneration += 1
        resumeSeekTimeout?.cancel()
        resumeSeekTimeout = nil
        resumeSeekInFlight = false
        guard index < resources.count, let player = activePlayer else { return }
        UserDefaults.standard.removeObject(forKey: positionKey(resources[index]))
        player.currentItem?.cancelPendingSeeks()
        pages[index].spinner?.stopAnimating()
        wbToast("上次位置拉不动，从头播")
        player.seek(to: .zero, toleranceBefore: .zero,
                    toleranceAfter: CMTime(seconds: 2, preferredTimescale: 600))
        playActivePlayer(index: index)
    }

    @objc private func rateTapped() {
        let rates: [Float] = [1, 1.25, 1.5, 2, 0.5]
        let i = rates.firstIndex(of: chosenRate) ?? 0
        chosenRate = rates[(i + 1) % rates.count]
        rateButton.setTitle(chosenRate == 1 ? "1x" : "\(chosenRate)x", for: .normal)
        if let player = activePlayer, player.rate > 0 {
            player.rate = chosenRate
        }
        wbToast("倍速 \(chosenRate)x")
    }

    @objc private func imageLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        saveOriginalTapped()
    }

    @objc private func saveOriginalTapped() {
        syncCurrentIndex()
        guard currentIndex < resources.count else { return }
        let res = resources[currentIndex]
        guard res.mediaKind == "image" else { return }
        wbToast("正在下原图…")
        guard let req = ImageLoader.request(for: res.url) else { return }
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self = self, let data = data,
                      let image = UIImage(data: data) else {
                    self?.wbToast("原图没下下来，链接可能过期了")
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, self,
                    #selector(self.imageSaved(_:didFinishSavingWithError:contextInfo:)), nil)
            }
        }.resume()
    }

    @objc private func imageSaved(_ image: UIImage,
                                  didFinishSavingWithError error: Error?,
                                  contextInfo: UnsafeMutableRawPointer?) {
        wbToast(error == nil ? "原图存到相册了" : "没存成：" + (error?.localizedDescription ?? ""))
    }

    @objc private func closeTapped() {
        stopPlayback()
        dismiss(animated: true, completion: nil)
    }
}
