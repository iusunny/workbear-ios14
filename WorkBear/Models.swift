import Foundation

// 服务器返回的 id 可能是数字也可能是字符串，统一转成 String 用
private func flexString(_ c: KeyedDecodingContainer<FlexKey>, _ key: String) -> String? {
    let k = FlexKey(stringValue: key)!
    if let s = try? c.decode(String.self, forKey: k) { return s }
    if let i = try? c.decode(Int64.self, forKey: k) { return String(i) }
    if let d = try? c.decode(Double.self, forKey: k) { return String(Int64(d)) }
    return nil
}

private func flexDouble(_ c: KeyedDecodingContainer<FlexKey>, _ key: String) -> Double? {
    let k = FlexKey(stringValue: key)!
    if let d = try? c.decode(Double.self, forKey: k) { return d }
    if let s = try? c.decode(String.self, forKey: k) { return Double(s) }
    return nil
}

private func flexBool(_ c: KeyedDecodingContainer<FlexKey>, _ key: String) -> Bool? {
    let k = FlexKey(stringValue: key)!
    if let b = try? c.decode(Bool.self, forKey: k) { return b }
    if let i = try? c.decode(Int.self, forKey: k) { return i != 0 }
    if let s = try? c.decode(String.self, forKey: k) {
        return s == "true" || s == "1" || s == "yes"
    }
    return nil
}

struct FlexKey: CodingKey {
    var stringValue: String
    var intValue: Int? { return nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

// MARK: - 员工

struct Employee: Decodable {
    var name: String = ""
    var online: Bool = false
    var busy: Bool = false
    var lastSeen: Double = 0
    var lastActive: Double = 0
    var quotaWeekPct: Double? = nil      // 周额度已用百分比 0-100
    var quotaRefresh: String? = nil      // 额度刷新说明（服务器给啥显示啥）
    var extraTokens: String? = nil       // 额外词元（可能是数字也可能是文字）
    var videoUsedUp: Bool = false        // 本周视频额度用完没
    var quotaUpdatedTs: Double = 0       // 额度最后上报时间（秒），0=没报过
    var quotaStale: Bool = true          // 额度是旧数（没报过或超过一天）
    var avatarURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case name, online, busy
        case lastSeen = "last_seen"
        case quotaWeekPct = "quota_week_pct"
        case quotaRefresh = "quota_refresh"
        case extraTokens = "extra_tokens"
        case videoUsedUp = "video_used_up"
        case quotaUpdatedTs = "quota_updated_ts"
        case quotaStale = "quota_stale"
        case avatarURL = "avatar_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        name = flexString(c, "name") ?? ""
        online = flexBool(c, "online") ?? false
        busy = flexBool(c, "busy") ?? false
        lastSeen = flexDouble(c, "last_seen") ?? 0
        lastActive = flexDouble(c, "last_active") ?? lastSeen
        quotaWeekPct = flexDouble(c, "quota_week_pct")
        quotaRefresh = flexString(c, "quota_refresh")
        extraTokens = flexString(c, "extra_tokens")
        videoUsedUp = flexBool(c, "video_used_up") ?? false
        quotaUpdatedTs = flexDouble(c, "quota_updated_ts") ?? 0
        quotaStale = flexBool(c, "quota_stale")
            ?? (quotaUpdatedTs <= 0
                || Date().timeIntervalSince1970 - quotaUpdatedTs > 86400)
        avatarURL = flexString(c, "avatar_url")
    }

    var lastActiveText: String {
        let t = lastActive > 0 ? lastActive : lastSeen
        if t <= 0 { return "没动静记录" }
        let sec = Date().timeIntervalSince1970 - t
        if sec < 90 { return "刚刚活跃" }
        if sec < 3600 { return "\(Int(sec/60))分钟前活跃" }
        if sec < 86400 { return "\(Int(sec/3600))小时前活跃" }
        return "\(Int(sec/86400))天前活跃"
    }
    var statusText: String {
        if busy { return "忙碌" }
        if online { return "在线" }
        return "离线"
    }
}

struct EmployeesResponse: Decodable {
    var employees: [Employee] = []
    var ownerAvatarURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case employees
        case ownerAvatarURL = "owner_avatar_url"
    }
}

// MARK: - 资源（图片/视频/文件/语音）

struct WBResource: Decodable {
    var id: String = ""
    var name: String = ""
    var kind: String = ""        // image / video / file / voice
    var url: String = ""
    var employee: String? = nil
    var size: Int64 = 0
    var mime: String? = nil
    var expired: Bool = false   // 旧 bearme 直链已失效，点刷新喊员工换新
    var thumbUrl: String? = nil  // 服务器给的封面小图（thumb_url），优先用它，别抽帧
    var pageUrl: String? = nil   // 网上视频页原地址（现抓直链播，失败再现抓）
    var expiresAt: Double? = nil // 直链过期时间（expires_at，秒或毫秒都认）
    var isLegacy: Bool { id.hasPrefix("legacy-") }
    // 资源库字段（服务器 in_library/title/studio/category/duration_sec/cover_url/lib_date_ts）
    var inLibrary: Bool = false
    var title: String = ""
    var studio: String = ""
    var category: String = ""
    var durationSec: Double? = nil
    var coverUrl: String? = nil
    var libDateTs: Double = 0
    var displayTitle: String { title.isEmpty ? name : title }
    /// 标题是不是真片名（不是空、不是文件名冒充的）
    var hasRealTitle: Bool {
        let t = title.trimmingCharacters(in: .whitespaces)
        if t.isEmpty || t == name { return false }
        let ext = (t as NSString).pathExtension.lowercased()
        if ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(ext) { return false }
        return true
    }
    var posterUrl: String? {
        if let c = coverUrl, !c.isEmpty { return c }
        return thumbUrl
    }
    /// 封面上显示的片子时间：92:57 / 1:32:57，没时长就不显示
    var durationText: String {
        guard let d = durationSec, d > 0 else { return "" }
        let total = Int(d.rounded())
        let h = total / 3600, m = (total % 3600) / 60, sec = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%d:%02d", m, sec)
    }
    var libDateText: String {
        let t = libDateTs > 0 ? libDateTs : 0
        if t <= 0 { return "" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    /// expires_at 归一成秒。服务器没给就 nil。
    var expiresAtSeconds: Double? {
        guard let v = expiresAt, v > 0 else { return nil }
        return v > 10_000_000_000 ? v / 1000.0 : v
    }
    /// 还没到过期时间：这时候不许说链接过期
    var notYetExpired: Bool {
        guard let e = expiresAtSeconds else { return false }
        return Date().timeIntervalSince1970 < e
    }
    /// 真过期：服务器标了失效，且 expires_at 没拦着（没给时间或时间已过）
    var isLinkExpired: Bool { expired && !notYetExpired }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        id = flexString(c, "id") ?? ""
        name = flexString(c, "name") ?? ""
        kind = flexString(c, "kind") ?? ""
        url = flexString(c, "url") ?? ""
        employee = flexString(c, "employee")
        size = Int64(flexDouble(c, "size") ?? 0)
        mime = flexString(c, "mime")
        expired = flexBool(c, "expired") ?? false
        thumbUrl = flexString(c, "thumb_url")
        inLibrary = flexBool(c, "in_library") ?? false
        title = flexString(c, "title") ?? ""
        studio = flexString(c, "studio") ?? ""
        category = flexString(c, "category") ?? ""
        durationSec = flexDouble(c, "duration_sec")
        coverUrl = flexString(c, "cover_url")
        libDateTs = flexDouble(c, "lib_date_ts") ?? flexDouble(c, "ts") ?? 0
        pageUrl = nil
        expiresAt = flexDouble(c, "expires_at")
        if expiresAt == nil, let s = flexString(c, "expires_at"), !s.isEmpty {
            // expires_at 也可能是 ISO 时间字符串
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) {
                expiresAt = d.timeIntervalSince1970
            } else {
                f.formatOptions = [.withInternetDateTime]
                expiresAt = f.date(from: s)?.timeIntervalSince1970
            }
        }
    }

    /// 是不是网上视频页（xhamster 等）：点开要现抓直链播。
    /// 普通网页链接（麻将游戏等）不是，点开直接去网页，别套视频走法。
    var isVideoPageLink: Bool {
        guard let u = URL(string: url), let host = u.host?.lowercased() else { return false }
        let ext = (u.path as NSString).pathExtension.lowercased()
        if ["mp4", "mov", "m4v", "webm", "mkv", "avi", "m3u8"].contains(ext) { return false }
        return Message.isVideoPageLink(host: host, path: u.path)
    }

    /// 归一化类型：优先 kind，其次 mime，最后看扩展名
    var mediaKind: String {
        // 员工把 xhamster 等网页链接登记成 kind=video 时，url 是网页不是文件，
        // 拿去 AVPlayer 播就是 -11850 操作停止。网页链接一律按 link 走现抓直链，
        // 不管登记的 kind/mime 写的是什么。真文件（.mp4/.m3u8 等）不受影响。
        if let u = URL(string: url), let host = u.host?.lowercased() {
            let ext = (u.path as NSString).pathExtension.lowercased()
            if !["mp4", "mov", "m4v", "webm", "mkv", "avi", "m3u8"].contains(ext),
               Message.isVideoPageLink(host: host, path: u.path) {
                return "link"
            }
        }
        let k = kind.lowercased()
        if k == "image" || k == "photo" || k == "picture" { return "image" }
        if k == "video" { return "video" }
        if k == "link" { return "link" }   // 网页链接：视频页现抓直链，普通网页直接打开
        if k == "voice" || k == "audio" { return "voice" }
        if k == "file" { return "file" }
        if let m = mime?.lowercased() {
            if m.hasPrefix("image/") { return "image" }
            if m.hasPrefix("video/") { return "video" }
            if m.hasPrefix("audio/") { return "voice" }
        }
        let ext = (name as NSString).pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "gif", "webp", "heic", "bmp"].contains(ext) { return "image" }
        if ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(ext) { return "video" }
        if ["m4a", "mp3", "wav", "aac", "ogg", "amr"].contains(ext) { return "voice" }
        return "file"
    }
}

// MARK: - 消息

struct Message: Decodable {
    var id: String = ""
    var sender: String = ""
    var display: String = ""
    var text: String = ""
    var ts: Double = 0
    var channel: String = ""
    var kind: String = "text"    // text / image / video / file / voice / link / resource_update / system / quota(隐藏)
    var resourceId: String? = nil
    var resource: WBResource? = nil
    var quoteId: String? = nil
    var recalled: Bool = false
    var ownerVerified: Bool = false
    var avatarURL: String? = nil   // 服务器随消息带的发送者头像图
    var readBy: [String] = []      // 谁看过这条（员工拉到=已读）
    var transcript: String = ""    // 语音转的文字
    var sortKey: Double = 0   // 历史多图拆开后保持顺序

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        id = flexString(c, "id") ?? ""
        sender = flexString(c, "sender") ?? ""
        display = flexString(c, "display") ?? sender
        text = flexString(c, "text") ?? ""
        ts = flexDouble(c, "ts") ?? 0
        channel = flexString(c, "channel") ?? ""
        kind = flexString(c, "kind") ?? "text"
        resourceId = flexString(c, "resource_id")
        resource = try? c.decode(WBResource.self, forKey: FlexKey(stringValue: "resource")!)
        quoteId = flexString(c, "quote_id")
        recalled = flexBool(c, "recalled") ?? false
        ownerVerified = flexBool(c, "owner_verified") ?? false
        avatarURL = flexString(c, "avatar_url")
        transcript = flexString(c, "transcript") ?? ""
        if let arr = try? c.decode([String].self, forKey: FlexKey(stringValue: "read_by")!) {
            readBy = arr
        }
        sortKey = ts
    }

    /// 是不是胖叔叔自己发的（服务器约定 sender=owner）
    var isMine: Bool {
        return sender == "main" || sender == "owner" || sender == "me"
    }

    var displayName: String {
        if isMine { return "我" }
        return display.isEmpty ? sender : display
    }

    /// App 里显示的正文。有资源卡片时，把员工正文里的【视频】名字行
    /// 和资源 URL 行去掉，免得卡片上面还挂一长串链接（服务器正文不动，
    /// 员工那边看到的还是原文）。剩下的真话照常显示。
    var displayText: String {
        guard let res = resource else { return text }
        let markers = ["【视频】", "【图片】", "【大图】", "【文件】", "【语音】", "【链接】"]
        var kept: [String] = []
        for rawLine in text.components(separatedBy: "\n") {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if markers.contains(where: { line.hasPrefix($0) }) { continue }
            // 资源 URL 行：整行就是链接，或链接占了这一行的大头
            if !res.url.isEmpty && line.contains(res.url) {
                line = line.replacingOccurrences(of: res.url, with: "")
                    .trimmingCharacters(in: .whitespaces)
                if line.isEmpty { continue }
            }
            if let t = res.thumbUrl, !t.isEmpty, line == t { continue }
            // 只剩一个裸链接的行（员工贴的直链，跟卡片是同一个）也去掉
            if (line.hasPrefix("http://") || line.hasPrefix("https://"))
                && !line.contains(" ") {
                continue
            }
            kept.append(rawLine)
        }
        var out = kept.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while out.contains("\n\n\n") {
            out = out.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        if out == res.name { return "" }
        return out
    }

    /// 发片时消息里带的片名：优先《…》里的，次选正文第一行真话。
    /// 长按加进资源库时带上它，别再拿文件名当标题（老板 2027-01-02）。
    var libraryTitleCandidate: String? {
        let body = displayText
        if let open = body.range(of: "《"),
           let close = body.range(of: "》", range: open.upperBound..<body.endIndex) {
            let t = String(body[open.upperBound..<close.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if t.count >= 2 { return String(t.prefix(120)) }
        }
        for raw in body.components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            // 去掉行首【视频】这类标记和常见前缀
            if line.hasPrefix("【"), let end = line.firstIndex(of: "】") {
                line = String(line[line.index(after: end)...])
                    .trimmingCharacters(in: .whitespaces)
            }
            for prefix in ["片名：", "片名:", "标题：", "标题:"] {
                if line.hasPrefix(prefix) {
                    line = String(line.dropFirst(prefix.count))
                        .trimmingCharacters(in: .whitespaces)
                }
            }
            if line.count < 2 { continue }
            if line.hasPrefix("http://") || line.hasPrefix("https://") { continue }
            if let res = resource, line == res.name || line == res.url { continue }
            // 纯文件名行（带视频扩展名）不当片名
            let ext = (line as NSString).pathExtension.lowercased()
            if ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(ext) { continue }
            // 长句里藏片名：「老板，日本熊片来了：Yokohama Daddy 7，240p…」
            // 抠冒号后面、逗号前面那段，别把整句话当标题
            if line.count > 40, let colon = line.firstIndex(where: { $0 == "：" || $0 == ":" }) {
                let seg = line[line.index(after: colon)...]
                    .components(separatedBy: CharacterSet(charactersIn: "，。；;"))
                    .first?.trimmingCharacters(in: .whitespaces) ?? ""
                if seg.count >= 2 && seg.count <= 60 { return seg }
            }
            return String(line.prefix(120))
        }
        return nil
    }
}

struct MessagesResponse: Decodable {
    var messages: [Message] = []
}

// MARK: - 看板

struct BoardTask: Decodable {
    var id: String = ""
    var title: String = ""
    var detail: String = ""
    var assignee: String = ""
    var status: String = ""
    var createdTs: Double = 0
    var updatedTs: Double = 0
    var source: String = ""

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        id = flexString(c, "id") ?? ""
        title = flexString(c, "title") ?? ""
        detail = flexString(c, "detail") ?? ""
        assignee = flexString(c, "assignee") ?? ""
        status = flexString(c, "status") ?? ""
        createdTs = flexDouble(c, "created_ts") ?? 0
        updatedTs = flexDouble(c, "updated_ts") ?? 0
        source = flexString(c, "source") ?? ""
    }

    var statusText: String {
        switch status.lowercased() {
        case "pending", "todo", "queued", "waiting": return "待办"
        case "doing", "running", "busy", "in_progress", "working": return "进行中"
        case "done", "completed", "finished": return "已完成"
        case "cancelled", "canceled": return "已取消"
        case "failed", "error": return "失败"
        default: return status.isEmpty ? "待办" : status
        }
    }

    var isFinished: Bool {
        let s = status.lowercased()
        return s == "done" || s == "completed" || s == "finished"
            || s == "cancelled" || s == "canceled"
    }
}

struct BoardResponse: Decodable {
    var tasks: [BoardTask] = []
}

// MARK: - 规则

struct RuleItem: Decodable {
    var id: String = ""
    var text: String = ""
    var ts: Double = 0

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        id = flexString(c, "id") ?? ""
        text = flexString(c, "text") ?? ""
        ts = flexDouble(c, "ts") ?? 0
    }
}

struct RulesResponse: Decodable {
    var rules: [RuleItem] = []
}

// MARK: - 其他响应

struct LoginResponse: Decodable {
    var ok: Bool = false
    var token: String? = nil

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        ok = flexBool(c, "ok") ?? false
        token = flexString(c, "token")
    }
}

struct UploadResponse: Decodable {
    var url: String? = nil
    var ok: Bool = false

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        url = flexString(c, "url")
        ok = flexBool(c, "ok") ?? (url != nil)
    }
}

/// POST /api/resources 的返回：可能是资源本身，也可能是 {resource:{...}} 或 {id:...}
struct ResourceCreateResponse: Decodable {
    var resource: WBResource? = nil
    var id: String? = nil

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        resource = try? c.decode(WBResource.self, forKey: FlexKey(stringValue: "resource")!)
        id = flexString(c, "id")
        if resource == nil, let rid = id {
            // 顶层就是资源对象
            if let r = try? WBResource(from: decoder), !r.url.isEmpty || !rid.isEmpty {
                resource = r
            }
        }
    }
}


struct LibraryResponse: Decodable {
    var items: [WBResource] = []
    var total: Int = 0
    var page: Int = 1
    var pages: Int = 1
    var studios: [String] = []
    var categories: [String] = []

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        items = (try? c.decode([WBResource].self, forKey: FlexKey(stringValue: "items")!)) ?? []
        total = Int(flexDouble(c, "total") ?? 0)
        page = max(1, Int(flexDouble(c, "page") ?? 1))
        pages = max(1, Int(flexDouble(c, "pages") ?? 1))
        studios = (try? c.decode([String].self, forKey: FlexKey(stringValue: "studios")!)) ?? []
        categories = (try? c.decode([String].self, forKey: FlexKey(stringValue: "categories")!)) ?? []
    }
}

// MARK: - 历史消息链接解析（【大图】/直链 mp4/png 等）

extension Message {
    /// 网上视频页链接（不是直链文件，是打开网页看的那种）
    static func isVideoPageLink(host: String, path: String) -> Bool {
        let sites = ["xhamster", "xvideos", "pornhub", "xnxx", "redtube",
                     "youporn", "spankbang", "thisvid", "gayforit",
                     "youtube.com", "youtu.be", "bilibili.com", "b23.tv",
                     "vimeo.com", "dailymotion", "tube8", "motherless",
                     "456mov", "javbus", "missav", "jable"]
        if sites.contains(where: { host.contains($0) }) { return true }
        let p = path.lowercased()
        return p.contains("/videos/") || p.contains("/video/")
    }

    /// 把一条历史文字消息拆成：文字 + 每张图/每个视频一条卡片消息。
    /// 已有 resource 的不拆。旧 peer.bearme.../files/<id> 换 workbear 域名救活；
    /// 员工 bearme 直链已失效，标 expired，点刷新喊员工换新。
    func expandedLegacy() -> [Message] {
        if resource != nil || recalled || kind == "system" { return [self] }
        let pattern = "https?://[^\\s<>\"'，。；：、）】]+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [self] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return [self] }

        let imageExts = ["jpg", "jpeg", "png", "gif", "webp", "heic", "bmp"]
        let videoExts = ["mp4", "mov", "m4v", "webm", "mkv", "avi"]
        let voiceExts = ["m4a", "mp3", "wav", "aac", "ogg", "amr"]
        let fileExts = ["pdf", "zip", "rar", "7z", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt"]

        var resources: [WBResource] = []
        var cleaned = text
        for (i, m) in matches.enumerated() {
            var urlStr = ns.substring(with: m.range)
            while let last = urlStr.last, ".,;:!?)]".contains(last) { urlStr.removeLast() }
            guard let url = URL(string: urlStr), let host = url.host?.lowercased() else { continue }
            // 隧道链接是已登记资源的链接（原消息有正式卡片+封面），
            // 文字通知里再出现不许拆成没封面的重复卡（老板截图：不显示预览）
            if host.hasSuffix("serveousercontent.com") || host.hasSuffix("serveo.net")
                || host.contains("pinggy") || host.hasSuffix("lhr.life") { continue }
            let path = url.path
            let ext = (path as NSString).pathExtension.lowercased()
            // 【大图】IMG_0163.png 后面跟链接：名字和类型从标记拿
            var labelName: String? = nil
            var labelKind: String? = nil
            let before = ns.substring(to: m.range.location)
            // 封面图：https://workbear.../files/<id>（没后缀）也要认，这是封面
            let beforeTail = String(before.suffix(30))
            let afterStart = m.range.location + m.range.length
            let afterHead = afterStart < ns.length
                ? ns.substring(with: NSRange(location: afterStart,
                                             length: min(30, ns.length - afterStart)))
                : ""
            if beforeTail.contains("封面") {
                labelKind = "image"
                labelName = "封面图"
            } else if afterHead.contains("[大图]") || afterHead.contains("【大图】")
                        || afterHead.contains("[图片]") {
                // 胖子图文版写法：链接在前，[大图] 在链接后面
                labelKind = "image"
            }
            for (mark, kind) in [("【大图】", "image"), ("【图片】", "image"),
                                 ("【视频】", "video"), ("【语音】", "voice"),
                                 ("【文件】", "file"), ("【链接】", "link")] {
                if labelKind != nil { break }
                if let r = before.range(of: mark, options: .backwards) {
                    let tail = String(before[r.upperBound...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tail.contains("\n\n") && tail.count < 120 {
                        labelKind = kind
                        let firstLine = tail.split(separator: "\n").first.map(String.init) ?? ""
                        let nm = firstLine.trimmingCharacters(in: .whitespaces)
                        if !nm.isEmpty && !nm.contains(" ") { labelName = nm }
                    }
                }
            }
            let kind: String
            if let lk = labelKind { kind = lk }
            else if imageExts.contains(ext) { kind = "image" }
            else if videoExts.contains(ext) { kind = "video" }
            else if voiceExts.contains(ext) { kind = "voice" }
            else if fileExts.contains(ext) { kind = "file" }
            else if path.hasPrefix("/files/") {
                // 服务器 /files/<id> 没后缀：图片全走服务器，员工贴的多半是图
                // （封面图/大图就是这种），按图片卡显示，下载照样能下
                kind = "image"
            }
            else if Message.isVideoPageLink(host: host, path: path) {
                kind = "link"   // 网上视频页（xhamster 等），做带封面的链接卡
            }
            else { continue }  // 普通网页链接不做卡片

            var finalURL = urlStr
            var expired = false
            if path.hasPrefix("/files/") && (host.contains("bearme") || host.contains("pangshushu")) {
                // 文件还在群聊服务器上，换新域名就能打开
                finalURL = "https://workbear.dpdns.org" + path
                if let q = url.query, !q.isEmpty { finalURL += "?" + q }
            } else if host.contains("bearme.dpdns.org") || host.contains("pangshushu.dpdns.org") {
                expired = true  // 员工旧直链，域名已被封
            }
            var res = WBResource()
            res.id = "legacy-\(id)-\(i)"
            res.name = labelName ?? (path as NSString).lastPathComponent
            if res.name.isEmpty { res.name = "文件" }
            res.kind = kind
            res.url = finalURL
            res.employee = displayName
            res.expired = expired
            if kind == "link" && labelName == nil {
                // 没给名字时从链接尾巴取：japanese-bear-1-xhd77EL -> japanese bear 1
                // 【链接】乌江刀子麻将 这种给了名字的，名字照用，别被网址冲掉
                var slug = (path as NSString).lastPathComponent
                if let dot = slug.lastIndex(of: ".") { slug = String(slug[..<dot]) }
                var parts = slug.split(separator: "-").map(String.init)
                if let last = parts.last, last.hasPrefix("xh"), last.count >= 6 {
                    parts.removeLast()
                }
                let pretty = parts.joined(separator: " ")
                if !pretty.isEmpty { res.name = pretty }
            }
            res.mime = kind == "image" ? "image/jpeg"
                : kind == "video" ? "video/mp4"
                : kind == "voice" ? "audio/mp4"
                : kind == "link" ? "text/html" : "application/octet-stream"
            resources.append(res)
            cleaned = cleaned.replacingOccurrences(of: urlStr, with: "")
            if let ln = labelName {
                cleaned = cleaned.replacingOccurrences(of: "【大图】" + ln, with: "")
                cleaned = cleaned.replacingOccurrences(of: "【图片】" + ln, with: "")
                cleaned = cleaned.replacingOccurrences(of: "【视频】" + ln, with: "")
                cleaned = cleaned.replacingOccurrences(of: "【语音】" + ln, with: "")
                cleaned = cleaned.replacingOccurrences(of: "【文件】" + ln, with: "")
                cleaned = cleaned.replacingOccurrences(of: "【链接】" + ln, with: "")
            }
        }
        // 网上视频链接 + 封面图同一条消息：合成一张卡，封面当卡面，
        // 点卡去原站看，不再单独出一张封面图卡
        var paired: [WBResource] = []
        var usedCovers = Set<Int>()
        for (idx, res) in resources.enumerated() {
            if res.kind == "link" {
                var card = res
                if let coverIdx = resources.indices.first(where: {
                    $0 != idx && !usedCovers.contains($0)
                        && resources[$0].kind == "image"
                        && resources[$0].name == "封面图"
                }) {
                    card.thumbUrl = resources[coverIdx].url
                    usedCovers.insert(coverIdx)
                }
                paired.append(card)
            } else if res.kind == "image" && res.name == "封面图"
                        && resources.contains(where: { $0.kind == "link" }) {
                continue   // 封面已配给视频卡（或等着配），不单独出卡
            } else {
                paired.append(res)
            }
        }
        resources = paired
        if resources.isEmpty { return [self] }
        cleaned = cleaned
            .replacingOccurrences(of: "【大图】", with: "")
            .replacingOccurrences(of: "【图片】", with: "")
            .replacingOccurrences(of: "【视频】", with: "")
            .replacingOccurrences(of: "【链接】", with: "")
            .replacingOccurrences(of: "[大图]", with: "")
            .replacingOccurrences(of: "封面图：", with: "")
            .replacingOccurrences(of: "封面图:", with: "")
            .replacingOccurrences(of: "封面：", with: "")
            .replacingOccurrences(of: "封面:", with: "")
        let lines = cleaned.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var kept: [String] = []
        for line in lines {
            if line.isEmpty && (kept.last?.isEmpty ?? true) { continue }
            kept.append(line)
        }
        cleaned = kept.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var out: [Message] = []
        for (i, res) in resources.enumerated() {
            var copy = self
            copy.id = "\(id)-legacy\(i)"
            copy.text = i == 0 ? cleaned : ""
            copy.kind = res.kind
            copy.resource = res
            copy.resourceId = res.id
            copy.sortKey = ts + Double(i) * 0.001
            out.append(copy)
        }
        return out
    }
}
