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

    static func request(for urlString: String) -> URLRequest? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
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
        session.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            var image: UIImage? = nil
            if code >= 200 && code < 300, let data = data {
                image = UIImage(data: data)
            }
            if let image = image {
                self.cache.setObject(image, forKey: urlString as NSString)
            }
            DispatchQueue.main.async { completion(image) }
        }.resume()
    }

    /// 视频封面：抽第 1 秒的帧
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
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 640, height: 640)
            var image: UIImage? = nil
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600),
                                             actualTime: nil) {
                image = UIImage(cgImage: cg)
            }
            if let image = image {
                self.cache.setObject(image, forKey: key as NSString)
            }
            DispatchQueue.main.async { completion(image) }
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
        image = nil
        backgroundColor = UIColor.black.withAlphaComponent(0.85)
        guard let urlString = urlString, !urlString.isEmpty else {
            wbLoadToken = nil
            completion?(false)
            return
        }
        let token = "thumb:" + urlString
        wbLoadToken = token
        ImageLoader.shared.loadVideoThumbnail(urlString: urlString) { [weak self] img in
            guard let self = self, self.wbLoadToken == token else { return }
            if let img = img { self.image = img }
            completion?(img != nil)
        }
    }
}
