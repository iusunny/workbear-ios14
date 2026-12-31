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
    var quotaWeekPct: Double? = nil      // 周额度已用百分比 0-100
    var quotaRefresh: String? = nil      // 额度刷新说明（服务器给啥显示啥）
    var extraTokens: String? = nil       // 额外词元（可能是数字也可能是文字）
    var videoUsedUp: Bool = false        // 本周视频额度用完没
    var avatarURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case name, online, busy
        case lastSeen = "last_seen"
        case quotaWeekPct = "quota_week_pct"
        case quotaRefresh = "quota_refresh"
        case extraTokens = "extra_tokens"
        case videoUsedUp = "video_used_up"
        case avatarURL = "avatar_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        name = flexString(c, "name") ?? ""
        online = flexBool(c, "online") ?? false
        busy = flexBool(c, "busy") ?? false
        lastSeen = flexDouble(c, "last_seen") ?? 0
        quotaWeekPct = flexDouble(c, "quota_week_pct")
        quotaRefresh = flexString(c, "quota_refresh")
        extraTokens = flexString(c, "extra_tokens")
        videoUsedUp = flexBool(c, "video_used_up") ?? false
        avatarURL = flexString(c, "avatar_url")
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
    }

    /// 归一化类型：优先 kind，其次 mime，最后看扩展名
    var mediaKind: String {
        let k = kind.lowercased()
        if k == "image" || k == "photo" || k == "picture" { return "image" }
        if k == "video" { return "video" }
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
    var kind: String = "text"    // text / image / video / file / voice / resource_update / system
    var resourceId: String? = nil
    var resource: WBResource? = nil
    var quoteId: String? = nil
    var recalled: Bool = false
    var ownerVerified: Bool = false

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
    }

    /// 是不是胖叔叔自己发的（服务器约定 sender=owner）
    var isMine: Bool {
        return sender == "main" || sender == "owner" || sender == "me"
    }

    var displayName: String {
        if isMine { return "我" }
        return display.isEmpty ? sender : display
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

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        id = flexString(c, "id") ?? ""
        title = flexString(c, "title") ?? ""
        detail = flexString(c, "detail") ?? ""
        assignee = flexString(c, "assignee") ?? ""
        status = flexString(c, "status") ?? ""
        createdTs = flexDouble(c, "created_ts") ?? 0
        updatedTs = flexDouble(c, "updated_ts") ?? 0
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
