import UIKit
import AVFoundation

/// 图片/视频封面加载 + 内存缓存。直链是员工各自的域名，不带 token；
/// 只有跟服务器同域名的地址才带 X-Token（比如头像/上传回来的文件）。
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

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

    /// 视频封面抽帧（没 thumb_url 时才用）：抽 2 秒处，容差放宽到正负无穷，
    /// 隧道直链抽帧经常因为容差太严抽不到、封面一片黑；2 秒抽不到再试别的时间点。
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
        DispatchQueue.global(qos: .userInitiated).async {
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
            var image: UIImage? = nil
            for sec in [2.0, 1.0, 0.5, 5.0, 0.0] {
                if let cg = try? gen.copyCGImage(
                    at: CMTime(seconds: sec, preferredTimescale: 600),
                    actualTime: nil) {
                    image = UIImage(cgImage: cg)
                    break
                }
            }
            if let image = image {
                self.cache.setObject(image, forKey: key as NSString)
            }
            DispatchQueue.main.async { completion(image) }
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
