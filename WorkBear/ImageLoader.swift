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

extension UIImageView {
    /// 给图片视图加载远程图，带占位图；复用时靠 tag 防串图
    func wbLoad(urlString: String?, placeholder: UIImage? = nil) {
        image = placeholder
        guard let urlString = urlString, !urlString.isEmpty else { return }
        let token = urlString.hashValue
        tag = token
        ImageLoader.shared.loadImage(urlString: urlString) { [weak self] img in
            guard let self = self, self.tag == token, let img = img else { return }
            self.image = img
        }
    }

    func wbLoadVideoThumbnail(urlString: String?) {
        image = nil
        backgroundColor = UIColor.black.withAlphaComponent(0.85)
        guard let urlString = urlString, !urlString.isEmpty else { return }
        let token = urlString.hashValue
        tag = token
        ImageLoader.shared.loadVideoThumbnail(urlString: urlString) { [weak self] img in
            guard let self = self, self.tag == token, let img = img else { return }
            self.image = img
        }
    }
}
