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

/// 导航栏标题：大标题下面一行小字（如群聊下面「12位成员」那种样式）
func wbTitleView(title: String, subtitle: String) -> UIView {
    let titleLabel = UILabel()
    titleLabel.text = title
    titleLabel.font = UIFont.boldSystemFont(ofSize: 17)
    titleLabel.textAlignment = .center
    let subLabel = UILabel()
    subLabel.text = subtitle
    subLabel.font = UIFont.systemFont(ofSize: 11)
    subLabel.textColor = .gray
    subLabel.textAlignment = .center
    let stack = UIStackView(arrangedSubviews: [titleLabel, subLabel])
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = 0
    return stack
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

    struct PageInfo {
        var direct: String? = nil
        var title: String = ""
        var cover: String = ""
        var durationSec: Double? = nil
    }
    private static var infoCache: [String: PageInfo] = [:]

    static func resolve(pageURL: String, completion: @escaping (String?) -> Void) {
        resolveInfo(pageURL: pageURL) { completion($0.direct) }
    }

    /// 实时嵌入拉取：库里只存原站页面地址（xhamster 等），每次点播
    /// 手机现抓页面拿新直链+封面+片名+时长。直链带过期/IP绑定，
    /// 绝不存进库；页面地址不变，片子一直在库里能播。
    static func resolveInfo(pageURL: String,
                            completion: @escaping (PageInfo) -> Void) {
        fetchPage(pageURL) { info in
            if info.direct != nil {
                infoCache[pageURL] = info
                completion(info); return
            }
            // 页面没抓到直链：xhamster 再试它家 embed 嵌入页
            if let embed = embedURL(for: pageURL), embed != pageURL {
                fetchPage(embed) { info2 in
                    var merged = info2
                    if merged.title.isEmpty { merged.title = info.title }
                    if merged.cover.isEmpty { merged.cover = info.cover }
                    if merged.durationSec == nil {
                        merged.durationSec = info.durationSec
                    }
                    if merged.direct != nil { infoCache[pageURL] = merged }
                    completion(merged)
                }
            } else {
                completion(info)
            }
        }
    }

    static func cachedInfo(pageURL: String) -> PageInfo? {
        infoCache[pageURL]
    }

    /// xhamster 页面地址 -> embed 嵌入地址（尾巴那串 id）
    static func embedURL(for pageURL: String) -> String? {
        guard let u = URL(string: pageURL),
              let host = u.host?.lowercased(), host.contains("xhamster")
        else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        if parts.first == "embed" { return pageURL }
        guard let last = parts.last else { return nil }
        let id = last.split(separator: "-").last.map(String.init) ?? last
        guard id.count >= 4,
              id.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return "https://xhamster.com/embed/\(id)"
    }

    private static func fetchPage(_ pageURL: String,
                                  completion: @escaping (PageInfo) -> Void) {
        guard let url = URL(string: pageURL) else {
            completion(PageInfo()); return
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        // 桌面版 UA 才能拿到带直链的完整页面，手机版只有年龄墙
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("https://xhamster.com/", forHTTPHeaderField: "Referer")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var info = PageInfo()
            if let data = data, let html = String(data: data, encoding: .utf8) {
                info.direct = extract(from: html)
                info.title = metaContent(html, keys: ["og:title", "twitter:title"])
                info.cover = metaContent(html, keys: ["og:image", "twitter:image"])
                let dur = metaContent(html, keys: ["og:video:duration",
                                                   "video:duration", "duration"])
                info.durationSec = Double(dur)
            }
            DispatchQueue.main.async { completion(info) }
        }.resume()
    }

    static func metaContent(_ html: String, keys: [String]) -> String {
        for key in keys {
            for pattern in [
                "<meta[^>]+(?:property|name)=[\"']\(key)[\"'][^>]+content=[\"']([^\"']+)[\"']",
                "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+(?:property|name)=[\"']\(key)[\"']",
            ] {
                if let re = try? NSRegularExpression(
                    pattern: pattern, options: [.caseInsensitive]),
                   let m = re.firstMatch(
                    in: html, range: NSRange(location: 0, length: (html as NSString).length)),
                   m.numberOfRanges > 1 {
                    let v = (html as NSString).substring(with: m.range(at: 1))
                        .replacingOccurrences(of: "&amp;", with: "&")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !v.isEmpty { return v }
                }
            }
        }
        return ""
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
        if !bgAudioPath.isEmpty { try? FileManager.default.removeItem(atPath: bgAudioPath) }
        bgAudioPath = ""; bgAudioSource = ""; notify()
    }
    static func setLocalAudio(from url: URL, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dest = dir.appendingPathComponent("chat-background-audio.\(ext)")
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
                DispatchQueue.main.async {
                    bgAudioPath = dest.path; bgAudioSource = "本地文件"
                    bgMuted = false; notify(); completion(true)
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
            let dest = dir.appendingPathComponent("chat-background-audio.\(ext)")
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: tmp, to: dest)
                DispatchQueue.main.async {
                    bgAudioPath = dest.path; bgAudioSource = urlString
                    bgMuted = false; notify()
                    completion(true, "背景声音设好了，和画面分开播")
                }
            } catch { DispatchQueue.main.async { completion(false, "存声音失败") } }
        }.resume()
    }
    /// 背景版本号：每次换背景加一，签名带上它，同类型换同类型也立刻刷新
    static var bgVersion: Int {
        get { d.integer(forKey: "wb.bgVersion") }
        set { d.set(newValue, forKey: "wb.bgVersion") }
    }
    // 相册直调不压缩：本地背景只记相册原文件标识，每次直接向相册要原文件，
    // 不复制进 App、不导出压缩。相册里删了原文件，背景就没了，要重选。
    static let albumPrefix = "phasset://"
    static func isAlbumPath(_ path: String) -> Bool { path.hasPrefix(albumPrefix) }
    static func albumAsset(path: String) -> PHAsset? {
        guard isAlbumPath(path) else { return nil }
        let id = String(path.dropFirst(albumPrefix.count))
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }
    static func bgPathExists(_ path: String) -> Bool {
        if path == aerialPath { return true }
        if path.count == 6, path.allSatisfy({ $0.isHexDigit }) { return true }
        return isAlbumPath(path) ? albumAsset(path: path) != nil
                                 : FileManager.default.fileExists(atPath: path)
    }
    /// 航拍轮播背景的标记路径（画面走 WBAerial 清单，不存本地文件）
    static let aerialPath = "aerial://apple-tv"
    static func setAerialBackground() {
        bgKind = "aerial"; bgPath = aerialPath; bgSource = "Apple TV 航拍轮播"
        bgVersion += 1; addRecent(kind: "aerial", path: aerialPath, source: bgSource)
        WBAerial.fetchPlaylistIfNeeded()
        notify()
    }
    /// 纯色背景：bgPath 存 6 位十六进制颜色
    static func setColorBackground(hex: String, name: String) {
        bgKind = "color"; bgPath = hex; bgSource = name
        bgVersion += 1; addRecent(kind: "color", path: hex, source: name); notify()
    }
    static func colorFromHex(_ hex: String) -> UIColor {
        var v: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&v)
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    static func setAlbumBackground(identifier: String, kind: String) {
        let path = albumPrefix + identifier
        bgKind = kind; bgPath = path; bgSource = "相册原文件（不压缩）"
        bgVersion += 1; addRecent(kind: kind, path: path, source: bgSource); notify()
    }
    // MARK: 最近背景（最多 6 个缩略图，在线的也进，超了删最旧）
    struct RecentBg: Codable {
        var kind: String; var path: String; var source: String; var thumbPath: String
    }
    static var recentBgs: [RecentBg] {
        get {
            guard let data = d.data(forKey: "wb.recentBgs"),
                  let list = try? JSONDecoder().decode([RecentBg].self, from: data)
            else { return [] }
            // 原文件删了也留着，缩略图变灰提示重选，长按可删
            return list
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                d.set(data, forKey: "wb.recentBgs")
            }
        }
    }
    private static func makeThumb(kind: String, path: String) -> String {
        var image: UIImage?
        if kind == "aerial" || kind == "color" {
            // 航拍/纯色没有本地文件，画一张代表图当缩略图
            let size = CGSize(width: 240, height: 144)
            image = UIGraphicsImageRenderer(size: size).image { ctx in
                if kind == "color" {
                    colorFromHex(path).setFill()
                    ctx.fill(CGRect(origin: .zero, size: size))
                } else {
                    let colors = [UIColor(red: 0.10, green: 0.35, blue: 0.65, alpha: 1).cgColor,
                                  UIColor(red: 0.20, green: 0.65, blue: 0.75, alpha: 1).cgColor]
                    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                             colors: colors as CFArray, locations: [0, 1]) {
                        ctx.cgContext.drawLinearGradient(
                            grad, start: .zero,
                            end: CGPoint(x: size.width, y: size.height), options: [])
                    }
                    let text = "航拍" as NSString
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.boldSystemFont(ofSize: 44),
                        .foregroundColor: UIColor.white]
                    let ts = text.size(withAttributes: attrs)
                    text.draw(at: CGPoint(x: (size.width - ts.width) / 2,
                                          y: (size.height - ts.height) / 2),
                              withAttributes: attrs)
                }
            }
        } else
        if let asset = albumAsset(path: path) {
            let opt = PHImageRequestOptions()
            opt.isSynchronous = true
            opt.deliveryMode = .highQualityFormat
            opt.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 240, height: 240),
                contentMode: .aspectFill, options: opt) { img, _ in image = img }
        } else
        if kind == "video" {
            let gen = AVAssetImageGenerator(asset: AVAsset(url: URL(fileURLWithPath: path)))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 240)
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600),
                                             actualTime: nil) {
                image = UIImage(cgImage: cg)
            }
        } else {
            image = UIImage(contentsOfFile: path)
        }
        guard let img = image, let data = img.jpegData(compressionQuality: 0.7) else { return "" }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dest = dir.appendingPathComponent("chat-bg-thumb-\(UUID().uuidString).jpg")
        do { try data.write(to: dest); return dest.path } catch { return "" }
    }
    /// 新背景进最近列表最前，超过 6 个删最旧文件和缩略图
    static func addRecent(kind: String, path: String, source: String) {
        var list = recentBgs.filter { $0.path != path }
        list.insert(RecentBg(kind: kind, path: path, source: source,
                             thumbPath: makeThumb(kind: kind, path: path)), at: 0)
        while list.count > 6 {
            let old = list.removeLast()
            if old.path != bgPath, !isAlbumPath(old.path),
               old.kind != "aerial", old.kind != "color" {
                try? FileManager.default.removeItem(atPath: old.path)
            }
            if !old.thumbPath.isEmpty { try? FileManager.default.removeItem(atPath: old.thumbPath) }
        }
        recentBgs = list
    }
    static func applyRecent(_ entry: RecentBg) {
        guard bgPathExists(entry.path) else { return }
        bgKind = entry.kind; bgPath = entry.path; bgSource = entry.source
        bgVersion += 1
        var list = recentBgs.filter { $0.path != entry.path }
        list.insert(entry, at: 0)
        recentBgs = list
        notify()
    }
    /// 长按缩略图删这一格：删缩略图和缓存文件，相册原文件不删；
    /// 删的正是当前背景且原文件已没了，就把当前背景清掉
    static func removeRecent(_ entry: RecentBg) {
        recentBgs = recentBgs.filter { $0.path != entry.path }
        if !entry.thumbPath.isEmpty {
            try? FileManager.default.removeItem(atPath: entry.thumbPath)
        }
        if entry.path == bgPath {
            if !bgPathExists(entry.path) {
                bgKind = ""; bgPath = ""; bgSource = ""; bgVersion += 1
            }
        } else if !isAlbumPath(entry.path),
                  entry.kind != "aerial", entry.kind != "color" {
            try? FileManager.default.removeItem(atPath: entry.path)
        }
        notify()
    }
    static func clearAllRecent() {
        for entry in recentBgs {
            if !entry.thumbPath.isEmpty {
                try? FileManager.default.removeItem(atPath: entry.thumbPath)
            }
            if entry.path != bgPath, !isAlbumPath(entry.path),
               entry.kind != "aerial", entry.kind != "color" {
                try? FileManager.default.removeItem(atPath: entry.path)
            }
        }
        recentBgs = []
        notify()
    }
    static func seedRecentIfNeeded() {
        guard recentBgs.isEmpty, hasBackground else { return }
        addRecent(kind: bgKind, path: bgPath, source: bgSource)
    }
    static var hasBackground: Bool {
        !bgKind.isEmpty && !bgPath.isEmpty && bgPathExists(bgPath)
    }
    static func notify() {
        NotificationCenter.default.post(name: .wbAppearanceChanged, object: nil)
    }
    static func clearBackground() {
        // 只清当前背景，最近 6 个留着可点回
        if !bgPath.isEmpty, !isAlbumPath(bgPath),
           bgKind != "aerial", bgKind != "color",
           !recentBgs.contains(where: { $0.path == bgPath }) {
            try? FileManager.default.removeItem(atPath: bgPath)
        }
        bgKind = ""; bgPath = ""; bgSource = ""; bgVersion += 1; notify()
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
                    bgKind = kind; bgPath = dest.path; bgSource = "本地文件"
                    bgVersion += 1; addRecent(kind: kind, path: dest.path, source: bgSource)
                    notify(); completion(true)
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
            bgKind = "image"; bgPath = dest.path; bgSource = "本地图片"
            bgVersion += 1; addRecent(kind: "image", path: dest.path, source: bgSource); notify()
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
                    bgKind = kind; bgPath = dest.path; bgSource = urlString
                    bgVersion += 1; addRecent(kind: kind, path: dest.path, source: urlString); notify()
                    completion(true, kind == "video" ? "在线视频背景设好了" : "在线图片背景设好了")
                }
            } catch {
                DispatchQueue.main.async { completion(false, "存背景失败") }
            }
        }.resume()
    }
}

/// 全局共用背景播放器（老板 2027-01-01 定：背景全局一份共用，只播当前页）。
/// 以前群聊、私聊、预览各有一个播放器，进私聊时群聊那份还在播，
/// 画面声音叠一起。现在全 App 只有这一份：视频一个 AVPlayer、
/// 单独声音一个 AVAudioPlayer、航拍一个共用播放器。
/// 每个页面只挂一层画面（AVPlayerLayer）。
/// 2027-01-01 老板改规矩：点搜索不打断背景、切设置/私聊返回声音
/// 不能断一下。所以页面切换一律不停播，App 在前台背景就一直播，
/// 只有退到后台/锁屏才停（系统也会停视频），回来接着播。
final class WBSharedBackground {
    static let shared = WBSharedBackground()
    let videoPlayer = AVPlayer()
    private(set) var videoNaturalSize: CGSize = .zero
    private var audioPlayer: AVAudioPlayer?
    private var endObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private var loadedSignature = ""
    private var loadedAudioPath = ""
    private var loadGeneration = 0
    private var itemStatusObservation: NSKeyValueObservation?
    private var suspensionCount = 0
    var isSuspended: Bool { suspensionCount > 0 }
    /// 当前有几个页面在看背景（当前页出现 +1，离开 -1），0 就全停
    private(set) var activeCount = 0

    private init() {
        videoPlayer.actionAtItemEnd = .none
        // 网络/相册原文件都让系统等到不容易卡再播；关掉这个等待时
        // 缓冲一空 rate 会掉到 0，画面停住、声音也停，看着像全卡死。
        videoPlayer.automaticallyWaitsToMinimizeStalling = true
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(resumePlayback),
                       name: UIApplication.willEnterForegroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(resumePlayback),
                       name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(resumePlayback),
                       name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        nc.addObserver(self, selector: #selector(audioInterrupted(_:)),
                       name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(enteredBackground),
                       name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(appearanceChanged),
                       name: .wbAppearanceChanged, object: nil)
    }

    @objc private func enteredBackground() {
        audioSessionReady = false
        refreshPlayback()
        WBAerialPlayer.shared.refreshPlayback()
    }

    @objc private func audioInterrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        resumePlayback()
    }

    @objc private func appearanceChanged() {
        reloadIfNeeded()
    }

    func setActive(_ active: Bool) {
        activeCount = max(0, activeCount + (active ? 1 : -1))
        if active { reloadIfNeeded() }
        refreshPlayback()
        WBAerialPlayer.shared.refreshPlayback()
    }

    /// 打开全屏视频时暂停背景画面和单独音乐，避免两个视频解码器
    /// 加一段音乐同时抢资源；关掉全屏视频再恢复背景。
    func suspendForMediaViewer() {
        suspensionCount += 1
        refreshPlayback()
        WBAerialPlayer.shared.refreshPlayback()
    }

    func resumeAfterMediaViewer() {
        suspensionCount = max(0, suspensionCount - 1)
        refreshPlayback()
        WBAerialPlayer.shared.refreshPlayback()
    }

    private func signature() -> String {
        [WBAppearance.bgKind, WBAppearance.bgPath, "\(WBAppearance.bgVersion)",
         "\(WBAppearance.bgMuted)", "\(WBAppearance.bgClipStart)",
         "\(WBAppearance.bgClipEnd)", WBAppearance.bgAudioPath].joined(separator: "|")
    }

    /// 背景设置变了才重载，页面来回切不重载、接着播
    func reloadIfNeeded() {
        let sig = signature()
        guard sig != loadedSignature else { refreshPlayback(); return }
        loadedSignature = sig
        loadGeneration += 1
        let generation = loadGeneration
        // 单独声音（全局一份）
        if loadedAudioPath != WBAppearance.bgAudioPath {
            loadedAudioPath = WBAppearance.bgAudioPath
            audioPlayer?.stop()
            audioPlayer = nil
            if WBAppearance.hasSeparateAudio {
                audioPlayer = try? AVAudioPlayer(
                    contentsOf: URL(fileURLWithPath: WBAppearance.bgAudioPath))
                audioPlayer?.numberOfLoops = -1
            }
        }
        // 视频画面（本地/在线/相册原文件；航拍走 WBAerialPlayer 那一份）
        stopVideoItem()
        if WBAppearance.bgKind == "video", WBAppearance.hasBackground {
            if let asset = WBAppearance.albumAsset(path: WBAppearance.bgPath) {
                let opt = PHVideoRequestOptions()
                opt.version = .original
                opt.deliveryMode = .highQualityFormat
                opt.isNetworkAccessAllowed = true
                PHImageManager.default().requestAVAsset(forVideo: asset, options: opt) {
                    [weak self] avAsset, _, _ in
                    DispatchQueue.main.async {
                        guard let self = self, self.loadGeneration == generation,
                              let avAsset = avAsset else { return }
                        self.setupVideoItem(asset: avAsset)
                    }
                }
            } else {
                setupVideoItem(asset: AVAsset(
                    url: URL(fileURLWithPath: WBAppearance.bgPath)))
            }
        }
        refreshPlayback()
    }

    private func setupVideoItem(asset: AVAsset) {
        stopVideoItem()
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 5
        videoPlayer.replaceCurrentItem(with: item)
        // tracks 是同步加载，相册原文件/大文件在主线程读会把界面卡住。
        // 尺寸等异步加载完再填，画面先按铺满显示。
        asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self] in
            DispatchQueue.main.async {
                guard let self = self,
                      self.videoPlayer.currentItem === item else { return }
                if let track = asset.tracks(withMediaType: .video).first {
                    let size = track.naturalSize.applying(track.preferredTransform)
                    self.videoNaturalSize = CGSize(
                        width: abs(size.width), height: abs(size.height))
                } else {
                    self.videoNaturalSize = .zero
                }
                NotificationCenter.default.post(name: .wbAerialChanged, object: nil)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) {
            [weak self] _ in self?.seekToClipStart()
        }
        itemStatusObservation = item.observe(\.status, options: [.new]) {
            [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self,
                      self.videoPlayer.currentItem === item else { return }
                if item.status == .readyToPlay {
                    if WBAppearance.bgClipStart > 0.5 {
                        self.seekToClipStart()
                    } else {
                        self.refreshPlayback()
                    }
                } else if item.status == .failed {
                    // 背景视频失败只停画面，不拖住音乐和聊天界面。
                    self.videoPlayer.pause()
                }
            }
        }
        // 没设片段结束点就不用每 0.25 秒在主线程查一次。
        if WBAppearance.bgClipEnd > WBAppearance.bgClipStart {
            timeObserver = videoPlayer.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                queue: .main) { [weak self] t in
                let end = WBAppearance.bgClipEnd
                if end > WBAppearance.bgClipStart, t.seconds >= end {
                    self?.seekToClipStart()
                }
            }
        }
        NotificationCenter.default.post(name: .wbAerialChanged, object: nil)
        // 不在 item 还没 ready 时 seek 到 0：这种 seek 可能一直挂着，
        // 画面停在第一帧、单独音乐先响，过一会儿又黑。ready 后再处理。
        refreshPlayback()
    }

    private func stopVideoItem() {
        if let t = timeObserver { videoPlayer.removeTimeObserver(t) }
        timeObserver = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        seekingToClipStart = false
        videoPlayer.pause()
        videoPlayer.replaceCurrentItem(with: nil)
        videoNaturalSize = .zero
    }

    private var seekingToClipStart = false
    private func seekToClipStart() {
        // 精确跳帧（容差 0）在慢文件/相册原文件上很慢，周期观察者
        // 每 0.25 秒又叠一个 seek，叠多了界面卡死、画面变黑
        // （老板 2027-01-02）。容差放宽 + 同一时间只跳一次。
        guard !seekingToClipStart,
              videoPlayer.currentItem?.status == .readyToPlay else { return }
        let start = max(0, WBAppearance.bgClipStart)
        // 已经在开头附近就别 seek，免得无意义跳帧把画面冻住。
        if start <= 0.5, videoPlayer.currentTime().seconds <= 1 {
            refreshPlayback()
            return
        }
        seekingToClipStart = true
        let tol = CMTime(seconds: 0.5, preferredTimescale: 600)
        videoPlayer.seek(to: CMTime(seconds: start, preferredTimescale: 600),
                         toleranceBefore: tol, toleranceAfter: tol) {
            [weak self] _ in
            self?.seekingToClipStart = false
            self?.refreshPlayback()
        }
        // seek 回调迟迟不来也不能永久锁住循环；3 秒后解锁并恢复播放。
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, self.seekingToClipStart else { return }
            self.seekingToClipStart = false
            self.videoPlayer.currentItem?.cancelPendingSeeks()
            self.refreshPlayback()
        }
    }

    /// 只播当前：有页面在看才播，没人看全停（视频、航拍、单独声音都停）
    @objc func resumePlayback() {
        refreshPlayback()
        WBAerialPlayer.shared.refreshPlayback()
    }

    private var audioSessionReady = false
    func refreshPlayback() {
        // 页面切换不停播（搜索/设置/私聊来回切声音不断），
        // 只有 App 退到后台才停
        let shouldPlay = UIApplication.shared.applicationState != .background
            && !isSuspended
        videoPlayer.isMuted = WBAppearance.bgMuted || WBAppearance.hasSeparateAudio
        if shouldPlay, !WBAppearance.bgMuted,
           WBAppearance.hasBackground || WBAppearance.hasSeparateAudio,
           !audioSessionReady {
            // 音频会话只设一次，反复 setActive 会让声音断一下
            try? AVAudioSession.sharedInstance().setCategory(
                .playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            audioSessionReady = true
        }
        if shouldPlay, WBAppearance.bgKind == "video",
           videoPlayer.currentItem != nil {
            if videoPlayer.rate == 0 { videoPlayer.play() }
        } else {
            videoPlayer.pause()
        }
        if shouldPlay, WBAppearance.hasSeparateAudio, !WBAppearance.bgMuted {
            if audioPlayer?.isPlaying == false { audioPlayer?.play() }
        } else {
            audioPlayer?.pause()
        }
    }
}

/// 聊天背景层：只挂画面，不自己播。图片铺满；视频/航拍挂全局共用播放器的
/// 一层画面；纯色铺底色。不挡消息（不吃点击）。
final class WBChatBackgroundView: UIView {
    private let imageView = UIImageView()
    private let dimView = UIView()
    private var playerLayer: AVPlayerLayer?
    private var reloadGeneration = 0
    /// 航拍状态小字（仅 WiFi 没连 / 没网时显示，播起来就藏）
    private let aerialStatusLabel = UILabel()
    private var usingAerialPlayer = false
    private var isActivePage = false
    /// 非当前页先记着要挂哪种画面，变成当前页再挂。
    /// 同一个 AVPlayer 同时挂多层 AVPlayerLayer（群聊+搜索+预览）
    /// iOS 不支持，会黑屏/卡界面，只让当前页挂一层。
    private var pendingAerial: Bool?
    /// 外观设置页预览也用同一份全局背景，声音只出一份，不叠加
    init(frame: CGRect = .zero, forceMuted: Bool = false) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = WBColor.chatBackground
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)
        dimView.backgroundColor = UIColor.black.withAlphaComponent(WBAppearance.bgDim)
        addSubview(dimView)
        aerialStatusLabel.font = UIFont.systemFont(ofSize: 13)
        aerialStatusLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        aerialStatusLabel.textAlignment = .center
        aerialStatusLabel.numberOfLines = 0
        aerialStatusLabel.isHidden = true
        addSubview(aerialStatusLabel)
        NotificationCenter.default.addObserver(
            self, selector: #selector(aerialChanged),
            name: .wbAerialChanged, object: nil)
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 当前页出现/离开时由页面调用：只播当前页，离开就停，回来接着播
    func setActive(_ active: Bool) {
        guard active != isActivePage else { return }
        isActivePage = active
        if active {
            if let aerial = pendingAerial, playerLayer == nil {
                pendingAerial = nil
                attachPlayerLayer(
                    player: aerial ? WBAerialPlayer.shared.player
                                   : WBSharedBackground.shared.videoPlayer,
                    aerial: aerial)
            } else if usingAerialPlayer {
                WBAerialPlayer.shared.registerLayer()
            }
        } else if playerLayer != nil {
            pendingAerial = usingAerialPlayer
            detachPlayerLayer()
        }
        WBSharedBackground.shared.setActive(active)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        dimView.frame = bounds
        aerialStatusLabel.frame = CGRect(x: 24, y: bounds.height / 2 - 30,
                                         width: max(0, bounds.width - 48), height: 60)
        let natural = usingAerialPlayer
            ? CGSize(width: 1920, height: 1080)
            : WBSharedBackground.shared.videoNaturalSize
        if WBAppearance.bgContentMode == "original", natural.width > 0 {
            playerLayer?.frame = CGRect(
                x: (bounds.width - natural.width) / 2,
                y: (bounds.height - natural.height) / 2,
                width: natural.width, height: natural.height)
        } else {
            playerLayer?.frame = bounds
        }
    }

    @objc private func aerialChanged() {
        updateAerialStatus()
        setNeedsLayout()
        if WBAppearance.bgKind == "aerial" {
            WBAerialPlayer.shared.refreshPlayback()
        }
    }

    private func updateAerialStatus() {
        guard WBAppearance.bgKind == "aerial" else {
            aerialStatusLabel.isHidden = true
            return
        }
        let text = WBAerial.statusText
        aerialStatusLabel.text = text
        aerialStatusLabel.isHidden = text.isEmpty
        bringSubviewToFront(aerialStatusLabel)
    }

    func reload() {
        pendingAerial = nil
        detachPlayerLayer()
        WBSharedBackground.shared.reloadIfNeeded()
        dimView.backgroundColor = UIColor.black.withAlphaComponent(
            WBAppearance.hasBackground ? WBAppearance.bgDim : 0)
        reloadGeneration += 1
        let generation = reloadGeneration
        guard WBAppearance.hasBackground else {
            imageView.image = nil
            backgroundColor = WBColor.chatBackground
            updateAerialStatus()
            return
        }
        if WBAppearance.bgKind == "color" {
            imageView.image = nil
            backgroundColor = WBAppearance.colorFromHex(WBAppearance.bgPath)
            dimView.backgroundColor = UIColor.black.withAlphaComponent(WBAppearance.bgDim)
            updateAerialStatus()
            setNeedsLayout()
            bringSubviewToFront(dimView)
            return
        }
        backgroundColor = .black
        if WBAppearance.bgKind == "aerial" {
            imageView.image = nil
            attachPlayerLayer(player: WBAerialPlayer.shared.player, aerial: true)
        } else if WBAppearance.bgKind == "video" {
            imageView.image = nil
            attachPlayerLayer(player: WBSharedBackground.shared.videoPlayer, aerial: false)
        } else {
            switch WBAppearance.bgContentMode {
            case "fit": imageView.contentMode = .scaleAspectFit
            case "original": imageView.contentMode = .center
            default: imageView.contentMode = .scaleAspectFill
            }
            if let asset = WBAppearance.albumAsset(path: WBAppearance.bgPath) {
                let opt = PHImageRequestOptions()
                opt.version = .original
                opt.deliveryMode = .highQualityFormat
                opt.isNetworkAccessAllowed = true
                PHImageManager.default().requestImage(
                    for: asset, targetSize: PHImageManagerMaximumSize,
                    contentMode: .aspectFill, options: opt) { [weak self] img, info in
                    DispatchQueue.main.async {
                        guard let self = self, self.reloadGeneration == generation,
                              let img = img,
                              (info?[PHImageResultIsDegradedKey] as? Bool) != true
                        else { return }
                        self.imageView.image = img
                    }
                }
            } else {
                imageView.image = UIImage(contentsOfFile: WBAppearance.bgPath)
            }
        }
        setNeedsLayout()
        bringSubviewToFront(dimView)
        updateAerialStatus()
    }

    private func attachPlayerLayer(player: AVPlayer, aerial: Bool) {
        if aerial { WBAerial.startMonitorIfNeeded() }
        guard isActivePage else { pendingAerial = aerial; return }
        let layer = AVPlayerLayer(player: player)
        switch WBAppearance.bgContentMode {
        case "fit": layer.videoGravity = .resizeAspect
        case "original": layer.videoGravity = .resize
        default: layer.videoGravity = .resizeAspectFill
        }
        layer.frame = bounds
        self.layer.insertSublayer(layer, at: 0)
        playerLayer = layer
        usingAerialPlayer = aerial
        if aerial, isActivePage {
            WBAerialPlayer.shared.registerLayer()
        }
        if aerial {
            WBAerialPlayer.shared.loadCurrent()
            WBAerialPlayer.shared.refreshPlayback()
        }
        setNeedsLayout()
        bringSubviewToFront(dimView)
        updateAerialStatus()
    }

    private func detachPlayerLayer() {
        if usingAerialPlayer {
            WBAerialPlayer.shared.unregisterLayer()
        }
        usingAerialPlayer = false
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
    }

    /// 外观页拖变暗滑杆时只改这一层，不重载视频
    func applyDim(_ value: CGFloat) {
        dimView.backgroundColor = UIColor.black.withAlphaComponent(
            WBAppearance.hasBackground ? value : 0)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if isActivePage {
            WBSharedBackground.shared.setActive(false)
        }
        detachPlayerLayer()
    }
}
