import UIKit
import AVFoundation
import AVKit

/// 全屏看图/视频：左右滑上下页，图片可双指放大，视频点播放走 AVPlayer 全屏。
/// 每页右下角有下载按钮。
final class MediaViewerViewController: UIViewController, UIScrollViewDelegate {

    private let resources: [WBResource]
    private var currentIndex: Int

    private let scrollView = UIScrollView()
    private let pageLabel = UILabel()
    private let nameLabel = UILabel()
    private let downloadButton = UIButton(type: .custom)
    private var pageViews: [UIView] = []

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

            pageLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            pageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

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
            let page = UIView()
            page.tag = i
            if res.mediaKind == "video" {
                let thumb = UIImageView()
                thumb.contentMode = .scaleAspectFit
                thumb.backgroundColor = .black
                thumb.tag = 100
                page.addSubview(thumb)
                thumb.wbLoadVideoThumbnail(urlString: res.url)

                let play = UIButton(type: .system)
                play.setImage(UIImage(systemName: "play.circle.fill"), for: .normal)
                play.tintColor = UIColor.white.withAlphaComponent(0.95)
                play.tag = i
                play.addTarget(self, action: #selector(playTapped(_:)), for: .touchUpInside)
                page.addSubview(play)
                play.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    play.centerXAnchor.constraint(equalTo: page.centerXAnchor),
                    play.centerYAnchor.constraint(equalTo: page.centerYAnchor),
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
                zoomScroll.tag = 200
                page.addSubview(zoomScroll)

                let imageView = UIImageView()
                imageView.contentMode = .scaleAspectFit
                imageView.tag = 201
                zoomScroll.addSubview(imageView)
                imageView.wbLoad(urlString: res.url)

                let doubleTap = UITapGestureRecognizer(target: self,
                                                       action: #selector(imageDoubleTapped(_:)))
                doubleTap.numberOfTapsRequired = 2
                zoomScroll.addGestureRecognizer(doubleTap)
            }
            scrollView.addSubview(page)
            pageViews.append(page)
        }
    }

    private func layoutPages() {
        let w = scrollView.bounds.width
        let h = scrollView.bounds.height
        guard w > 0 else { return }
        scrollView.contentSize = CGSize(width: w * CGFloat(resources.count), height: h)
        for (i, page) in pageViews.enumerated() {
            page.frame = CGRect(x: w * CGFloat(i), y: 0, width: w, height: h)
            if let thumb = page.viewWithTag(100) {
                thumb.frame = page.bounds
            }
            if let zoomScroll = page.viewWithTag(200) as? UIScrollView {
                zoomScroll.frame = page.bounds
                if let imageView = zoomScroll.viewWithTag(201) {
                    if zoomScroll.zoomScale == 1 {
                        imageView.frame = zoomScroll.bounds
                        zoomScroll.contentSize = zoomScroll.bounds.size
                    }
                }
            }
        }
        scrollView.contentOffset = CGPoint(x: w * CGFloat(currentIndex), y: 0)
    }

    private func updateLabels() {
        pageLabel.text = resources.count > 1
            ? "\(currentIndex + 1) / \(resources.count)" : ""
        if currentIndex < resources.count {
            let r = resources[currentIndex]
            nameLabel.text = r.expired ? "链接失效，点下载喊员工刷新直链 · " + r.name : r.name
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView == self.scrollView, scrollView.bounds.width > 0 else { return }
        currentIndex = Int(round(scrollView.contentOffset.x / scrollView.bounds.width))
        currentIndex = min(max(currentIndex, 0), max(resources.count - 1, 0))
        updateLabels()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        if scrollView == self.scrollView { return nil }
        return scrollView.viewWithTag(201)
    }

    @objc private func imageDoubleTapped(_ gesture: UITapGestureRecognizer) {
        guard let zoomScroll = gesture.view as? UIScrollView else { return }
        if zoomScroll.zoomScale > 1 {
            zoomScroll.setZoomScale(1, animated: true)
        } else {
            zoomScroll.setZoomScale(2.5, animated: true)
        }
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
