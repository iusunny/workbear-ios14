import UIKit

extension Notification.Name {
    static let wbEmployeesUpdated = Notification.Name("wb.employeesUpdated")
    static let wbDownloadsChanged = Notification.Name("wb.downloadsChanged")
    static let wbDownloadNotice = Notification.Name("wb.downloadNotice")
    static let wbResourceUpdated = Notification.Name("wb.resourceUpdated")
    static let wbLegacyResourceRegistered = Notification.Name("wb.legacyResourceRegistered")
    static let wbUnauthorized = Notification.Name("wb.unauthorized")
    static let wbLoggedOut = Notification.Name("wb.loggedOut")
}

enum WBColor {
    static let accent = UIColor(red: 0.13, green: 0.55, blue: 0.35, alpha: 1)   // 绿色主色
    static let bubbleMine = UIColor(red: 0.58, green: 0.85, blue: 0.58, alpha: 1)
    static let bubbleOther = UIColor.white
    static let chatBackground = UIColor(red: 0.93, green: 0.93, blue: 0.93, alpha: 1)
    static let online = UIColor(red: 0.16, green: 0.75, blue: 0.30, alpha: 1)
    static let busy = UIColor(red: 0.95, green: 0.55, blue: 0.10, alpha: 1)
    static let offline = UIColor(red: 0.70, green: 0.70, blue: 0.70, alpha: 1)
    static let danger = UIColor(red: 0.85, green: 0.20, blue: 0.20, alpha: 1)
}

enum WBFormat {
    static func time(_ ts: Double) -> String {
        if ts <= 0 { return "" }
        let date = Date(timeIntervalSince1970: ts > 10_000_000_000 ? ts / 1000.0 : ts)
        let cal = Calendar.current
        let f = DateFormatter()
        if cal.isDateInToday(date) {
            f.dateFormat = "HH:mm"
        } else if cal.isDateInYesterday(date) {
            f.dateFormat = "昨天 HH:mm"
        } else {
            f.dateFormat = "MM-dd HH:mm"
        }
        return f.string(from: date)
    }

    static func size(_ bytes: Int64) -> String {
        if bytes <= 0 { return "" }
        let units = ["B", "KB", "MB", "GB"]
        var v = Double(bytes)
        var i = 0
        while v >= 1024 && i < units.count - 1 {
            v /= 1024
            i += 1
        }
        if i == 0 { return "\(bytes) B" }
        return String(format: "%.1f %@", v, units[i])
    }
}

extension UIViewController {
    func wbAlert(_ title: String, _ message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "知道了", style: .default, handler: nil))
        present(a, animated: true, completion: nil)
    }

    /// 顶部飘一条小提示，2 秒自动消失
    func wbToast(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: 14)
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.layer.cornerRadius = 8
        label.layer.masksToBounds = true
        let w = view.bounds.width - 60
        let h = max(36, text.boundingRect(with: CGSize(width: w - 24, height: 200),
                                           options: [.usesLineFragmentOrigin],
                                           attributes: [.font: label.font!], context: nil).height + 18)
        label.frame = CGRect(x: 30, y: view.safeAreaInsets.top + 56, width: w, height: h)
        view.addSubview(label)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            UIView.animate(withDuration: 0.3, animations: { label.alpha = 0 }) { _ in
                label.removeFromSuperview()
            }
        }
    }
}

extension UIView {
    func wbPin(to other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom)
        ])
    }
}

/// 头像占位字：不能只取首字（熊大/熊二都是熊、小熊/小豆/小米都是小、17号/16号都是1，分不清）。
/// 带数字的取数字（17/16）；小X/熊X 取后一个字（熊/豆/米/呆/大/二）；其余取首字。
func wbAvatarText(name: String) -> String {
    let digits = name.filter { $0.isNumber }
    if !digits.isEmpty { return digits }
    let chars = Array(name)
    if chars.count >= 2, chars[0] == "小" || chars[0] == "熊" {
        return String(chars[chars.count - 1])
    }
    return String(name.prefix(1))
}

/// 头像占位：没头像图时显示能分清人的字，底色按名字分几种，一眼能认
func wbAvatarPlaceholder(name: String, size: CGFloat) -> UIImage {
    let palette: [UIColor] = [
        UIColor(red: 0.13, green: 0.55, blue: 0.35, alpha: 1),
        UIColor(red: 0.85, green: 0.45, blue: 0.15, alpha: 1),
        UIColor(red: 0.20, green: 0.45, blue: 0.80, alpha: 1),
        UIColor(red: 0.55, green: 0.35, blue: 0.75, alpha: 1),
        UIColor(red: 0.75, green: 0.25, blue: 0.35, alpha: 1),
        UIColor(red: 0.15, green: 0.60, blue: 0.60, alpha: 1)
    ]
    var hash = 0
    for scalar in name.unicodeScalars { hash = (hash &* 31) &+ Int(scalar.value) }
    let bg = palette[abs(hash) % palette.count]
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
    return renderer.image { ctx in
        bg.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let text = wbAvatarText(name: name)
        let fontSize = text.count >= 2 ? size * 0.38 : size * 0.45
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: fontSize),
            .foregroundColor: UIColor.white
        ]
        let ts = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: (size - ts.width) / 2, y: (size - ts.height) / 2),
                  withAttributes: attrs)
    }
}

/// 头像图压缩：缩到最大 512x512 再转 JPEG，上传小、服务器存着不占地方
func wbAvatarJPEGData(_ image: UIImage) -> Data? {
    let maxSide: CGFloat = 512
    let scale = min(1, maxSide / max(image.size.width, image.size.height))
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let renderer = UIGraphicsImageRenderer(size: size)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: size))
    }
    return resized.jpegData(compressionQuality: 0.85)
}

// MARK: - 网上视频页现抓直链（xhamster 等）
// 原站直链带过期时间和 IP 绑定，员工贴的直链过一会就播不了。
// 点卡时手机自己用桌面版页面现抓一条新的，IP 对得上，App 里直接播；
// 抓不到才打开原站。每次点都现抓，不存旧直链。
enum WBVideoLinkResolver {
    static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"

    /// 现抓的 CDN 直链播放/下载要带的头：CDN 认 Referer+浏览器 UA，
    /// AVPlayer 默认 UA 又没 Referer 会被拒，报 -11850 操作停止。
    static func playbackHeaders(for url: URL) -> [String: String] {
        guard let host = url.host?.lowercased(),
              host.contains("xhcdn") || host.contains("ahcdn")
                || host.contains("xhamster") else { return [:] }
        return ["User-Agent": desktopUA, "Referer": "https://xhamster.com/"]
    }

    static func resolve(pageURL: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: pageURL) else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        // 桌面版 UA 才能拿到带直链的完整页面，手机版只有年龄墙
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("https://xhamster.com/", forHTTPHeaderField: "Referer")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var found: String? = nil
            if let data = data, let html = String(data: data, encoding: .utf8) {
                found = extract(from: html)
            }
            DispatchQueue.main.async { completion(found) }
        }.resume()
    }

    static func extract(from html: String) -> String? {
        let text = html.replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "&amp;", with: "&")
        // 先找 mp4 直链（h264 优先，清晰度高优先），没有再找 m3u8
        let patterns = [
            "https://[^\"' ]+\\.h264\\.mp4[^\"' ]*",
            "https://[^\"' ]+\\.mp4[^\"' ]*",
            "https://[^\"' ]+\\.m3u8[^\"' ]*",
        ]
        for (pi, pattern) in patterns.enumerated() {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = text as NSString
            var candidates: [String] = []
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let u = ns.substring(with: m.range)
                // 封面预览小视频不要
                if u.contains("thumb") { continue }
                if pi < 2 && !(u.contains("xhcdn") || u.contains("ahcdn")
                                || u.contains("/videos/") || u.contains("video")) { continue }
                if !candidates.contains(u) { candidates.append(u) }
            }
            if candidates.isEmpty { continue }
            // 清晰度高的排前面：720 > 480 > 240 > 144
            func score(_ u: String) -> Int {
                if u.contains("720p") { return 4 }
                if u.contains("480p") { return 3 }
                if u.contains("240p") { return 2 }
                if u.contains("144p") { return 1 }
                return 0
            }
            candidates.sort { score($0) > score($1) }
            return candidates.first
        }
        return nil
    }
}

// MARK: - 外观：字号 + 聊天背景（图片/视频，本地/在线）

import AVFoundation
import Photos

extension Notification.Name {
    static let wbAppearanceChanged = Notification.Name("wb.appearanceChanged")
}

enum WBAppearance {
    private static let d = UserDefaults.standard
    static var fontSize: CGFloat {
        get { let v = d.double(forKey: "wb.fontSize"); return v > 0 ? CGFloat(v) : 16 }
        set { d.set(Double(newValue), forKey: "wb.fontSize"); notify() }
    }
    /// 背景类型："" 无 / "image" / "video"
    static var bgKind: String {
        get { d.string(forKey: "wb.bgKind") ?? "" }
        set { d.set(newValue, forKey: "wb.bgKind") }
    }
    /// 背景文件本地路径（本地选的复制进来，在线的下载缓存进来，都存 App 里）
    static var bgPath: String {
        get { d.string(forKey: "wb.bgPath") ?? "" }
        set { d.set(newValue, forKey: "wb.bgPath") }
    }
    static var bgSource: String {
        get { d.string(forKey: "wb.bgSource") ?? "" }
        set { d.set(newValue, forKey: "wb.bgSource") }
    }
    /// 相册原文件直调：只记 PHAsset 标识，不复制、不压缩。
    /// 相册里删了原文件背景就没了（老板已确认要这种）。
    static var bgAssetId: String {
        get { d.string(forKey: "wb.bgAssetId") ?? "" }
        set { d.set(newValue, forKey: "wb.bgAssetId") }
    }
    /// 背景版本号：每次换背景/换单独声音都 +1。
    /// 以前新旧背景存同一个文件名（chat-background.mp4/.jpg），
    /// 路径没变，聊天页和外观预览都以为没换、不刷新，要关软件重开才变。
    /// 现在文件也用唯一名，版本号再兜底，换了立刻认得出来。
    static var bgRevision: Int {
        get { d.integer(forKey: "wb.bgRevision") }
        set { d.set(newValue, forKey: "wb.bgRevision") }
    }
    static func bumpBgRevision() { bgRevision += 1 }
    /// 单独声音版本号：换声音只动声音，不重载画面；换画面也不清声音
    static var audioRevision: Int {
        get { d.integer(forKey: "wb.audioRevision") }
        set { d.set(newValue, forKey: "wb.audioRevision") }
    }
    static func bumpAudioRevision() { audioRevision += 1 }
    static var bgPictureSignature: String {
        [bgKind, bgPath, bgAssetId, bgContentMode,
         "\(bgClipStart)", "\(bgClipEnd)", "\(bgRevision)"].joined(separator: "|")
    }
    static var bgAudioSignature: String {
        [bgAudioPath, "\(bgMuted)", "\(audioRevision)"].joined(separator: "|")
    }
    /// 背景签名（不含变暗/字体/字号：那几样不该重载视频）。
    /// 聊天页和外观预览共用这一份，免得两边判断不一致、预览不变。
    static var bgSignature: String {
        [bgKind, bgPath, bgAssetId, bgContentMode, "\(bgMuted)",
         "\(bgClipStart)", "\(bgClipEnd)", bgAudioPath,
         "\(bgRevision)"].joined(separator: "|")
    }
    /// 背景铺满方式：fill 填充铺满裁边 / fit 完整适配留边 / original 原始大小居中
    static var bgContentMode: String {
        get { d.string(forKey: "wb.bgContentMode") ?? "fill" }
        set { d.set(newValue, forKey: "wb.bgContentMode"); notify() }
    }
    /// 背景变暗程度 0-0.8，保证文字看得清
    static var bgDim: CGFloat {
        get { d.object(forKey: "wb.bgDim") == nil ? 0.25 : CGFloat(d.double(forKey: "wb.bgDim")) }
        set { d.set(Double(newValue), forKey: "wb.bgDim"); notify() }
    }
    /// 背景视频声音开关，默认静音
    static var bgMuted: Bool {
        get { d.object(forKey: "wb.bgMuted") == nil ? true : d.bool(forKey: "wb.bgMuted") }
        set { d.set(newValue, forKey: "wb.bgMuted"); notify() }
    }
    /// 背景视频片段循环起止（秒），end<=start 表示整段循环
    static var bgClipStart: Double {
        get { d.double(forKey: "wb.bgClipStart") }
        set { d.set(newValue, forKey: "wb.bgClipStart"); notify() }
    }
    static var bgClipEnd: Double {
        get { d.double(forKey: "wb.bgClipEnd") }
        set { d.set(newValue, forKey: "wb.bgClipEnd"); notify() }
    }
    /// 内置好看字体（系统自带，不用下载）
    static let fontChoices: [(label: String, name: String)] = [
        ("默认黑体", ""),
        ("苹方", "PingFangSC-Regular"),
        ("华文黑体", "STHeitiSC-Medium"),
        ("华文宋体", "STSongti-SC-Regular"),
        ("华文楷体", "STKaiti-SC-Regular"),
        ("华文圆体", "STYuanti-SC-Regular"),
        ("华文仿宋", "STFangsong"),
    ]
    static var fontName: String {
        get { d.string(forKey: "wb.fontName") ?? "" }
        set { d.set(newValue, forKey: "wb.fontName"); notify() }
    }
    static func font(size: CGFloat, bold: Bool = false) -> UIFont {
        if !fontName.isEmpty, let f = UIFont(name: fontName, size: size) { return f }
        return bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
    }
    /// 背景声音单独选：和画面分开，自由组合（画面A + 声音B）
    static var bgAudioPath: String {
        get { d.string(forKey: "wb.bgAudioPath") ?? "" }
        set { d.set(newValue, forKey: "wb.bgAudioPath") }
    }
    static var bgAudioSource: String {
        get { d.string(forKey: "wb.bgAudioSource") ?? "" }
        set { d.set(newValue, forKey: "wb.bgAudioSource") }
    }
    static var hasSeparateAudio: Bool {
        !bgAudioPath.isEmpty && FileManager.default.fileExists(atPath: bgAudioPath)
    }
    static func clearSeparateAudio() {
        let old = bgAudioPath
        bgAudioPath = ""; bgAudioSource = ""; bumpAudioRevision(); notify()
        if !old.isEmpty { try? FileManager.default.removeItem(atPath: old) }
    }
    static func setLocalAudio(from url: URL, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dest = dir.appendingPathComponent(
                "chat-background-audio-\(UUID().uuidString).\(ext)")
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
                DispatchQueue.main.async {
                    let old = bgAudioPath
                    bgAudioPath = dest.path; bgAudioSource = "本地文件"
                    bumpAudioRevision(); bgMuted = false; notify()
                    if !old.isEmpty, old != dest.path {
                        try? FileManager.default.removeItem(atPath: old)
                    }
                    completion(true)
                }
            } catch { DispatchQueue.main.async { completion(false) } }
        }
    }
    static func setOnlineAudio(urlString: String,
                               completion: @escaping (Bool, String) -> Void) {
        guard let url = URL(string: urlString), url.host != nil else {
            completion(false, "链接格式不对"); return
        }
        let ext = url.pathExtension.lowercased()
        guard ["mp3","m4a","aac","wav","mp4","mov"].contains(ext) else {
            completion(false, "声音链接要以 .mp3/.m4a/.mp4 结尾"); return
        }
        URLSession.shared.downloadTask(with: url) { tmp, _, error in
            guard let tmp = tmp, error == nil else {
                DispatchQueue.main.async { completion(false, "声音下载失败，链接可能过期了") }
                return
            }
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dest = dir.appendingPathComponent(
                "chat-background-audio-\(UUID().uuidString).\(ext)")
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: tmp, to: dest)
                DispatchQueue.main.async {
                    let old = bgAudioPath
                    bgAudioPath = dest.path; bgAudioSource = urlString
                    bumpAudioRevision(); bgMuted = false; notify()
                    if !old.isEmpty, old != dest.path {
                        try? FileManager.default.removeItem(atPath: old)
                    }
                    completion(true, "背景声音设好了，和画面分开播")
                }
            } catch { DispatchQueue.main.async { completion(false, "存声音失败") } }
        }.resume()
    }
    // MARK: 最近背景（最多 6 个缩略图，在线的也进，超了删最旧）
    struct RecentBg: Codable {
        var id: String
        var kind: String
        var assetId: String
        var path: String
        var source: String
        var thumbPath: String
        var ts: Double
    }
    static var recentBgs: [RecentBg] {
        get {
            guard let data = d.data(forKey: "wb.recentBgs"),
                  let list = try? JSONDecoder().decode([RecentBg].self, from: data)
            else { return [] }
            return list
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                d.set(data, forKey: "wb.recentBgs")
            }
        }
    }
    private static func thumbDir() -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bg-thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private static func saveThumb(_ image: UIImage, id: String) -> String {
        // 缩略图只是小图预览，压小不影响背景原文件
        let target: CGFloat = 180
        let scale = min(1, target / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * scale),
                          height: max(1, image.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: size)
        let small = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = small.jpegData(compressionQuality: 0.7) else { return "" }
        let dest = thumbDir().appendingPathComponent("\(id).jpg")
        do { try data.write(to: dest); return dest.path } catch { return "" }
    }
    private static func makeThumb(for entry: RecentBg) {
        let finish: (UIImage?) -> Void = { image in
            guard let image = image else { return }
            let path = saveThumb(image, id: entry.id)
            guard !path.isEmpty else { return }
            DispatchQueue.main.async {
                var list = recentBgs
                if let i = list.firstIndex(where: { $0.id == entry.id }) {
                    list[i].thumbPath = path
                    recentBgs = list
                    notify()
                }
            }
        }
        if !entry.assetId.isEmpty,
           let asset = PHAsset.fetchAssets(withLocalIdentifiers: [entry.assetId],
                                           options: nil).firstObject {
            let opt = PHImageRequestOptions()
            opt.isNetworkAccessAllowed = true
            opt.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 240, height: 240),
                contentMode: .aspectFill, options: opt) { image, _ in finish(image) }
        } else if entry.kind == "video", !entry.path.isEmpty {
            DispatchQueue.global(qos: .userInitiated).async {
                let asset = AVURLAsset(url: URL(fileURLWithPath: entry.path))
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 240, height: 240)
                let cg = try? gen.copyCGImage(
                    at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil)
                finish(cg.map { UIImage(cgImage: $0) })
            }
        } else if !entry.path.isEmpty {
            finish(UIImage(contentsOfFile: entry.path))
        }
    }
    /// 新背景进最近列表最前；同相册文件/同链接去重；超过 6 个删最旧
    /// （删它的缓存文件和缩略图，相册原文件不删）。
    /// 只动画面记录，单独声音 bgAudioPath 不碰。
    static func addRecent(kind: String, assetId: String, path: String, source: String) {
        var list = recentBgs
        let dup = list.filter {
            (!assetId.isEmpty && $0.assetId == assetId)
                || (!path.isEmpty && $0.path == path)
                || (source.hasPrefix("http") && $0.source == source)
        }
        list.removeAll { e in dup.contains(where: { $0.id == e.id }) }
        let entry = RecentBg(id: UUID().uuidString, kind: kind, assetId: assetId,
                             path: path, source: source, thumbPath: "",
                             ts: Date().timeIntervalSince1970)
        list.insert(entry, at: 0)
        var evicted: [RecentBg] = []
        while list.count > 6 { evicted.append(list.removeLast()) }
        recentBgs = list
        for e in dup + evicted {
            if !e.thumbPath.isEmpty { try? FileManager.default.removeItem(atPath: e.thumbPath) }
            if !e.path.isEmpty, e.path != bgPath,
               !list.contains(where: { $0.path == e.path }) {
                try? FileManager.default.removeItem(atPath: e.path)
            }
        }
        makeThumb(for: entry)
    }
    /// 点缩略图换回这个背景：只换画面，单独声音保留不清。
    static func applyRecent(_ entry: RecentBg) {
        bgKind = entry.kind; bgPath = entry.path
        bgAssetId = entry.assetId; bgSource = entry.source
        bumpBgRevision(); notify()
        var list = recentBgs
        list.removeAll { $0.id == entry.id }
        list.insert(entry, at: 0)
        recentBgs = list
        notify()
    }
    static func seedRecentIfNeeded() {
        guard recentBgs.isEmpty, hasBackground else { return }
        addRecent(kind: bgKind, assetId: bgAssetId, path: bgPath, source: bgSource)
    }
    private static func cleanupOldBgFile(_ old: String) {
        // 还在最近 6 个里就留着，点缩略图还能换回来
        guard !old.isEmpty, old != bgPath,
              !recentBgs.contains(where: { $0.path == old }) else { return }
        try? FileManager.default.removeItem(atPath: old)
    }
    static var hasBackground: Bool {
        guard !bgKind.isEmpty else { return false }
        if !bgAssetId.isEmpty { return true }
        return !bgPath.isEmpty && FileManager.default.fileExists(atPath: bgPath)
    }
    /// 相册直调设背景：记标识，原文件不复制不压缩，立刻刷新。
    /// 只换画面，单独声音保留。
    static func setPhotoBackground(asset: PHAsset, kind: String) {
        let old = bgPath
        bgKind = kind; bgPath = ""; bgAssetId = asset.localIdentifier
        bgSource = "相册原文件（不压缩）"
        bumpBgRevision(); notify()
        addRecent(kind: kind, assetId: asset.localIdentifier, path: "",
                  source: bgSource)
        cleanupOldBgFile(old)
        notify()
    }
    static func notify() {
        NotificationCenter.default.post(name: .wbAppearanceChanged, object: nil)
    }
    static func clearBackground() {
        // 只清画面，单独声音保留；最近 6 个留着可点回
        let old = bgPath
        bgKind = ""; bgPath = ""; bgAssetId = ""; bgSource = ""
        bumpBgRevision(); notify()
        cleanupOldBgFile(old)
    }
    private static func bgFileURL(ext: String) -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("chat-background-\(UUID().uuidString).\(ext)")
    }
    /// 本地图片/视频：复制进 App 存着，原文件删了背景还在
    static func setLocalBackground(from url: URL, kind: String,
                                   completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ext = url.pathExtension.isEmpty ? (kind == "video" ? "mp4" : "jpg") : url.pathExtension
            let dest = bgFileURL(ext: ext)
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
                DispatchQueue.main.async {
                    let old = bgPath
                    bgKind = kind; bgPath = dest.path; bgAssetId = ""
                    bgSource = "本地文件"
                    bumpBgRevision(); notify()
                    addRecent(kind: kind, assetId: "", path: dest.path, source: bgSource)
                    cleanupOldBgFile(old)
                    notify()
                    completion(true)
                }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }
    static func setLocalImage(_ image: UIImage, completion: @escaping (Bool) -> Void) {
        guard let data = image.jpegData(compressionQuality: 0.9) else { completion(false); return }
        let dest = bgFileURL(ext: "jpg")
        do {
            try data.write(to: dest)
            let old = bgPath
            bgKind = "image"; bgPath = dest.path; bgAssetId = ""
            bgSource = "本地图片"
            bumpBgRevision(); notify()
            addRecent(kind: "image", assetId: "", path: dest.path, source: bgSource)
            cleanupOldBgFile(old)
            notify()
            completion(true)
        } catch { completion(false) }
    }
    /// 在线图片/视频链接：下载缓存进 App，不每次打开重新下
    static func setOnlineBackground(urlString: String,
                                    completion: @escaping (Bool, String) -> Void) {
        guard let url = URL(string: urlString), url.host != nil else {
            completion(false, "链接格式不对"); return
        }
        let ext = url.pathExtension.lowercased()
        let videoExts = ["mp4", "mov", "m4v"]
        let imageExts = ["jpg", "jpeg", "png", "gif", "webp", "heic"]
        let kind = videoExts.contains(ext) ? "video" : "image"
        if !videoExts.contains(ext) && !imageExts.contains(ext) {
            completion(false, "链接要以 .mp4/.mov 或 .jpg/.png 结尾"); return
        }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.setValue("serveo-skip-browser-warning", forHTTPHeaderField: "serveo-skip-browser-warning")
        URLSession.shared.downloadTask(with: req) { tmp, _, error in
            guard let tmp = tmp, error == nil else {
                DispatchQueue.main.async { completion(false, "下载失败，链接可能过期了") }
                return
            }
            let dest = bgFileURL(ext: ext.isEmpty ? "jpg" : ext)
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: tmp, to: dest)
                DispatchQueue.main.async {
                    let old = bgPath
                    bgKind = kind; bgPath = dest.path; bgAssetId = ""
                    bgSource = urlString
                    bumpBgRevision(); notify()
                    addRecent(kind: kind, assetId: "", path: dest.path, source: urlString)
                    cleanupOldBgFile(old)
                    notify()
                    completion(true, kind == "video" ? "在线视频背景设好了" : "在线图片背景设好了")
                }
            } catch {
                DispatchQueue.main.async { completion(false, "存背景失败") }
            }
        }.resume()
    }
}

/// 聊天背景层：图片铺满；视频静音循环，不出声、不挡消息（不吃点击）
final class WBChatBackgroundView: UIView {
    private let imageView = UIImageView()
    private let dimView = UIView()
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var endObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private var audioPlayer: AVAudioPlayer?
    private var playingAudioPath = ""
    private var videoNaturalSize: CGSize = .zero
    /// 外观设置页的预览用：只看画面不出声，免得和聊天页背景声音叠一起
    private let forceMuted: Bool

    init(frame: CGRect = .zero, forceMuted: Bool = false) {
        self.forceMuted = forceMuted
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = WBColor.chatBackground
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)
        dimView.backgroundColor = UIColor.black.withAlphaComponent(WBAppearance.bgDim)
        addSubview(dimView)
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        dimView.frame = bounds
        if WBAppearance.bgContentMode == "original", videoNaturalSize.width > 0 {
            // 原始大小：视频按原尺寸居中，不放大不缩小，超出屏幕的部分裁掉
            playerLayer?.frame = CGRect(
                x: (bounds.width - videoNaturalSize.width) / 2,
                y: (bounds.height - videoNaturalSize.height) / 2,
                width: videoNaturalSize.width, height: videoNaturalSize.height)
        } else {
            playerLayer?.frame = bounds
        }
    }

    func reload() {
        stopVideo()
        startSeparateAudioIfNeeded()
        dimView.backgroundColor = UIColor.black.withAlphaComponent(
            WBAppearance.hasBackground ? WBAppearance.bgDim : 0)
        guard WBAppearance.hasBackground else {
            imageView.image = nil
            backgroundColor = WBColor.chatBackground
            return
        }
        backgroundColor = .black
        let revision = WBAppearance.bgRevision
        if !WBAppearance.bgAssetId.isEmpty {
            // 相册原文件直调：不复制不压缩，每次按标识向相册要原文件
            loadPhotoAsset(revision: revision)
        } else if WBAppearance.bgKind == "video" {
            setupVideo(item: AVPlayerItem(url: URL(fileURLWithPath: WBAppearance.bgPath)))
        } else {
            applyImageContentMode()
            imageView.image = UIImage(contentsOfFile: WBAppearance.bgPath)
        }
        setNeedsLayout()
        bringSubviewToFront(dimView)
    }

    private func applyImageContentMode() {
        switch WBAppearance.bgContentMode {
        case "fit": imageView.contentMode = .scaleAspectFit
        case "original": imageView.contentMode = .center
        default: imageView.contentMode = .scaleAspectFill
        }
    }

    private func loadPhotoAsset(revision: Int) {
        let assetId = WBAppearance.bgAssetId
        // 先拿最近缩略图垫着，原文件到了再换，免得黑一下
        if let entry = WBAppearance.recentBgs.first(where: { $0.assetId == assetId }),
           !entry.thumbPath.isEmpty {
            applyImageContentMode()
            imageView.image = UIImage(contentsOfFile: entry.thumbPath)
        }
        guard let asset = PHAsset.fetchAssets(
            withLocalIdentifiers: [assetId], options: nil).firstObject else {
            // 相册原文件被删了：背景失效，提示去重选，不假装还在
            imageView.image = nil
            backgroundColor = WBColor.chatBackground
            return
        }
        if WBAppearance.bgKind == "video" {
            let opt = PHVideoRequestOptions()
            opt.isNetworkAccessAllowed = true
            opt.version = .original
            opt.deliveryMode = .highQualityFormat
            PHImageManager.default().requestAVAsset(forVideo: asset, options: opt) {
                [weak self] avAsset, _, _ in
                DispatchQueue.main.async {
                    guard let self = self,
                          WBAppearance.bgRevision == revision,
                          WBAppearance.bgAssetId == assetId,
                          let avAsset = avAsset else { return }
                    self.setupVideo(item: AVPlayerItem(asset: avAsset))
                    self.setNeedsLayout()
                    self.bringSubviewToFront(self.dimView)
                }
            }
        } else {
            let opt = PHImageRequestOptions()
            opt.isNetworkAccessAllowed = true
            opt.version = .original
            opt.deliveryMode = .highQualityFormat
            opt.isSynchronous = false
            PHImageManager.default().requestImageDataAndOrientation(
                for: asset, options: opt) { [weak self] data, _, _, _ in
                DispatchQueue.main.async {
                    guard let self = self,
                          WBAppearance.bgRevision == revision,
                          WBAppearance.bgAssetId == assetId,
                          let data = data, let image = UIImage(data: data) else { return }
                    self.applyImageContentMode()
                    self.imageView.image = image
                }
            }
        }
    }

    private func setupVideo(item: AVPlayerItem) {
        imageView.image = nil
        let p = AVPlayer(playerItem: item)
        // 有单独声音时画面视频静音，声音走单独那条，自由组合不打架
        p.isMuted = forceMuted || WBAppearance.bgMuted || WBAppearance.hasSeparateAudio
        if !forceMuted && !WBAppearance.bgMuted {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        p.actionAtItemEnd = .none
        if let track = item.asset.tracks(withMediaType: .video).first {
            let size = track.naturalSize.applying(track.preferredTransform)
            videoNaturalSize = CGSize(width: abs(size.width), height: abs(size.height))
        } else {
            videoNaturalSize = .zero
        }
        let layer = AVPlayerLayer(player: p)
        switch WBAppearance.bgContentMode {
        case "fit": layer.videoGravity = .resizeAspect
        case "original": layer.videoGravity = .resize
        default: layer.videoGravity = .resizeAspectFill
        }
        layer.frame = bounds
        self.layer.insertSublayer(layer, at: 0)
        player = p
        playerLayer = layer
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.seekToClipStart()
        }
        timeObserver = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main) { [weak self] t in
            let end = WBAppearance.bgClipEnd
            if end > WBAppearance.bgClipStart, t.seconds >= end {
                self?.seekToClipStart()
            }
        }
        seekToClipStart()
    }

    /// 只换声音时走这里：画面视频不重载、不从头播
    func refreshAudio() {
        player?.isMuted = forceMuted || WBAppearance.bgMuted
            || WBAppearance.hasSeparateAudio
        startSeparateAudioIfNeeded()
    }

    /// 外观页拖变暗滑杆时只改这一层，不重载视频
    func applyDim(_ value: CGFloat) {
        dimView.backgroundColor = UIColor.black.withAlphaComponent(
            WBAppearance.hasBackground ? value : 0)
    }

    private func seekToClipStart() {
        guard let player = player else { return }
        let start = max(0, WBAppearance.bgClipStart)
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            self?.player?.play()
        }
    }

    private func startSeparateAudioIfNeeded() {
        // 换画面不清声音、也不让单独声音从头播：同一条还在播就别动
        if !forceMuted, WBAppearance.hasSeparateAudio, !WBAppearance.bgMuted,
           playingAudioPath == WBAppearance.bgAudioPath,
           audioPlayer?.isPlaying == true { return }
        audioPlayer?.stop()
        audioPlayer = nil
        playingAudioPath = ""
        guard !forceMuted, WBAppearance.hasSeparateAudio, !WBAppearance.bgMuted else { return }
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        audioPlayer = try? AVAudioPlayer(
            contentsOf: URL(fileURLWithPath: WBAppearance.bgAudioPath))
        audioPlayer?.numberOfLoops = -1
        playingAudioPath = WBAppearance.bgAudioPath
        audioPlayer?.play()
    }

    private func stopVideo() {
        if let t = timeObserver { player?.removeTimeObserver(t) }
        timeObserver = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
        player?.pause()
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        player = nil
    }
    deinit { stopVideo() }
}

// MARK: - 外观设置页（一页调完，不再一项一个菜单）
// 老板 2027-01-01 截图嫌三点菜单十来项一长串、每样还要再弹一层，太夸张。
// 改成一个设置页：顶部预览，下面画面 / 声音 / 字体字号三块，
// 所有开关滑杆都在这一页，改完立刻生效、立刻在预览里看见。

final class WBAppearanceSettingsViewController: UIViewController,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate,
    UIDocumentPickerDelegate, UITextFieldDelegate {

    private let previewBg = WBChatBackgroundView(forceMuted: true)
    private let previewOther = UITextView()
    private let previewMine = UITextView()
    private let bgStatus = UILabel()
    private let audioStatus = UILabel()
    private let onlineBgField = UITextField()
    private let onlineAudioField = UITextField()
    private let clipStartField = UITextField()
    private let clipEndField = UITextField()
    private let dimSlider = UISlider()
    private let dimValue = UILabel()
    private let soundSwitch = UISwitch()
    private let sizeSlider = UISlider()
    private let sizeValue = UILabel()
    private var fontButtons: [UIButton] = []
    private let modeControl = UISegmentedControl(items: ["填充铺满", "完整适配", "原始大小"])
    private var pickKind = ""
    private var lastPictureSignature = ""
    private var lastAudioSignature = ""
    private let recentStack = UIStackView()
    private let recentEmpty = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "聊天外观"
        view.backgroundColor = UIColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "完成", style: .done, target: self, action: #selector(doneTapped))

        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.wbPin(to: view)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -24)
        ])

        stack.addArrangedSubview(makePreview())
        stack.addArrangedSubview(makeRecentCard())
        stack.addArrangedSubview(makePictureCard())
        stack.addArrangedSubview(makeSoundCard())
        stack.addArrangedSubview(makeFontCard())

        NotificationCenter.default.addObserver(
            self, selector: #selector(appearanceChanged),
            name: .wbAppearanceChanged, object: nil)
        lastPictureSignature = WBAppearance.bgPictureSignature
        lastAudioSignature = WBAppearance.bgAudioSignature
        WBAppearance.seedRecentIfNeeded()
        refresh()
    }

    @objc private func doneTapped() {
        view.endEditing(true)
        if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true, completion: nil)
        }
    }

    @objc private func appearanceChanged() {
        // 画面/声音分开判断：换画面预览立刻变，换声音不重载画面
        let pic = WBAppearance.bgPictureSignature
        let aud = WBAppearance.bgAudioSignature
        if pic != lastPictureSignature {
            lastPictureSignature = pic
            lastAudioSignature = aud
            previewBg.reload()
        } else {
            if aud != lastAudioSignature {
                lastAudioSignature = aud
                previewBg.refreshAudio()
            }
            previewBg.applyDim(WBAppearance.bgDim)
        }
        refresh()
    }

    // MARK: 顶部预览

    private func makePreview() -> UIView {
        let box = UIView()
        box.layer.cornerRadius = 14
        box.layer.masksToBounds = true
        box.heightAnchor.constraint(equalToConstant: 168).isActive = true
        previewBg.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(previewBg)
        previewBg.wbPin(to: box)

        for (tv, text, mine) in [(previewOther, "熊大：老板，改好了，你看看", false),
                                 (previewMine, "好，就这样", true)] {
            tv.text = text
            tv.isEditable = false
            tv.isSelectable = false
            tv.isScrollEnabled = false
            tv.backgroundColor = mine ? WBColor.bubbleMine
                : UIColor.white.withAlphaComponent(0.92)
            tv.layer.cornerRadius = 12
            tv.textContainerInset = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
            tv.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(tv)
        }
        NSLayoutConstraint.activate([
            previewOther.topAnchor.constraint(equalTo: box.topAnchor, constant: 18),
            previewOther.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            previewOther.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, multiplier: 0.72),
            previewMine.topAnchor.constraint(equalTo: previewOther.bottomAnchor, constant: 16),
            previewMine.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            previewMine.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, multiplier: 0.72)
        ])
        return box
    }

    // MARK: 通用小件

    private func makeCard(_ title: String) -> (UIView, UIStackView) {
        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 14
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        let label = UILabel()
        label.text = title
        label.font = UIFont.boldSystemFont(ofSize: 17)
        stack.addArrangedSubview(label)
        return (card, stack)
    }

    private func makeButton(_ title: String, action: Selector,
                            destructive: Bool = false) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = UIFont.systemFont(ofSize: 15)
        b.setTitleColor(destructive ? WBColor.danger : WBColor.accent, for: .normal)
        b.backgroundColor = UIColor(red: 0.93, green: 0.96, blue: 0.94, alpha: 1)
        b.layer.cornerRadius = 9
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    private func buttonRow(_ buttons: [UIButton]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.spacing = 10
        row.distribution = .fillEqually
        return row
    }

    private func statusLabel(_ label: UILabel) {
        label.font = UIFont.systemFont(ofSize: 14)
        label.textColor = .darkGray
        label.numberOfLines = 0
    }

    private func noteLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: 13)
        label.textColor = .gray
        label.numberOfLines = 0
        return label
    }

    private func linkField(_ field: UITextField, placeholder: String) {
        field.placeholder = placeholder
        field.font = UIFont.systemFont(ofSize: 14)
        field.keyboardType = .URL
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.borderStyle = .roundedRect
        field.delegate = self
        field.heightAnchor.constraint(equalToConstant: 40).isActive = true
    }

    private func linkRow(_ field: UITextField, buttonTitle: String,
                         action: Selector) -> UIStackView {
        let button = makeButton(buttonTitle, action: action)
        button.widthAnchor.constraint(equalToConstant: 76).isActive = true
        let row = UIStackView(arrangedSubviews: [field, button])
        row.axis = .horizontal
        row.spacing = 10
        return row
    }

    // MARK: 最近背景缩略图（预览下面一排，最多 6 个）

    private func makeRecentCard() -> UIView {
        let (card, stack) = makeCard("最近背景（最多 6 个）")
        recentEmpty.text = "还没用过背景，选一个图片/视频或在线链接后会出现在这里。"
        recentEmpty.font = UIFont.systemFont(ofSize: 13)
        recentEmpty.textColor = .gray
        recentEmpty.numberOfLines = 0
        stack.addArrangedSubview(recentEmpty)
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        recentStack.axis = .horizontal
        recentStack.alignment = .center
        recentStack.spacing = 10
        recentStack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(recentStack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 72).isActive = true
        NSLayoutConstraint.activate([
            recentStack.topAnchor.constraint(equalTo: scroll.topAnchor),
            recentStack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            recentStack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            recentStack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            recentStack.heightAnchor.constraint(equalTo: scroll.heightAnchor)
        ])
        stack.addArrangedSubview(scroll)
        stack.addArrangedSubview(noteLabel(
            "点缩略图立刻换回那个背景（只换画面，单独声音保留）。"
            + "新加的排最前，超过 6 个最旧的自动删；在线背景也在这里。"))
        return card
    }

    private func rebuildRecentThumbs() {
        for v in recentStack.arrangedSubviews {
            recentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let list = WBAppearance.recentBgs
        recentEmpty.isHidden = !list.isEmpty
        for (i, entry) in list.enumerated() {
            let b = UIButton(type: .custom)
            b.tag = i
            b.layer.cornerRadius = 10
            b.clipsToBounds = true
            b.backgroundColor = UIColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)
            b.widthAnchor.constraint(equalToConstant: 64).isActive = true
            b.heightAnchor.constraint(equalToConstant: 64).isActive = true
            if !entry.thumbPath.isEmpty,
               let img = UIImage(contentsOfFile: entry.thumbPath) {
                b.setBackgroundImage(img, for: .normal)
                b.contentMode = .scaleAspectFill
            }
            if entry.kind == "video" {
                b.setTitle("▶", for: .normal)
                b.setTitleColor(.white, for: .normal)
                b.titleLabel?.font = UIFont.systemFont(ofSize: 20)
                b.titleLabel?.layer.shadowColor = UIColor.black.cgColor
                b.titleLabel?.layer.shadowOpacity = 0.8
                b.titleLabel?.layer.shadowRadius = 3
                b.titleLabel?.layer.shadowOffset = .zero
            }
            let isCurrent = WBAppearance.hasBackground
                && entry.kind == WBAppearance.bgKind
                && ((!entry.assetId.isEmpty && entry.assetId == WBAppearance.bgAssetId)
                    || (!entry.path.isEmpty && entry.path == WBAppearance.bgPath))
            b.layer.borderWidth = isCurrent ? 3 : 0
            b.layer.borderColor = WBColor.accent.cgColor
            b.addTarget(self, action: #selector(recentTapped(_:)), for: .touchUpInside)
            recentStack.addArrangedSubview(b)
        }
    }

    @objc private func recentTapped(_ sender: UIButton) {
        let list = WBAppearance.recentBgs
        guard list.indices.contains(sender.tag) else { return }
        WBAppearance.applyRecent(list[sender.tag])
        wbToast("背景换好了")
    }

    // MARK: 画面

    private func makePictureCard() -> UIView {
        let (card, stack) = makeCard("画面")
        statusLabel(bgStatus)
        stack.addArrangedSubview(bgStatus)
        modeControl.selectedSegmentIndex = ["fill", "fit", "original"]
            .firstIndex(of: WBAppearance.bgContentMode) ?? 0
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        modeControl.heightAnchor.constraint(equalToConstant: 38).isActive = true
        stack.addArrangedSubview(modeControl)
        stack.addArrangedSubview(noteLabel(
            "填充铺满：铺满全屏，边上裁掉一点；完整适配：整张都看见，上下或左右留边；"
            + "原始大小：不放大不缩小，居中显示。"
            + "相册图片/视频直接调用原文件，不复制不压缩；相册里删了原文件背景就没了。"))
        stack.addArrangedSubview(buttonRow([
            makeButton("相册图片", action: #selector(pickImage)),
            makeButton("相册视频", action: #selector(pickVideo)),
            makeButton("清除背景", action: #selector(clearBg), destructive: true)
        ]))
        linkField(onlineBgField, placeholder: "在线图片/视频链接 https://…")
        stack.addArrangedSubview(linkRow(onlineBgField, buttonTitle: "应用",
                                         action: #selector(applyOnlineBg)))

        let dimTitle = UILabel()
        dimTitle.text = "变暗"
        dimTitle.font = UIFont.systemFont(ofSize: 15)
        dimSlider.minimumValue = 0
        dimSlider.maximumValue = 0.8
        dimSlider.value = Float(WBAppearance.bgDim)
        dimSlider.addTarget(self, action: #selector(dimChanging), for: .valueChanged)
        dimSlider.addTarget(self, action: #selector(dimCommitted),
                            for: [.touchUpInside, .touchUpOutside])
        dimValue.font = UIFont.systemFont(ofSize: 14)
        dimValue.textColor = .darkGray
        dimValue.widthAnchor.constraint(equalToConstant: 44).isActive = true
        dimValue.textAlignment = .right
        let dimRow = UIStackView(arrangedSubviews: [dimTitle, dimSlider, dimValue])
        dimRow.axis = .horizontal
        dimRow.spacing = 10
        dimRow.alignment = .center
        stack.addArrangedSubview(dimRow)
        stack.addArrangedSubview(noteLabel("背景越暗，聊天文字越清楚。拖动时上面预览立刻变。"))

        let clipTitle = UILabel()
        clipTitle.text = "视频片段循环（秒）"
        clipTitle.font = UIFont.systemFont(ofSize: 15)
        stack.addArrangedSubview(clipTitle)
        for (field, placeholder) in [(clipStartField, "开始"), (clipEndField, "结束，0=整段")] {
            field.placeholder = placeholder
            field.font = UIFont.systemFont(ofSize: 14)
            field.keyboardType = .decimalPad
            field.borderStyle = .roundedRect
            field.delegate = self
            field.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }
        clipStartField.text = WBAppearance.bgClipStart > 0
            ? trimSeconds(WBAppearance.bgClipStart) : ""
        clipEndField.text = WBAppearance.bgClipEnd > 0
            ? trimSeconds(WBAppearance.bgClipEnd) : ""
        let toLabel = UILabel()
        toLabel.text = "到"
        toLabel.textAlignment = .center
        toLabel.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let clipRow = UIStackView(arrangedSubviews: [clipStartField, toLabel, clipEndField])
        clipRow.axis = .horizontal
        clipRow.spacing = 8
        stack.addArrangedSubview(clipRow)
        // 等宽约束必须等两个输入框进了界面层级再激活，
        // 没进层级就激活跨控件约束，iOS 直接抛异常闪退
        // （2027-01-01 老板点三点闪退就是这行）。
        clipStartField.widthAnchor.constraint(equalTo: clipEndField.widthAnchor).isActive = true
        stack.addArrangedSubview(buttonRow([
            makeButton("只循环这一段", action: #selector(applyClip)),
            makeButton("整段循环", action: #selector(clearClip))
        ]))
        return card
    }

    private func trimSeconds(_ v: Double) -> String {
        v == v.rounded() ? "\(Int(v))" : "\(v)"
    }

    @objc private func modeChanged() {
        let modes = ["fill", "fit", "original"]
        guard modes.indices.contains(modeControl.selectedSegmentIndex) else { return }
        WBAppearance.bgContentMode = modes[modeControl.selectedSegmentIndex]
    }

    @objc private func pickImage() { pickBackground(kind: "image") }
    @objc private func pickVideo() { pickBackground(kind: "video") }

    private func pickBackground(kind: String) {
        pickKind = kind
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = kind == "video" ? ["public.movie"] : ["public.image"]
        picker.videoQuality = .typeHigh
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    @objc private func clearBg() {
        WBAppearance.clearBackground()
        wbToast("背景清除了")
    }

    @objc private func applyOnlineBg() {
        let text = (onlineBgField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { wbToast("先粘贴在线链接"); return }
        view.endEditing(true)
        bgStatus.text = "正在下载背景…"
        WBAppearance.setOnlineBackground(urlString: text) { [weak self] _, msg in
            self?.refresh()
            self?.wbToast(msg)
        }
    }

    @objc private func dimChanging() {
        previewBg.applyDim(CGFloat(dimSlider.value))
        dimValue.text = "\(Int(dimSlider.value / 0.8 * 100))%"
    }

    @objc private func dimCommitted() {
        WBAppearance.bgDim = CGFloat(dimSlider.value)
    }

    @objc private func applyClip() {
        view.endEditing(true)
        let start = Double(clipStartField.text ?? "") ?? 0
        let end = Double(clipEndField.text ?? "") ?? 0
        if end > 0 && end <= start {
            wbAlert("起止不对", "结束秒数要比开始秒数大，结束填 0 就是整段循环。")
            return
        }
        WBAppearance.bgClipStart = max(0, start)
        WBAppearance.bgClipEnd = max(0, end)
        wbToast(end > 0 ? "背景只循环 \(trimSeconds(start)) 到 \(trimSeconds(end)) 秒"
                        : "背景整段循环")
    }

    @objc private func clearClip() {
        view.endEditing(true)
        clipStartField.text = ""
        clipEndField.text = ""
        WBAppearance.bgClipStart = 0
        WBAppearance.bgClipEnd = 0
        wbToast("背景整段循环")
    }

    // MARK: 声音

    private func makeSoundCard() -> UIView {
        let (card, stack) = makeCard("声音")
        let title = UILabel()
        title.text = "背景声音"
        title.font = UIFont.systemFont(ofSize: 15)
        soundSwitch.isOn = !WBAppearance.bgMuted
        soundSwitch.onTintColor = WBColor.accent
        soundSwitch.addTarget(self, action: #selector(soundToggled), for: .valueChanged)
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let switchRow = UIStackView(arrangedSubviews: [title, spacer, soundSwitch])
        switchRow.axis = .horizontal
        switchRow.alignment = .center
        stack.addArrangedSubview(switchRow)

        statusLabel(audioStatus)
        stack.addArrangedSubview(audioStatus)
        stack.addArrangedSubview(buttonRow([
            makeButton("本地选声音", action: #selector(pickAudio)),
            makeButton("清除单独声音", action: #selector(clearAudio), destructive: true)
        ]))
        linkField(onlineAudioField, placeholder: "在线声音链接 https://…")
        stack.addArrangedSubview(linkRow(onlineAudioField, buttonTitle: "应用",
                                         action: #selector(applyOnlineAudio)))
        stack.addArrangedSubview(noteLabel(
            "画面和声音分开选、自由组合：比如画面放图片，声音放一段视频的声音；"
            + "不选单独声音时，声音跟背景视频走。"))
        return card
    }

    @objc private func soundToggled() {
        WBAppearance.bgMuted = !soundSwitch.isOn
        wbToast(soundSwitch.isOn ? "背景声音开了" : "背景静音了")
    }

    @objc private func pickAudio() {
        let picker = UIDocumentPickerViewController(
            documentTypes: ["public.audio", "public.movie"], in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    @objc private func clearAudio() {
        WBAppearance.clearSeparateAudio()
        wbToast("单独背景声音清除了")
    }

    @objc private func applyOnlineAudio() {
        let text = (onlineAudioField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { wbToast("先粘贴在线声音链接"); return }
        view.endEditing(true)
        audioStatus.text = "正在下载背景声音…"
        WBAppearance.setOnlineAudio(urlString: text) { [weak self] _, msg in
            self?.refresh()
            self?.wbToast(msg)
        }
    }

    // MARK: 字体和字号

    private func makeFontCard() -> UIView {
        let (card, stack) = makeCard("字体和字号")
        var rowButtons: [UIButton] = []
        for (i, choice) in WBAppearance.fontChoices.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(choice.label, for: .normal)
            b.titleLabel?.font = choice.name.isEmpty
                ? UIFont.systemFont(ofSize: 15)
                : (UIFont(name: choice.name, size: 15) ?? UIFont.systemFont(ofSize: 15))
            b.layer.cornerRadius = 9
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.tag = i
            b.addTarget(self, action: #selector(fontTapped(_:)), for: .touchUpInside)
            fontButtons.append(b)
            rowButtons.append(b)
            if rowButtons.count == 4 || i == WBAppearance.fontChoices.count - 1 {
                while rowButtons.count < 4 { rowButtons.append(UIButton()) }
                stack.addArrangedSubview(buttonRow(rowButtons))
                rowButtons = []
            }
        }

        let sizeTitle = UILabel()
        sizeTitle.text = "字号"
        sizeTitle.font = UIFont.systemFont(ofSize: 15)
        sizeSlider.minimumValue = 14
        sizeSlider.maximumValue = 22
        sizeSlider.value = Float(WBAppearance.fontSize)
        sizeSlider.addTarget(self, action: #selector(sizeChanging), for: .valueChanged)
        sizeSlider.addTarget(self, action: #selector(sizeCommitted),
                             for: [.touchUpInside, .touchUpOutside])
        sizeValue.font = UIFont.systemFont(ofSize: 14)
        sizeValue.textColor = .darkGray
        sizeValue.widthAnchor.constraint(equalToConstant: 44).isActive = true
        sizeValue.textAlignment = .right
        let sizeRow = UIStackView(arrangedSubviews: [sizeTitle, sizeSlider, sizeValue])
        sizeRow.axis = .horizontal
        sizeRow.spacing = 10
        sizeRow.alignment = .center
        stack.addArrangedSubview(sizeRow)
        stack.addArrangedSubview(noteLabel("点字体、拖字号，上面预览和聊天里立刻变。"))
        return card
    }

    @objc private func fontTapped(_ sender: UIButton) {
        guard WBAppearance.fontChoices.indices.contains(sender.tag) else { return }
        WBAppearance.fontName = WBAppearance.fontChoices[sender.tag].name
    }

    @objc private func sizeChanging() {
        let size = CGFloat(sizeSlider.value.rounded())
        sizeValue.text = "\(Int(size))号"
        previewOther.font = WBAppearance.font(size: size)
        previewMine.font = WBAppearance.font(size: size)
    }

    @objc private func sizeCommitted() {
        WBAppearance.fontSize = CGFloat(sizeSlider.value.rounded())
    }

    // MARK: 刷新显示

    private func refresh() {
        rebuildRecentThumbs()
        if WBAppearance.hasBackground {
            let kind = WBAppearance.bgKind == "video" ? "视频" : "图片"
            bgStatus.text = "现在：\(kind)背景（\(WBAppearance.bgSource)）"
        } else {
            bgStatus.text = "现在：没设背景"
        }
        if WBAppearance.hasSeparateAudio {
            audioStatus.text = "现在：单独声音（\(WBAppearance.bgAudioSource)），画面静音、播这个声音"
        } else if WBAppearance.bgKind == "video" && WBAppearance.hasBackground {
            audioStatus.text = "现在：没单独选声音，声音跟背景视频走"
        } else {
            audioStatus.text = "现在：没单独选声音"
        }
        soundSwitch.isOn = !WBAppearance.bgMuted
        modeControl.selectedSegmentIndex = ["fill", "fit", "original"]
            .firstIndex(of: WBAppearance.bgContentMode) ?? 0
        if !dimSlider.isTracking {
            dimSlider.value = Float(WBAppearance.bgDim)
            dimValue.text = "\(Int(WBAppearance.bgDim / 0.8 * 100))%"
        }
        if !sizeSlider.isTracking {
            sizeSlider.value = Float(WBAppearance.fontSize)
            sizeValue.text = "\(Int(WBAppearance.fontSize))号"
        }
        previewOther.font = WBAppearance.font(size: WBAppearance.fontSize)
        previewMine.font = WBAppearance.font(size: WBAppearance.fontSize)
        for (i, b) in fontButtons.enumerated() {
            let selected = WBAppearance.fontChoices[i].name == WBAppearance.fontName
            b.backgroundColor = selected ? WBColor.accent
                : UIColor(red: 0.93, green: 0.96, blue: 0.94, alpha: 1)
            b.setTitleColor(selected ? .white : WBColor.accent, for: .normal)
        }
    }

    // MARK: 选文件回调

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        let kind = pickKind
        pickKind = ""
        if let asset = info[.phAsset] as? PHAsset {
            // 直调相册原文件，不复制不压缩，立刻换（只换画面，声音保留）
            WBAppearance.setPhotoBackground(asset: asset, kind: kind)
            refresh()
            wbToast(kind == "video" ? "视频背景设好了（相册原文件）" : "图片背景设好了（相册原文件）")
        } else if kind == "video", let url = info[.mediaURL] as? URL {
            bgStatus.text = "正在设视频背景…"
            WBAppearance.setLocalBackground(from: url, kind: "video") { [weak self] ok in
                self?.refresh()
                self?.wbToast(ok ? "视频背景设好了" : "视频背景没设成，换一个试试")
            }
        } else if let image = info[.originalImage] as? UIImage {
            WBAppearance.setLocalImage(image) { [weak self] ok in
                self?.refresh()
                self?.wbToast(ok ? "图片背景设好了" : "图片背景没设成")
            }
        } else {
            wbToast("没选到，背景没改")
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        pickKind = ""
        picker.dismiss(animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        audioStatus.text = "正在设背景声音…"
        WBAppearance.setLocalAudio(from: url) { [weak self] ok in
            self?.refresh()
            self?.wbToast(ok ? "背景声音设好了，和画面分开播" : "背景声音没设成，换一个文件试试")
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
