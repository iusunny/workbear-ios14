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
    static var hasBackground: Bool {
        !bgKind.isEmpty && !bgPath.isEmpty
            && FileManager.default.fileExists(atPath: bgPath)
    }
    static func notify() {
        NotificationCenter.default.post(name: .wbAppearanceChanged, object: nil)
    }
    static func clearBackground() {
        if !bgPath.isEmpty { try? FileManager.default.removeItem(atPath: bgPath) }
        bgKind = ""; bgPath = ""; bgSource = ""; notify()
    }
    private static func bgFileURL(ext: String) -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("chat-background.\(ext)")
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
                    bgKind = kind; bgPath = dest.path; bgSource = "本地文件"; notify()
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
            bgKind = "image"; bgPath = dest.path; bgSource = "本地图片"; notify()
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
                    bgKind = kind; bgPath = dest.path; bgSource = urlString; notify()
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

    override init(frame: CGRect) {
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
        playerLayer?.frame = bounds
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
        if WBAppearance.bgKind == "video" {
            imageView.image = nil
            let item = AVPlayerItem(url: URL(fileURLWithPath: WBAppearance.bgPath))
            let p = AVPlayer(playerItem: item)
            // 有单独声音时画面视频静音，声音走单独那条，自由组合不打架
            p.isMuted = WBAppearance.bgMuted || WBAppearance.hasSeparateAudio
            if !WBAppearance.bgMuted {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
            }
            p.actionAtItemEnd = .none
            let layer = AVPlayerLayer(player: p)
            layer.videoGravity = .resizeAspectFill
            layer.frame = bounds
            self.layer.insertSublayer(layer, at: 0)
            player = p
            playerLayer = layer
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                self?.seekToClipStart()
            }
            // 片段循环：播到选的结束秒就跳回开始秒
            timeObserver = p.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                queue: .main) { [weak self] t in
                let end = WBAppearance.bgClipEnd
                if end > WBAppearance.bgClipStart, t.seconds >= end {
                    self?.seekToClipStart()
                }
            }
            seekToClipStart()
        } else {
            imageView.image = UIImage(contentsOfFile: WBAppearance.bgPath)
        }
        bringSubviewToFront(dimView)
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
        audioPlayer?.stop()
        audioPlayer = nil
        guard WBAppearance.hasSeparateAudio, !WBAppearance.bgMuted else { return }
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        audioPlayer = try? AVAudioPlayer(
            contentsOf: URL(fileURLWithPath: WBAppearance.bgAudioPath))
        audioPlayer?.numberOfLoops = -1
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
