import Foundation

/// 服务器接口。契约见 README。base 地址和 token 存 UserDefaults，密码不存。
final class APIClient {
    static let shared = APIClient()

    static let defaultBase = "https://workbear.dpdns.org"

    private let defaults = UserDefaults.standard
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 45      // 长轮询 wait 要留够
        cfg.timeoutIntervalForResource = 120
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg)
    }

    var baseURLString: String {
        get {
            let s = defaults.string(forKey: "wb.base") ?? APIClient.defaultBase
            return s.hasSuffix("/") ? String(s.dropLast()) : s
        }
        set { defaults.set(newValue, forKey: "wb.base") }
    }

    var token: String? {
        get { return defaults.string(forKey: "wb.token") }
        set {
            if let t = newValue {
                defaults.set(t, forKey: "wb.token")
            } else {
                defaults.removeObject(forKey: "wb.token")
            }
        }
    }

    var isLoggedIn: Bool {
        return !(token ?? "").isEmpty
    }

    /// 设置里的「启用登录密码」开关，默认关。
    /// 关：打开 App 用已存 token 直接进（没 token 时仍需首次登录一次）。
    /// 开：每次启动先输密码。
    var requirePassword: Bool {
        get { return defaults.bool(forKey: "wb.requirePassword") }
        set { defaults.set(newValue, forKey: "wb.requirePassword") }
    }

    // MARK: - 底层请求

    enum APIError: Error {
        case badURL
        case custom(String)
        case http(Int, String)
        case empty
        case decode

        var isCancelled: Bool {
            if case .http(let code, _) = self { return code == -999 }
            return false
        }

        var message: String {
            switch self {
            case .custom(let text): return text
            case .badURL: return "服务器地址不对，检查一下设置里的地址"
            case .http(let code, let body):
                if code == 401 { return "登录失效了，重新输密码登录" }
                return "服务器返回 \(code)\(body.isEmpty ? "" : "：" + body)"
            case .empty: return "服务器没返回东西"
            case .decode: return "服务器返回的数据看不懂"
            }
        }
    }

    private func makeRequest(path: String, method: String,
                             query: [String: String] = [:],
                             body: [String: Any]? = nil,
                             withToken: Bool = true) -> URLRequest? {
        guard var comps = URLComponents(string: baseURLString + path) else { return nil }
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if withToken, let t = token, !t.isEmpty {
            req.setValue(t, forHTTPHeaderField: "X-Token")
        }
        if let body = body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        }
        return req
    }

    @discardableResult
    private func raw(path: String, method: String = "GET",
                     query: [String: String] = [:],
                     body: [String: Any]? = nil,
                     withToken: Bool = true,
                     completion: @escaping (Result<Data, APIError>) -> Void) -> URLSessionDataTask? {
        guard let req = makeRequest(path: path, method: method, query: query,
                                    body: body, withToken: withToken) else {
            completion(.failure(.badURL))
            return nil
        }
        let task = session.dataTask(with: req) { data, response, error in
            if let error = error {
                let ns = error as NSError
                if ns.code == NSURLErrorCancelled {
                    completion(.failure(.http(-999, "cancelled")))
                } else {
                    completion(.failure(.http(ns.code, error.localizedDescription)))
                }
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let data = data ?? Data()
            if code == 401 && withToken && self.isLoggedIn {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .wbUnauthorized, object: nil)
                }
            }
            if code < 200 || code >= 300 {
                let text = String(data: data, encoding: .utf8) ?? ""
                completion(.failure(.http(code, String(text.prefix(200)))))
                return
            }
            completion(.success(data))
        }
        task.resume()
        return task
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        return try? JSONDecoder().decode(type, from: data)
    }

    // MARK: - 登录

    func login(password: String, completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/app/login", method: "POST",
            body: ["password": password], withToken: false) { result in
            switch result {
            case .failure(let e):
                completion(.failure(e))
            case .success(let data):
                if let r = self.decode(LoginResponse.self, from: data), r.ok,
                   let t = r.token, !t.isEmpty {
                    self.token = t
                    completion(.success(()))
                } else {
                    completion(.failure(.http(401, "密码不对")))
                }
            }
        }
    }

    /// 修改启动（登录）密码：旧密码对了服务器才改，改完旧密码作废。
    /// 当前这台的登录不掉，其他地方的登录会被踢掉。
    func changePassword(oldPassword: String, newPassword: String,
                        completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/app/change-password", method: "POST",
            body: ["old_password": oldPassword, "new_password": newPassword]) { result in
            switch result {
            case .failure(let e):
                if case .http(let code, _) = e, code == 400 {
                    completion(.failure(.custom("旧密码不对，再想想")))
                } else {
                    completion(.failure(e))
                }
            case .success:
                completion(.success(()))
            }
        }
    }

    func logout() {
        token = nil
    }

    // MARK: - 员工

    func fetchEmployees(completion: @escaping (Result<([Employee], String?), APIError>) -> Void) {
        raw(path: "/api/employees") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                if let r = self.decode(EmployeesResponse.self, from: data) {
                    completion(.success((r.employees, r.ownerAvatarURL)))
                } else if let arr = self.decode([Employee].self, from: data) {
                    completion(.success((arr, nil)))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    /// 改头像（老板用）：name 是员工名，改自己传 "owner"。url 传空字符串恢复默认字头像。
    func setAvatar(name: String, url: String,
                   completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/employees/avatar", method: "POST",
            body: ["name": name, "avatar_url": url]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    /// 选图改头像一条龙：压缩上传拿 url，再存服务器
    func uploadAvatar(name: String, imageData: Data,
                      completion: @escaping (Result<String, APIError>) -> Void) {
        upload(name: "avatar-\(Int(Date().timeIntervalSince1970)).jpg",
               mime: "image/jpeg", data: imageData) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let url):
                self.setAvatar(name: name, url: url) { r in
                    switch r {
                    case .failure(let e): completion(.failure(e))
                    case .success: completion(.success(url))
                    }
                }
            }
        }
    }

    // MARK: - 消息

    func fetchMessages(channel: String, since: String, limit: Int = 100,
                       before: String = "", around: String = "",
                       completion: @escaping (Result<[Message], APIError>) -> Void) {
        var q: [String: String] = ["channel": channel, "limit": String(limit)]
        if !since.isEmpty { q["since"] = since }
        if !before.isEmpty { q["before"] = before }
        if !around.isEmpty { q["around"] = around }
        raw(path: "/api/messages", query: q) { result in
            completion(self.parseMessages(result))
        }
    }

    /// 长轮询。返回 task 以便页面销毁时取消。
    @discardableResult
    func waitMessages(channel: String, since: String,
                      completion: @escaping (Result<[Message], APIError>) -> Void) -> URLSessionDataTask? {
        var q: [String: String] = ["channel": channel]
        if !since.isEmpty { q["since"] = since }
        return raw(path: "/api/messages/wait", query: q) { result in
            completion(self.parseMessages(result))
        }
    }

    private func parseMessages(_ result: Result<Data, APIError>) -> Result<[Message], APIError> {
        switch result {
        case .failure(let e): return .failure(e)
        case .success(let data):
            if let r = decode(MessagesResponse.self, from: data) {
                return .success(r.messages)
            }
            if let arr = decode([Message].self, from: data) {
                return .success(arr)
            }
            return .failure(.decode)
        }
    }

    func sendMessage(channel: String, text: String, kind: String = "text",
                     resourceId: String? = nil, quoteId: String? = nil,
                     createTask: Bool = false,
                     completion: @escaping (Result<Void, APIError>) -> Void) {
        var body: [String: Any] = ["channel": channel, "text": text, "kind": kind]
        if let rid = resourceId { body["resource_id"] = Int(rid) ?? rid }
        if let qid = quoteId { body["quote_id"] = Int(qid) ?? qid }
        if createTask { body["create_task"] = true }
        raw(path: "/api/messages", method: "POST", body: body) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    /// 查自己消息被谁看过（已读刷新）
    func fetchReadStatus(ids: [String],
                         completion: @escaping ([String: [String]]) -> Void) {
        raw(path: "/api/messages/read-status", method: "POST",
            body: ["ids": ids.compactMap { Int($0) }]) { result in
            var out: [String: [String]] = [:]
            if case .success(let data) = result,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let reads = obj["reads"] as? [String: Any] {
                for (k, v) in reads { out[k] = (v as? [String]) ?? [] }
            }
            completion(out)
        }
    }

    /// 语音转好的文字存服务器，下次打开还在、能搜
    func saveTranscript(id: String, text: String,
                        completion: @escaping (Bool) -> Void) {
        raw(path: "/api/messages/transcript", method: "POST",
            body: ["id": Int(id) ?? id, "text": text]) { result in
            if case .success = result { completion(true) } else { completion(false) }
        }
    }

    func recallMessage(id: String, completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/messages/recall", method: "POST", body: ["id": Int(id) ?? id]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    /// 按窗口搜：群聊只搜群聊，单独窗口只搜那个单独窗口
    func search(query: String, channel: String,
                completion: @escaping (Result<[Message], APIError>) -> Void) {
        raw(path: "/api/search", query: ["q": query, "channel": channel]) { result in
            completion(self.parseMessages(result))
        }
    }

    // MARK: - 看板

    func fetchBoard(completion: @escaping (Result<[BoardTask], APIError>) -> Void) {
        raw(path: "/api/board") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                if let r = self.decode(BoardResponse.self, from: data) {
                    completion(.success(r.tasks))
                } else if let arr = self.decode([BoardTask].self, from: data) {
                    completion(.success(arr))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    func createBoardTask(title: String, detail: String, assignee: String,
                         completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/board", method: "POST",
            body: ["title": title, "detail": detail, "assignee": assignee]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    func nudgeBoardTask(id: String,
                        completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/board/nudge", method: "POST",
            body: ["id": Int(id) ?? id]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    func updateBoardTask(id: String, status: String,
                         completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/board/update", method: "POST",
            body: ["id": Int(id) ?? id, "status": status]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    // MARK: - 规则

    func fetchRules(completion: @escaping (Result<[RuleItem], APIError>) -> Void) {
        raw(path: "/api/rules") { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                if let r = self.decode(RulesResponse.self, from: data) {
                    completion(.success(r.rules))
                } else if let arr = self.decode([RuleItem].self, from: data) {
                    completion(.success(arr))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    func addRule(text: String, completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/rules", method: "POST", body: ["text": text]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    /// 编辑规则；push=true 时服务器把全文发到群里（老板签名）
    func updateRule(id: String, text: String, push: Bool,
                    completion: @escaping (Result<Void, APIError>) -> Void) {
        let body: [String: Any] = ["id": Int(id) ?? id, "text": text, "push": push]
        raw(path: "/api/rules/update", method: "POST", body: body) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    // MARK: - 资源 / 上传 / 导出

    func createResource(name: String, kind: String, url: String, size: Int64, mime: String,
                        employee: String? = nil,
                        extra: [String: Any] = [:],
                        completion: @escaping (Result<WBResource, APIError>) -> Void) {
        var body: [String: Any] = ["name": name, "kind": kind, "url": url,
                                   "size": size, "mime": mime]
        for (k, v) in extra { body[k] = v }
        if let employee = employee, !employee.isEmpty { body["employee"] = employee }
        raw(path: "/api/resources", method: "POST", body: body) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                if let r = self.decode(ResourceCreateResponse.self, from: data),
                   let res = r.resource, !res.id.isEmpty {
                    completion(.success(res))
                } else if let r = self.decode(ResourceCreateResponse.self, from: data),
                          let rid = r.id, !rid.isEmpty {
                    var res = WBResource()
                    res.id = rid
                    res.name = name
                    res.kind = kind
                    res.url = url
                    res.size = size
                    res.mime = mime
                    completion(.success(res))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    /// 直链过期时喊员工换新链接。服务器先验链接：还有效返回 still_valid 不派活；
    /// 真过期返回 requested，之后发 kind=resource_update 消息回来。
    func refreshResource(id: String, completion: @escaping (Result<String, APIError>) -> Void) {
        raw(path: "/api/resources/refresh", method: "POST", body: ["id": Int(id) ?? id]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                var status = "requested"
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let s = obj["status"] as? String, !s.isEmpty {
                    status = s
                }
                completion(.success(status))
            }
        }
    }

    /// 小文件上传（旧接口 base64）。大文件别走这个，走员工直链。
    func upload(name: String, mime: String, data: Data,
                completion: @escaping (Result<String, APIError>) -> Void) {
        let body: [String: Any] = ["name": name, "mime": mime,
                                   "data_base64": data.base64EncodedString()]
        raw(path: "/upload", method: "POST", body: body) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                if let r = self.decode(UploadResponse.self, from: d),
                   let url = r.url, !url.isEmpty {
                    completion(.success(url))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    /// 边栏下拉刷新：喊在线员工悄悄查额度隐藏上报，群里不显示。
    /// 离线员工服务器不喊，边栏保留旧数并标更新时间。
    func requestQuotaRefresh(completion: @escaping (Result<Void, APIError>) -> Void) {
        raw(path: "/api/employees/quota-refresh", method: "POST", body: [:]) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success: completion(.success(()))
            }
        }
    }

    // MARK: - 资源库（海报墙，只收登记带标记的成人影片）

    func fetchLibrary(query: String, studio: String, category: String,
                      dateRange: String, sortOld: Bool, page: Int,
                      completion: @escaping (Result<LibraryResponse, APIError>) -> Void) {
        var q: [String: String] = ["page": String(page), "per_page": "15",
                                   "sort": sortOld ? "old" : "new"]
        if !query.isEmpty { q["q"] = query }
        if !studio.isEmpty { q["studio"] = studio }
        if !category.isEmpty { q["category"] = category }
        // 日期筛选：近7天/近30天/近90天，服务器认时间戳
        let days: Double = dateRange == "近7天" ? 7 : dateRange == "近30天" ? 30
            : dateRange == "近90天" ? 90 : 0
        if days > 0 {
            q["from"] = String(Date().timeIntervalSince1970 - days * 86400)
        }
        raw(path: "/api/library", query: q) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                if let r = self.decode(LibraryResponse.self, from: data) {
                    completion(.success(r))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    /// 铅笔编辑 / 群里长按加进资源库。coverURL 给了就是老板自己换的封面，
    /// 服务器记手动封面，以后换链新封面不覆盖。
    func updateLibrary(id: String, inLibrary: Bool? = nil, title: String? = nil,
                       studio: String? = nil, category: String? = nil,
                       durationSec: Double? = nil, dateTs: Double? = nil,
                       coverURL: String? = nil,
                       completion: @escaping (Result<WBResource, APIError>) -> Void) {
        var body: [String: Any] = ["id": Int(id) ?? id]
        if let v = inLibrary { body["in_library"] = v }
        if let v = title { body["title"] = v }
        if let v = studio { body["studio"] = v }
        if let v = category { body["category"] = v }
        if let v = durationSec { body["duration_sec"] = v }
        if let v = dateTs { body["lib_date_ts"] = v }
        if let v = coverURL { body["cover_url"] = v }
        raw(path: "/api/library/update", method: "POST", body: body) { result in
            switch result {
            case .failure(let e): completion(.failure(e))
            case .success(let data):
                if let r = self.decode(ResourceCreateResponse.self, from: data),
                   let res = r.resource {
                    completion(.success(res))
                } else {
                    completion(.failure(.decode))
                }
            }
        }
    }

    func exportAll(completion: @escaping (Result<Data, APIError>) -> Void) {
        raw(path: "/api/export") { result in
            completion(result)
        }
    }
}

// MARK: - 员工状态缓存（边栏/@人/派活共用，定时刷新忙闲颜色）

final class EmployeeStore {
    static let shared = EmployeeStore()

    private(set) var employees: [Employee] = []
    private(set) var ownerAvatarURL: String? = nil
    private var timer: Timer?

    private init() {}

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        employees = []
    }

    private var lastSignature = ""
    private var refreshing = false

    func refresh() {
        guard APIClient.shared.isLoggedIn, !refreshing else { return }
        refreshing = true
        APIClient.shared.fetchEmployees { result in
            DispatchQueue.main.async {
                self.refreshing = false
                if case .success(let pair) = result {
                    self.employees = pair.0
                    self.ownerAvatarURL = pair.1
                    // 没真变就不广播：以前 15 秒一次无条件广播，
                    // 边栏/群聊/看板全跟着 reload，开边栏像死了。
                    // 活跃时间按分钟算，秒级抖动不算变化。
                    var parts: [String] = []
                    for e in pair.0 {
                        var fields: [String] = []
                        fields.append(e.name)
                        fields.append(e.online ? "1" : "0")
                        fields.append(e.busy ? "1" : "0")
                        fields.append(String(Int(e.lastActive / 60)))
                        if let q = e.quotaWeekPct {
                            fields.append(String(q))
                        } else {
                            fields.append("-")
                        }
                        fields.append(e.extraTokens ?? "-")
                        fields.append(e.videoUsedUp ? "1" : "0")
                        fields.append(e.avatarURL ?? "")
                        parts.append(fields.joined(separator: ","))
                    }
                    let sig = parts.joined(separator: "|") + "#" + (pair.1 ?? "")
                    if sig != self.lastSignature {
                        self.lastSignature = sig
                        NotificationCenter.default.post(
                            name: .wbEmployeesUpdated, object: nil)
                    }
                }
            }
        }
    }

    /// 边栏下拉：先喊在线员工报额度，再拉边栏；员工报回来要几秒，
    /// 之后再补拉几次，数自己变新，不用老板再下拉。
    func refreshQuota() {
        guard APIClient.shared.isLoggedIn else { return }
        APIClient.shared.requestQuotaRefresh { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        for delay in [6.0, 15.0, 30.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.refresh()
            }
        }
    }

    func employee(named name: String) -> Employee? {
        return employees.first { $0.name == name }
    }

    /// 头像刚改完先本地生效，不等下一次刷新
    func applyAvatar(name: String, url: String?) {
        if name == "owner" {
            ownerAvatarURL = url
        } else if let i = employees.firstIndex(where: { $0.name == name }) {
            employees[i].avatarURL = url
        }
        lastSignature = ""
        NotificationCenter.default.post(name: .wbEmployeesUpdated, object: nil)
    }
}
