import UIKit
import AVFoundation
import AVKit

/// 全屏看图/视频：左右滑上下页，图片可双指放大，视频点播放走 AVPlayer 全屏。
/// 每页右下角有下载按钮。
/// 注意：每页的视图都存强引用直接排版，不靠 viewWithTag 找——
/// 以前靠 tag 找图片框，而图片加载会动 tag，框找不到就没尺寸，点开黑屏。
final class MediaViewerViewController: UIViewController, UIScrollViewDelegate {

    private struct Page {
        let container: UIView
        var zoomScroll: UIScrollView? = nil
        var imageView: UIImageView? = nil
        var thumbView: UIImageView? = nil
        var spinner: UIActivityIndicatorView? = nil
        var errorButton: UIButton? = nil
    }

    private let resources: [WBResource]
    private var currentIndex: Int

    private let scrollView = UIScrollView()
    private let pageLabel = UILabel()
    private let nameLabel = UILabel()
    private let downloadButton = UIButton(type: .custom)
    private var pages: [Page] = []
    private var lastLayoutSize: CGSize = .zero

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

        let closeButton = UIButton(type: .system)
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
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            pageLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            pageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),
            pageLabel.heightAnchor.constraint(equalToConstant: 24),

            nameLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            nameLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -22),
            nameLabel.trailingAnchor.constraint(equalTo: downloadButton.leadingAnchor, constant: -12),

            downloadButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            downloadButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            downloadButton.widthAnchor.constraint(equalToConstant: 48),
            downloadButton.heightAnchor.constraint(equalToConstant: 48)
        ])

        buildPages()
        updateLabels()
        NotificationCenter.default.addObserver(
            self, selector: #selector(downloadNotice(_:)),
            name: .wbDownloadNotice, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutPages()
    }

    private func buildPages() {
        for (i, res) in resources.enumerated() {
            let container = UIView()
            container.backgroundColor = .black
            var page = Page(container: container)

            let spinner = UIActivityIndicatorView(style: .large)
            spinner.color = .white
            spinner.hidesWhenStopped = true
            page.spinner = spinner

            let errorButton = UIButton(type: .system)
            errorButton.setTitle(res.expired
                ? "链接失效了\n点右下角下载，喊员工刷新直链"
                : "图片没加载出来\n点这里重试", for: .normal)
            errorButton.titleLabel?.numberOfLines = 0
            errorButton.titleLabel?.textAlignment = .center
            errorButton.titleLabel?.font = UIFont.systemFont(ofSize: 16)
            errorButton.setTitleColor(.white, for: .normal)
            errorButton.tag = i
            errorButton.isHidden = true
            errorButton.addTarget(self, action: #selector(retryTapped(_:)), for: .touchUpInside)
            page.errorButton = errorButton

            if res.mediaKind == "video" {
                let thumb = UIImageView()
                thumb.contentMode = .scaleAspectFit
                thumb.backgroundColor = .black
                container.addSubview(thumb)
                page.thumbView = thumb

                let play = UIButton(type: .system)
                play.setImage(UIImage(systemName: "play.circle.fill"), for: .normal)
                play.tintColor = UIColor.white.withAlphaComponent(0.95)
                play.tag = i
                play.addTarget(self, action: #selector(playTapped(_:)), for: .touchUpInside)
                container.addSubview(play)
                play.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    play.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                    play.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                    play.widthAnchor.constraint(equalToConstant: 76),
                    play.heightAnchor.constraint(equalToConstant: 76)
                ])
                if let imgView = play.imageView {
                    imgView.contentMode = .scaleAspectFit
                    imgView.frame = play.bounds
                    imgView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                }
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
                spinner.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                errorButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                errorButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                errorButton.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
                errorButton.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24)
            ])

            scrollView.addSubview(container)
            pages.append(page)
            loadPage(i)
        }
    }

    private func loadPage(_ i: Int) {
        guard i >= 0, i < pages.count, i < resources.count else { return }
        let page = pages[i]
        let res = resources[i]
        page.errorButton?.isHidden = true
        page.spinner?.startAnimating()
        if res.mediaKind == "video" {
            page.thumbView?.wbLoadVideoThumbnail(urlString: res.url) { [weak self] ok in
                guard let self = self, i < self.pages.count else { return }
                self.pages[i].spinner?.stopAnimating()
                // 视频封面抽不出来不算失败，播放按钮还在，照样能点播
                _ = ok
            }
        } else {
            page.imageView?.wbLoad(urlString: res.url) { [weak self] ok in
                guard let self = self, i < self.pages.count else { return }
                self.pages[i].spinner?.stopAnimating()
                self.pages[i].errorButton?.isHidden = ok
            }
        }
    }

    private func layoutPages() {
        let w = scrollView.bounds.width
        let h = scrollView.bounds.height
        guard w > 0, h > 0 else { return }
        let sizeChanged = lastLayoutSize != scrollView.bounds.size
        scrollView.contentSize = CGSize(width: w * CGFloat(resources.count), height: h)
        for (i, page) in pages.enumerated() {
            page.container.frame = CGRect(x: w * CGFloat(i), y: 0, width: w, height: h)
            page.thumbView?.frame = page.container.bounds
            if let zoomScroll = page.zoomScroll, let imageView = page.imageView {
                zoomScroll.frame = page.container.bounds
                if zoomScroll.zoomScale == 1 {
                    imageView.frame = zoomScroll.bounds
                    zoomScroll.contentSize = zoomScroll.bounds.size
                    zoomScroll.contentOffset = .zero
                }
            }
        }
        // 只在首次排版/尺寸变化（旋转）时钉到当前页；
        // 每次 layout 都重置 offset 会跟左右滑打架、翻页回弹。
        if sizeChanged {
            lastLayoutSize = scrollView.bounds.size
            scrollView.contentOffset = CGPoint(x: w * CGFloat(currentIndex), y: 0)
        }
        view.bringSubviewToFront(downloadButton)
        view.bringSubviewToFront(pageLabel)
        view.bringSubviewToFront(nameLabel)
    }

    private func updateLabels() {
        pageLabel.text = resources.count > 1
            ? "\(currentIndex + 1) / \(resources.count)" : ""
        pageLabel.isHidden = resources.count <= 1
        if currentIndex < resources.count {
            let r = resources[currentIndex]
            nameLabel.text = r.expired ? "链接失效，点下载喊员工刷新直链 · " + r.name : r.name
        }
    }

    private func syncCurrentIndex() {
        guard scrollView.bounds.width > 0, !resources.isEmpty else { return }
        let idx = Int(round(scrollView.contentOffset.x / scrollView.bounds.width))
        let clamped = min(max(idx, 0), resources.count - 1)
        if clamped != currentIndex {
            currentIndex = clamped
            updateLabels()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView else { return }
        syncCurrentIndex()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView else { return }
        syncCurrentIndex()
        updateLabels()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView else { return }
        syncCurrentIndex()
        updateLabels()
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

    @objc private func retryTapped(_ sender: UIButton) {
        loadPage(sender.tag)
    }

    @objc private func playTapped(_ sender: UIButton) {
        guard sender.tag < resources.count,
              let url = URL(string: resources[sender.tag].url) else { return }
        let player = AVPlayer(url: url)
        let playerVC = AVPlayerViewController()
        playerVC.player = player
        present(playerVC, animated: true) {
            player.play()
        }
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

    @objc private func closeTapped() {
        dismiss(animated: true, completion: nil)
    }
}
