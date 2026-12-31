import UIKit
import Photos

/// 一条下载记录。持久化到 Documents/downloads.json，App 重开还在。
struct DownloadItem: Codable {
    var id: String              // 本地 id（UUID）
    var resourceId: String      // 服务器资源 id，换链靠它
    var name: String
    var kind: String            // image / video / file / voice
    var url: String             // 当前直链（换新后原位更新）
    var mime: String
    var size: Int64
    var state: String           // queued / downloading / paused / waiting / failed / done
    var progress: Double        // 0-1
    var localFileName: String?  // 下完的文件名（Documents/Downloads/ 下）
    var errorText: String?
    var createdTs: Double
    var thumbUrl: String? = nil  // 封面小图（thumb_url），下载列表优先用它
    var expiresAt: Double? = nil // 直链过期时间（expires_at），没到就不许说过期

    /// expires_at 还没到：不许判断成链接过期
    var notYetExpired: Bool {
        guard let v = expiresAt, v > 0 else { return false }
        let sec = v > 10_000_000_000 ? v / 1000.0 : v
        return Date().timeIntervalSince1970 < sec
    }

    var stateText: String {
        switch state {
        case "queued": return "排队中"
        case "downloading": return "下载中 \(Int(progress * 100))%"
        case "paused": return "已暂停 \(Int(progress * 100))%"
        case "waiting": return "链接过期了，已喊员工换新，等新链接…"
        case "failed": return "下载失败" + (errorText.map { "：" + $0 } ?? "")
        case "done": return "下完了"
        default: return state
        }
    }
}

/// 下载队列：一次只下 1 个（排队），支持暂停（resumeData）/继续/删除。
/// 只有服务器返回 403/404/410（且 expires_at 已过或没给）才算链接过期、
/// 才调 /api/resources/refresh 喊员工换链；其他网络错误显示真实原因、
/// 状态 failed，点继续就能重试，绝不误报过期。
final class DownloadManager: NSObject {
    static let shared = DownloadManager()

    private(set) var items: [DownloadItem] = []

    private var session: URLSession!
    private var activeTask: URLSessionDownloadTask?
    private var activeItemId: String?

    private var documentsDir: URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var downloadsDir: URL {
        let dir = documentsDir.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: nil)
        return dir
    }
    private var storeFile: URL {
        return documentsDir.appendingPathComponent("downloads.json")
    }

    private override init() {
        super.init()
        // 前台会话：巨魔未签名 App 的后台下载会话经常根本不跑（点下载没动静/
        // 未知错误），前台会话只要 App 开着就稳下，暂停续传照样能用。
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 120
        cfg.timeoutIntervalForResource = 6 * 3600
        cfg.allowsCellularAccess = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        loadItems()
        // App 被杀时正在下的，后台 session 还在跑，重新接上
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                for task in tasks {
                    if let dt = task as? URLSessionDownloadTask,
                       let itemId = dt.taskDescription,
                       self.items.contains(where: { $0.id == itemId && $0.state == "downloading" }) {
                        self.activeTask = dt
                        self.activeItemId = itemId
                    }
                }
                // 标着 downloading 但没任务的，退回排队
                var changed = false
                for i in self.items.indices
                where self.items[i].state == "downloading" && self.items[i].id != self.activeItemId {
                    self.items[i].state = "queued"
                    changed = true
                }
                if changed { self.saveAndNotify() }
                self.pumpQueue()
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(resourceUpdated(_:)),
            name: .wbResourceUpdated, object: nil)
    }

    // MARK: - 对外接口

    /// 历史旧链接：先在服务器登记成正式资源，失效的再喊员工换新链接。
    func refreshLegacy(resource: WBResource) {
        APIClient.shared.createResource(
            name: resource.name, kind: resource.mediaKind, url: resource.url,
            size: resource.size, mime: resource.mime ?? "", employee: resource.employee) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let created):
                    APIClient.shared.refreshResource(id: created.id) { r in
                        DispatchQueue.main.async {
                            switch r {
                            case .success:
                                self.notice("已喊员工刷新直链，换好新链接会自动进下载列表")
                                var res = created
                                res.expired = true
                                self.enqueue(resource: res)
                            case .failure(let e):
                                self.notice("刷新直链失败：" + e.message)
                            }
                        }
                    }
                case .failure(let e):
                    self.notice("登记资源失败：" + e.message)
                }
            }
        }
    }

    /// 点下载按钮时调。已经下完/正在下的不重复加。
    func enqueue(resource: WBResource) {
        // 历史拆出来的卡片没有正式资源 id，先登记再下载，换链才找得到人
        if resource.isLegacy {
            APIClient.shared.createResource(
                name: resource.name, kind: resource.mediaKind, url: resource.url,
                size: resource.size, mime: resource.mime ?? "", employee: resource.employee) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(var created):
                        created.expired = resource.isLinkExpired
                        if created.expired {
                            APIClient.shared.refreshResource(id: created.id) { _ in }
                            self.notice("旧链接失效，已喊员工换新，换好自动下载")
                        }
                        self.enqueue(resource: created)
                    case .failure(let e):
                        self.notice("加入下载失败：" + e.message)
                    }
                }
            }
            return
        }
        DispatchQueue.main.async {
            if let existing = self.items.first(where: { $0.resourceId == resource.id && !$0.resourceId.isEmpty }) {
                if existing.state == "done" {
                    self.notice("「\(existing.name)」已经下完了，在下载列表里")
                    return
                }
                if (existing.state == "downloading" || existing.state == "queued")
                    && self.activeItemId == existing.id {
                    self.notice("「\(existing.name)」已经在下载列表里排着了")
                    return
                }
                // 标着下载中/排队但其实没任务在跑（卡住了）：往下走重新排队自愈
                // 失败/暂停/等换链的：更新链接重新排队
                if let idx = self.items.firstIndex(where: { $0.id == existing.id }) {
                    if !resource.url.isEmpty && resource.url != self.items[idx].url {
                        self.items[idx].url = resource.url
                        // 链接换了，旧断点数据绑的是旧隧道地址，留着续传必报未知错误码-1，删掉从头下
                        try? FileManager.default.removeItem(
                            at: self.resumeDataURL(itemId: self.items[idx].id))
                        self.items[idx].progress = 0
                    }
                    if let t = resource.thumbUrl { self.items[idx].thumbUrl = t }
                    if let e = resource.expiresAt { self.items[idx].expiresAt = e }
                    self.items[idx].state = "queued"
                    self.items[idx].errorText = nil
                    self.saveAndNotify()
                    self.pumpQueue()
                    self.notice("已加入下载列表")
                    return
                }
            }
            let item = DownloadItem(
                id: UUID().uuidString,
                resourceId: resource.id,
                name: resource.name.isEmpty ? "未命名文件" : resource.name,
                kind: resource.mediaKind,
                url: resource.url,
                mime: resource.mime ?? "",
                size: resource.size,
                state: "queued",
                progress: 0,
                localFileName: nil,
                errorText: nil,
                createdTs: Date().timeIntervalSince1970,
                thumbUrl: resource.thumbUrl,
                expiresAt: resource.expiresAt)
            self.items.insert(item, at: 0)
            self.saveAndNotify()
            self.pumpQueue()
            self.notice("已加入下载列表，排队下载")
        }
    }

    func pause(itemId: String) {
        DispatchQueue.main.async {
            guard let idx = self.items.firstIndex(where: { $0.id == itemId }) else { return }
            if self.activeItemId == itemId, let task = self.activeTask {
                task.cancel { resumeData in
                    DispatchQueue.main.async {
                        if let data = resumeData {
                            try? data.write(to: self.resumeDataURL(itemId: itemId))
                        }
                        self.activeTask = nil
                        self.activeItemId = nil
                        if let i = self.items.firstIndex(where: { $0.id == itemId }),
                           self.items[i].state == "downloading" {
                            self.items[i].state = "paused"
                        }
                        self.saveAndNotify()
                        self.pumpQueue()
                    }
                }
            } else if self.items[idx].state == "queued" {
                self.items[idx].state = "paused"
                self.saveAndNotify()
            }
        }
    }

    func resume(itemId: String) {
        DispatchQueue.main.async {
            guard let idx = self.items.firstIndex(where: { $0.id == itemId }) else { return }
            if self.items[idx].state != "done"
                && self.activeItemId != itemId {
                self.items[idx].state = "queued"
                self.items[idx].errorText = nil
                self.saveAndNotify()
                self.pumpQueue()
            }
        }
    }

    func remove(itemId: String) {
        DispatchQueue.main.async {
            if self.activeItemId == itemId {
                self.activeTask?.cancel()
                self.activeTask = nil
                self.activeItemId = nil
            }
            if let item = self.items.first(where: { $0.id == itemId }),
               let fileName = item.localFileName {
                try? FileManager.default.removeItem(
                    at: self.downloadsDir.appendingPathComponent(fileName))
            }
            try? FileManager.default.removeItem(at: self.resumeDataURL(itemId: itemId))
            self.items.removeAll { $0.id == itemId }
            self.saveAndNotify()
            self.pumpQueue()
        }
    }

    func localURL(for item: DownloadItem) -> URL? {
        guard let fileName = item.localFileName else { return nil }
        let url = downloadsDir.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// 下完的图片/视频存相册
    func saveToAlbum(item: DownloadItem, completion: @escaping (Bool, String) -> Void) {
        guard let url = localURL(for: item) else {
            completion(false, "文件不在了，重新下载吧")
            return
        }
        PHPhotoLibrary.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    completion(false, "没给相册权限，去设置里打开相册权限")
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    if item.kind == "video" {
                        PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
                    } else {
                        PHAssetCreationRequest.creationRequestForAssetFromImage(atFileURL: url)
                    }
                }) { ok, error in
                    DispatchQueue.main.async {
                        completion(ok, ok ? "已存到相册" : "存相册失败：\(error?.localizedDescription ?? "")")
                    }
                }
            }
        }
    }

    // MARK: - 队列

    private func pumpQueue() {
        guard activeTask == nil else { return }
        // 排队顺序：先加的先下（items 是新在前，所以从尾巴找）
        guard let idx = items.lastIndex(where: { $0.state == "queued" }) else { return }
        startDownload(index: idx)
    }

    private func startDownload(index: Int) {
        var item = items[index]
        guard let req = ImageLoader.request(for: item.url) else {
            item.state = "failed"
            item.errorText = "链接格式不对，点继续重试"
            items[index] = item
            saveAndNotify()
            notice("「\(item.name)」下载失败：链接格式不对")
            pumpQueue()
            return
        }
        item.state = "downloading"
        item.errorText = nil
        items[index] = item

        let task: URLSessionDownloadTask
        if let resumeData = try? Data(contentsOf: resumeDataURL(itemId: item.id)),
           !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: req)
        }
        task.taskDescription = item.id
        activeTask = task
        activeItemId = item.id
        saveAndNotify()
        task.resume()
    }

    private func resumeDataURL(itemId: String) -> URL {
        return downloadsDir.appendingPathComponent(itemId + ".resume")
    }

    // MARK: - 链接过期换新

    /// 喊员工换链。只许在真过期（403/404/410 且 expires_at 已过/没给）时调。
    private func requestRefresh(item: DownloadItem) {
        guard !item.resourceId.isEmpty, !item.notYetExpired else { return }
        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            items[idx].state = "waiting"
            saveAndNotify()
        }
        notice("「\(item.name)」链接过期了，已喊员工换新链接，等一下")
        APIClient.shared.refreshResource(id: item.resourceId) { result in
            DispatchQueue.main.async {
                if case .success(let status) = result, status == "still_valid" {
                    // 服务器验过链接还能用，没派活：别等换链，直接接着下
                    if let idx = self.items.firstIndex(where: { $0.id == item.id }),
                       self.items[idx].state == "waiting" {
                        self.items[idx].state = "queued"
                        self.items[idx].errorText = nil
                        self.saveAndNotify()
                        self.notice("「\(item.name)」链接还能用，继续下载")
                        self.pumpQueue()
                    }
                }
                if case .failure = result {
                    if let idx = self.items.firstIndex(where: { $0.id == item.id }),
                       self.items[idx].state == "waiting" {
                        self.items[idx].state = "failed"
                        self.items[idx].errorText = "喊员工换链没喊成，点继续重试"
                        self.saveAndNotify()
                    }
                }
            }
        }
    }

    /// 收到 kind=resource_update 消息：原位更新链接，自动重试
    @objc private func resourceUpdated(_ note: Notification) {
        guard let resource = note.object as? WBResource, !resource.id.isEmpty else { return }
        DispatchQueue.main.async {
            var changed = false
            for i in self.items.indices where self.items[i].resourceId == resource.id {
                if !resource.url.isEmpty && resource.url != self.items[i].url {
                    self.items[i].url = resource.url
                    // 换了新隧道链接，旧断点数据作废，删掉免得续传报未知错误码-1
                    try? FileManager.default.removeItem(
                        at: self.resumeDataURL(itemId: self.items[i].id))
                    if self.items[i].state != "done" {
                        self.items[i].progress = 0
                    }
                    changed = true
                }
                if let t = resource.thumbUrl { self.items[i].thumbUrl = t }
                if let e = resource.expiresAt { self.items[i].expiresAt = e }
                if self.items[i].state == "waiting" || self.items[i].state == "failed" {
                    // 链接没换（同链接确认有效）就保留断点接着下；换了的上面已删旧断点
                    self.items[i].state = "queued"
                    self.items[i].errorText = nil
                    changed = true
                }
                if changed && self.items[i].state == "downloading"
                    && self.activeItemId == self.items[i].id {
                    // 正在下旧链接、员工换了新链接：停旧的，用新链接重新排队
                    self.activeTask?.cancel()
                    self.activeTask = nil
                    self.activeItemId = nil
                    self.items[i].state = "queued"
                    self.items[i].errorText = nil
                }
            }
            if changed {
                self.saveAndNotify()
                self.notice("员工换了新链接，继续下载")
                self.pumpQueue()
            }
        }
    }

    // MARK: - 持久化

    private func loadItems() {
        if let data = try? Data(contentsOf: storeFile),
           let list = try? JSONDecoder().decode([DownloadItem].self, from: data) {
            items = list
        }
    }

    private func saveAndNotify() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: storeFile)
        }
        NotificationCenter.default.post(name: .wbDownloadsChanged, object: nil)
    }

    private func notice(_ text: String) {
        NotificationCenter.default.post(name: .wbDownloadNotice, object: text)
    }
}

// MARK: - URLSessionDownloadDelegate

extension DownloadManager: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let itemId = downloadTask.taskDescription else { return }
        let knownSize = items.first(where: { $0.id == itemId })?.size ?? 0
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : knownSize
        let progress: Double = total > 0
            ? min(1, Double(totalBytesWritten) / Double(total)) : 0
        DispatchQueue.main.async {
            if let idx = self.items.firstIndex(where: { $0.id == itemId }) {
                // 进度变化不大就不刷，省电
                if abs(self.items[idx].progress - progress) > 0.01 || progress >= 1 {
                    self.items[idx].progress = progress
                    if self.items[idx].size <= 0 && totalBytesExpectedToWrite > 0 {
                        self.items[idx].size = totalBytesExpectedToWrite
                    }
                    self.saveAndNotify()
                }
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let itemId = downloadTask.taskDescription else { return }
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        // 先把临时文件挪出来（这个回调返回后系统就删了）
        let tmpCopy = downloadsDir.appendingPathComponent(itemId + ".tmp")
        try? FileManager.default.removeItem(at: tmpCopy)
        do {
            try FileManager.default.moveItem(at: location, to: tmpCopy)
        } catch {
            DispatchQueue.main.async {
                self.finishWithFailure(itemId: itemId, errorText: "保存文件失败")
            }
            return
        }
        DispatchQueue.main.async {
            guard let idx = self.items.firstIndex(where: { $0.id == itemId }) else {
                try? FileManager.default.removeItem(at: tmpCopy)
                return
            }
            if code < 200 || code >= 300 {
                try? FileManager.default.removeItem(at: tmpCopy)
                // 只有 403/404/410 才可能是链接过期；expires_at 没到更不许说过期
                let expiredCodes = [403, 404, 410]
                if expiredCodes.contains(code) && !self.items[idx].notYetExpired {
                    self.finishWithFailure(
                        itemId: itemId,
                        errorText: "链接过期（服务器返回 \(code)）",
                        linkExpired: true)
                } else if expiredCodes.contains(code) {
                    self.finishWithFailure(
                        itemId: itemId,
                        errorText: "服务器返回 \(code)，链接还没到过期时间，点继续重试",
                        linkExpired: false)
                } else {
                    self.finishWithFailure(
                        itemId: itemId,
                        errorText: "服务器返回 \(code)，点继续重试",
                        linkExpired: false)
                }
                return
            }
            let safeName = self.items[idx].name
                .replacingOccurrences(of: "/", with: "_")
            let fileName = itemId + "-" + safeName
            let dest = self.downloadsDir.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: tmpCopy, to: dest)
            } catch {
                self.finishWithFailure(itemId: itemId, errorText: "保存文件失败")
                return
            }
            self.items[idx].state = "done"
            self.items[idx].progress = 1
            self.items[idx].localFileName = fileName
            self.items[idx].errorText = nil
            if self.activeItemId == itemId {
                self.activeTask = nil
                self.activeItemId = nil
            }
            try? FileManager.default.removeItem(at: self.resumeDataURL(itemId: itemId))
            self.saveAndNotify()
            self.notice("「\(self.items[idx].name)」下完了")
            self.pumpQueue()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let itemId = task.taskDescription else { return }
        guard let error = error else { return }   // 成功在 didFinishDownloadingTo 处理
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled {
            return   // 暂停/删除主动取消的，pause() 里已经处理了
        }
        if ns.code == NSURLErrorUnknown {
            // 未知错误码-1：多半是断点数据跟当前链接对不上（旧隧道链接的断点
            // 拿来续新链接，或服务器没给校验头）。清掉断点自动从头重下，
            // 不把「未知错误」甩给老板。清过一次还报-1就不再自动重试，防死循环。
            let resumeFile = resumeDataURL(itemId: itemId)
            if FileManager.default.fileExists(atPath: resumeFile.path) {
                try? FileManager.default.removeItem(at: resumeFile)
                DispatchQueue.main.async {
                    if self.activeItemId == itemId {
                        self.activeTask = nil
                        self.activeItemId = nil
                    }
                    if let idx = self.items.firstIndex(where: { $0.id == itemId }) {
                        self.items[idx].state = "queued"
                        self.items[idx].progress = 0
                        self.items[idx].errorText = nil
                        self.saveAndNotify()
                        self.notice("「\(self.items[idx].name)」断点对不上，已自动重新下载")
                    }
                    self.pumpQueue()
                }
                return
            }
        }
        // 失败先清断点自动从头重试一次（隧道链接/校验头对不上最常见），
        // 重试过还失败才报真实原因。用 errorText 标记重试过，防死循环。
        let alreadyRetried = items.first(where: { $0.id == itemId })?.errorText == "auto-retry"
        if !alreadyRetried {
            try? FileManager.default.removeItem(at: resumeDataURL(itemId: itemId))
            DispatchQueue.main.async {
                if self.activeItemId == itemId {
                    self.activeTask = nil
                    self.activeItemId = nil
                }
                if let idx = self.items.firstIndex(where: { $0.id == itemId }),
                   self.items[idx].state == "downloading" {
                    self.items[idx].state = "queued"
                    self.items[idx].progress = 0
                    self.items[idx].errorText = "auto-retry"
                    self.saveAndNotify()
                    self.notice("「\(self.items[idx].name)」下载断了，自动重新下载")
                }
                self.pumpQueue()
            }
            return
        }
        if let data = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? data.write(to: resumeDataURL(itemId: itemId))
        }
        DispatchQueue.main.async {
            // 网络层错误（超时/断网/隧道抖动等）不是链接过期，显示真实原因
            self.finishWithFailure(
                itemId: itemId,
                errorText: "\(error.localizedDescription)（错误码 \(ns.code)），点继续重试",
                linkExpired: false)
        }
    }

    private func finishWithFailure(itemId: String, errorText: String,
                                   linkExpired: Bool = false) {
        if activeItemId == itemId {
            activeTask = nil
            activeItemId = nil
        }
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else {
            pumpQueue()
            return
        }
        items[idx].errorText = errorText
        let item = items[idx]
        if linkExpired && !item.notYetExpired {
            // 真过期才喊员工换链，等 resource_update 回来自动重试；
            // 旧 resumeData 对新链接没用，删掉免得续传串文件
            try? FileManager.default.removeItem(at: resumeDataURL(itemId: itemId))
            saveAndNotify()
            requestRefresh(item: item)
        } else {
            // 其他失败：状态 failed，显示真实原因，点继续重试，不喊换链、不报过期
            items[idx].state = "failed"
            saveAndNotify()
            notice("「\(item.name)」下载失败：\(errorText)")
        }
        pumpQueue()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            if let handler = (UIApplication.shared.delegate as? AppDelegate)?
                .backgroundSessionCompletionHandler {
                handler()
                (UIApplication.shared.delegate as? AppDelegate)?
                    .backgroundSessionCompletionHandler = nil
            }
        }
    }
}
