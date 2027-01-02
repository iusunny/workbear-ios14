import UIKit
import AVFoundation

/// 图片/视频封面加载 + 内存缓存。直链是员工各自的域名，不带 token；
/// 只有跟服务器同域名的地址才带 X-Token（比如头像/上传回来的文件）。
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    // 视频抽帧防踩踏：同一条隧道链接，群聊卡/海报墙/编辑页/播放页
    // 以前各抽各的、没去重没超时没取消，慢隧道被抽帧抢光，
    // 播放和选帧一直加载不出来、界面像死了（老板 2027-01-02 小熊片）。
    // 现在：同链接只抽一次大家等同一张；一次只抽一部（串行）；
    // 12 秒抽不到就取消；失败 2 分钟内不重试；开始播放/选帧时
    // 把抽帧全取消，隧道带宽全让给播放。
    private let thumbQueue = DispatchQueue(label: "wb.thumb", qos: .utility)
    private let thumbLock = NSLock()
    private var thumbWaiters: [String: [(UIImage?) -> Void]] = [:]
    private var thumbFailedAt: [String: Date] = [:]
    private var activeThumbGen: AVAssetImageGenerator? = nil
    private var thumbGeneration = 0

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        session = URLSession(configuration: cfg)
        cache.countLimit = 200
    }

    /// Serveo 免费隧道对浏览器有警告页，App 请求带这个头跳过（官方文档给的）
    static func isServeo(_ url: URL) -> Bool {
        guard let host = url.host else { return false }
        return host.hasSuffix("serveo.net") || host.hasSuffix("serveousercontent.com")
    }

    static func request(for urlString: String) -> URLRequest? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        if isServeo(url) {
            req.setValue("true", forHTTPHeaderField: "serveo-skip-browser-warning")
        }
        // xhamster CDN 直链下载/探大小也要 Referer+浏览器 UA，不然被拒
        for (k, v) in WBVideoLinkResolver.playbackHeaders(for: url) {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let base = URL(string: APIClient.shared.baseURLString),
           url.host == base.host,
           let t = APIClient.shared.token, !t.isEmpty {
            req.setValue(t, forHTTPHeaderField: "X-Token")
        }
        return req
    }

    func loadImage(urlString: String, completion: @escaping (UIImage?) -> Void) {
        if let cached = cache.object(forKey: urlString as NSString) {
            completion(cached)
            return
        }
        if urlString.hasPrefix("file://"), let url = URL(string: urlString) {
            let image = UIImage(contentsOfFile: url.path)
            if let image = image {
                cache.setObject(image, forKey: urlString as NSString)
            }
            completion(image)
            return
        }
        guard let req = ImageLoader.request(for: urlString) else {
            completion(nil)
            return
        }
        func attempt(_ left: Int) {
            self.session.dataTask(with: req) { data, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                var image: UIImage? = nil
                if code >= 200 && code < 300, let data = data {
                    image = UIImage(data: data)
                }
                if let image = image {
                    self.cache.setObject(image, forKey: urlString as NSString)
                    DispatchQueue.main.async { completion(image) }
                } else if left > 0 {
                    // 封面小图偶尔被网络抖一下就没预览，自动重试一次
                    DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                        attempt(left - 1)
                    }
                } else {
                    DispatchQueue.main.async { completion(nil) }
                }
            }.resume()
        }
        attempt(1)
    }

    /// 开始播放/选帧前调用：把正在抽的封面帧全取消，
    /// 隧道带宽全让给播放，不再互相抢到谁都加载不出来。
    func cancelAllVideoThumbnails() {
        thumbLock.lock()
        thumbGeneration += 1
        let gen = activeThumbGen
        activeThumbGen = nil
        let waiters = thumbWaiters.values.flatMap { $0 }
        thumbWaiters.removeAll()
        thumbLock.unlock()
        gen?.cancelAllCGImageGeneration()
        if !waiters.isEmpty {
            DispatchQueue.main.async { waiters.forEach { $0(nil) } }
        }
    }

    /// 视频封面抽帧（没 thumb_url 时才用）：抽 2 秒处，容差放宽到正负无穷。
    /// 同链接去重、串行、12 秒超时取消、失败 2 分钟内不重试，
    /// 免得海报墙/群聊卡反复刷新就反复去慢隧道抽帧踩踏。
    func loadVideoThumbnail(urlString: String, completion: @escaping (UIImage?) -> Void) {
        let key = "thumb:" + urlString
        if let cached = cache.object(forKey: key as NSString) {
            completion(cached)
            return
        }
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        thumbLock.lock()
        if thumbWaiters[key] != nil {
            thumbWaiters[key]?.append(completion)
            thumbLock.unlock()
            return
        }
        if let failed = thumbFailedAt[key],
           Date().timeIntervalSince(failed) < 120 {
            thumbLock.unlock()
            completion(nil)
            return
        }
        thumbWaiters[key] = [completion]
        let generation = thumbGeneration
        thumbLock.unlock()

        thumbQueue.async { [weak self] in
            guard let self = self else { return }
            func finish(_ image: UIImage?) {
                self.thumbLock.lock()
                let waiters = self.thumbWaiters.removeValue(forKey: key) ?? []
                if self.activeThumbGen != nil { self.activeThumbGen = nil }
                if let image = image {
                    self.cache.setObject(image, forKey: key as NSString)
                    self.thumbFailedAt.removeValue(forKey: key)
                } else if generation == self.thumbGeneration {
                    // 被播放取消的不记失败，播完回来还能再抽
                    self.thumbFailedAt[key] = Date()
                }
                self.thumbLock.unlock()
                if !waiters.isEmpty {
                    DispatchQueue.main.async { waiters.forEach { $0(image) } }
                }
            }
            self.thumbLock.lock()
            let stale = generation != self.thumbGeneration
            self.thumbLock.unlock()
            if stale { finish(nil); return }

            var headers: [String: String] = [:]
            if ImageLoader.isServeo(url) {
                headers["serveo-skip-browser-warning"] = "true"
            }
            if let base = URL(string: APIClient.shared.baseURLString),
               url.host == base.host,
               let t = APIClient.shared.token, !t.isEmpty {
                headers["X-Token"] = t
            }
            let options: [String: Any]? = headers.isEmpty ? nil
                : ["AVURLAssetHTTPHeaderFieldsKey": headers]
            let asset = AVURLAsset(url: url, options: options)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 640, height: 640)
            gen.requestedTimeToleranceBefore = .positiveInfinity
            gen.requestedTimeToleranceAfter = .positiveInfinity
            self.thumbLock.lock()
            if generation != self.thumbGeneration {
                self.thumbLock.unlock()
                finish(nil)
                return
            }
            self.activeThumbGen = gen
            self.thumbLock.unlock()
            // 12 秒抽不到就取消，别占着串行队列和隧道不放
            DispatchQueue.global().asyncAfter(deadline: .now() + 12) {
                gen.cancelAllCGImageGeneration()
            }
            var image: UIImage? = nil
            for sec in [2.0, 0.5] {
                if let cg = try? gen.copyCGImage(
                    at: CMTime(seconds: sec, preferredTimescale: 600),
                    actualTime: nil) {
                    image = UIImage(cgImage: cg)
                    break
                }
                self.thumbLock.lock()
                let cancelled = generation != self.thumbGeneration
                self.thumbLock.unlock()
                if cancelled { break }
            }
            finish(image)
        }
    }

    /// 视频封面：优先服务器 thumb_url 小图（快、不吃隧道流量），
    /// 没有或加载失败才去视频里抽帧。
    func loadVideoCover(thumbUrl: String?, videoUrl: String,
                        completion: @escaping (UIImage?) -> Void) {
        if let t = thumbUrl, !t.isEmpty {
            loadImage(urlString: t) { img in
                if let img = img {
                    completion(img)
                } else {
                    self.loadVideoThumbnail(urlString: videoUrl, completion: completion)
                }
            }
        } else {
            loadVideoThumbnail(urlString: videoUrl, completion: completion)
        }
    }
}

private var wbLoadTokenKey: UInt8 = 0

extension UIImageView {
    // 防串图标记存关联对象，绝不能用 tag：全屏查看器靠 tag 找图片框排版，
    // 以前 wbLoad 把 tag 覆盖成 hash，全屏图片框找不到、没尺寸，点开就是黑屏。
    private var wbLoadToken: String? {
        get { objc_getAssociatedObject(self, &wbLoadTokenKey) as? String }
        set { objc_setAssociatedObject(self, &wbLoadTokenKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// 给图片视图加载远程图，带占位图；复用时靠关联对象防串图
    func wbLoad(urlString: String?, placeholder: UIImage? = nil,
                completion: ((Bool) -> Void)? = nil) {
        image = placeholder
        guard let urlString = urlString, !urlString.isEmpty else {
            wbLoadToken = nil
            completion?(false)
            return
        }
        wbLoadToken = urlString
        ImageLoader.shared.loadImage(urlString: urlString) { [weak self] img in
            guard let self = self, self.wbLoadToken == urlString else { return }
            if let img = img { self.image = img }
            completion?(img != nil)
        }
    }

    func wbLoadVideoThumbnail(urlString: String?,
                              completion: ((Bool) -> Void)? = nil) {
        wbLoadVideoCover(thumbUrl: nil, videoUrl: urlString, completion: completion)
    }

    /// 视频封面：thumb_url 优先，没有/失败再抽帧。失败时 completion(false)，
    /// 调用方负责显示文件名+大小，别留纯黑。
    func wbLoadVideoCover(thumbUrl: String?, videoUrl: String?,
                          completion: ((Bool) -> Void)? = nil) {
        image = nil
        backgroundColor = UIColor(white: 0.16, alpha: 1)
        guard let videoUrl = videoUrl, !videoUrl.isEmpty else {
            wbLoadToken = nil
            completion?(false)
            return
        }
        let token = "cover:" + (thumbUrl ?? "") + "|" + videoUrl
        wbLoadToken = token
        ImageLoader.shared.loadVideoCover(thumbUrl: thumbUrl, videoUrl: videoUrl) { [weak self] img in
            guard let self = self, self.wbLoadToken == token else { return }
            if let img = img { self.image = img }
            completion?(img != nil)
        }
    }
}
