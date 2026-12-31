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
    var segmentCount: Int? = nil // 多线程分段数（-1=服务器不支持分段，别再试）
    var segmentSize: Int64? = nil
    var segmentTotal: Int64? = nil

    /// expires_at 还没到：不许判断成链接过期
    var notYetExpired: Bool {
        guard let v = expiresAt, v > 0 else { return false }
        let sec = v > 10_000_000_000 ? v / 1000.0 : v
        return Date().timeIntervalSince1970 < sec
    }

    var stateText: String {
        switch state {
        case "queued": return "排队中"
        case "downloading":
            let multi = (segmentCount ?? 0) > 1 ? " · 多线程" : ""
            return "下载中 \(Int(progress * 100))%\(multi)"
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

    // 多线程分段下载：一个文件内部分成几段同时下（Range 请求），
    // 下载列表里还是一个条目、一条进度；每段下到各自的 .part 文件，
    // 暂停就停任务留着 .part，继续时每段从自己下到的位置接着下，
    // 全下完按顺序拼成完整文件。服务器不支持 Range 就退回单线程。
    private final class SegmentContext {
        let itemId: String
        let index: Int
        let start: Int64
        let end: Int64          // 含
        var received: Int64     // 这一段已下字节（含暂停前留下的）
        var retries = 0
        var badStatus: Int? = nil
        var handle: FileHandle? = nil
        var task: URLSessionDataTask? = nil
        init(itemId: String, index: Int, start: Int64, end: Int64, received: Int64) {
            self.itemId = itemId; self.index = index
            self.start = start; self.end = end; self.received = received
        }
        var expected: Int64 { end - start + 1 }
    }
    private var segmentTasks: [Int: SegmentContext] = [:]  // taskIdentifier -> 段
    private var segmentItemId: String? = nil
    private var segmentCancelled = false
    private var probeTask: URLSessionDataTask? = nil
    private var lastSegmentProgressAt = Date.distantPast
    private static let segmentThreshold: Int64 = 8 * 1024 * 1024
    private static let segmentParallel = 4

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

    /// 只刷新直链：喊员工换新链接，换好原位显示/播放。
    /// 绝不进下载列表——只有老板点下载按钮才下载。
    func refreshOnly(resource: WBResource) {
        if resource.isLegacy {
            refreshLegacy(resource: resource)
            return
        }
        APIClient.shared.refreshResource(id: resource.id) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let status):
                    self.notice(status == "still_valid"
                        ? "链接还能用，不用换"
                        : "已喊员工刷新直链，换好就能看/播，不会自动下载")
                case .failure(let e):
                    self.notice("刷新直链失败：" + e.message)
                }
            }
        }
    }

    /// 历史旧链接只刷新：登记成正式资源喊员工换链，换好原位显示/播放，不下载。
    func refreshLegacy(resource: WBResource) {
        APIClient.shared.createResource(
            name: resource.name, kind: resource.mediaKind, url: resource.url,
            size: resource.size, mime: resource.mime ?? "", employee: resource.employee) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let created):
                    // 告诉聊天页：这张旧卡对应正式资源 id，换链回来才能原位更新显示
                    NotificationCenter.default.post(
                        name: .wbLegacyResourceRegistered, object: created,
                        userInfo: ["legacyId": resource.id])
                    APIClient.shared.refreshResource(id: created.id) { r in
                        DispatchQueue.main.async {
                            switch r {
                            case .success:
                                self.notice("已喊员工刷新直链，换好就能看/播，不会自动下载")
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
                            self.notice("已加入下载列表，旧链接失效已喊员工换新，换好自动下")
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
                    && (self.activeItemId == existing.id || self.segmentItemId == existing.id) {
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
                        self.clearParts(itemId: self.items[idx].id)
                        self.items[idx].segmentCount = nil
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
            if self.segmentItemId == itemId {
                // 多线程暂停：停掉各段任务，.part 文件留着，继续时各段接着下
                self.cancelSegments()
                if let i = self.items.firstIndex(where: { $0.id == itemId }),
                   self.items[i].state == "downloading" {
                    self.items[i].state = "paused"
                }
                self.saveAndNotify()
                self.pumpQueue()
                return
            }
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
                && self.activeItemId != itemId && self.segmentItemId != itemId {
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
            if self.segmentItemId == itemId {
                self.cancelSegments()
            }
            if let item = self.items.first(where: { $0.id == itemId }),
               let fileName = item.localFileName {
                try? FileManager.default.removeItem(
                    at: self.downloadsDir.appendingPathComponent(fileName))
            }
            try? FileManager.default.removeItem(at: self.resumeDataURL(itemId: itemId))
            self.clearParts(itemId: itemId)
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
        guard activeTask == nil, segmentItemId == nil else { return }
        // 排队顺序：先加的先下（items 是新在前，所以从尾巴找）
        guard let idx = items.lastIndex(where: { $0.state == "queued" }) else { return }
        startDownload(index: idx)
    }

    private func startDownload(index: Int) {
        let item = items[index]
        // 大文件走多线程分段；大小不知道的视频/文件先探一下总大小和 Range 支持
        if item.segmentCount != -1 {
            if item.size >= Self.segmentThreshold {
                startSegmented(index: index)
                return
            }
            if item.size <= 0 && (item.kind == "video" || item.kind == "file") {
                probeSize(index: index)
                return
            }
        }
        startSingleDownload(index: index)
    }

    private func startSingleDownload(index: Int) {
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


    // MARK: - 多线程分段下载

    private func partURL(itemId: String, index: Int) -> URL {
        return downloadsDir.appendingPathComponent("\(itemId).part\(index)")
    }

    private func partSize(itemId: String, index: Int) -> Int64 {
        let path = partURL(itemId: itemId, index: index).path
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func clearParts(itemId: String) {
        for i in 0..<16 {
            try? FileManager.default.removeItem(at: partURL(itemId: itemId, index: i))
        }
    }

    /// 停掉所有分段任务（暂停/删除/换链/退回单线程时用），.part 文件不动
    private func cancelSegments() {
        segmentCancelled = true
        probeTask?.cancel()
        probeTask = nil
        for (_, ctx) in segmentTasks {
            ctx.task?.cancel()
            ctx.handle?.closeFile()
            ctx.handle = nil
        }
        segmentTasks.removeAll()
        segmentItemId = nil
    }

    /// 大小未知：Range 要 1 字节探总大小，探到大文件就分段，不行就单线程
    private func probeSize(index: Int) {
        var item = items[index]
        guard var req = ImageLoader.request(for: item.url) else {
            startSingleDownload(index: index)
            return
        }
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        item.state = "downloading"
        item.errorText = nil
        items[index] = item
        segmentItemId = item.id
        segmentCancelled = false
        saveAndNotify()
        let itemId = item.id
        let task = session.dataTask(with: req) { _, response, _ in
            let http = response as? HTTPURLResponse
            var total: Int64 = 0
            if http?.statusCode == 206,
               let range = http?.value(forHTTPHeaderField: "Content-Range"),
               let slash = range.lastIndex(of: "/") {
                total = Int64(range[range.index(after: slash)...]) ?? 0
            }
            DispatchQueue.main.async {
                guard self.segmentItemId == itemId, !self.segmentCancelled else { return }
                self.probeTask = nil
                self.segmentItemId = nil
                guard let idx = self.items.firstIndex(where: { $0.id == itemId }),
                      self.items[idx].state == "downloading" else {
                    self.pumpQueue()
                    return
                }
                if total >= Self.segmentThreshold {
                    self.items[idx].size = total
                    self.startSegmented(index: idx)
                } else {
                    if total > 0 { self.items[idx].size = total }
                    self.items[idx].segmentCount = -1
                    self.startSingleDownload(index: idx)
                }
            }
        }
        probeTask = task
        task.resume()
    }

    private func startSegmented(index: Int) {
        var item = items[index]
        guard ImageLoader.request(for: item.url) != nil else {
            item.state = "failed"
            item.errorText = "链接格式不对，点继续重试"
            items[index] = item
            saveAndNotify()
            pumpQueue()
            return
        }
        let total = item.size
        let count = Self.segmentParallel
        let segSize = (total + Int64(count) - 1) / Int64(count)
        // 分段方案变了（换链/大小变了）旧 .part 对不上，清掉重来
        if item.segmentTotal != total || item.segmentSize != segSize
            || item.segmentCount != count {
            clearParts(itemId: item.id)
            item.segmentCount = count
            item.segmentSize = segSize
            item.segmentTotal = total
        }
        item.state = "downloading"
        item.errorText = nil
        items[index] = item
        segmentItemId = item.id
        segmentCancelled = false
        segmentTasks.removeAll()
        saveAndNotify()
        notice("「\(item.name)」多线程下载中（\(count) 段）")
        for i in 0..<count {
            launchSegment(item: item, index: i, segSize: segSize, total: total, retries: 0)
        }
        checkSegmentsDone(itemId: item.id)
    }

    private func launchSegment(item: DownloadItem, index i: Int,
                               segSize: Int64, total: Int64, retries: Int) {
        let start = Int64(i) * segSize
        let end = min(total - 1, start + segSize - 1)
        var have = partSize(itemId: item.id, index: i)
        if have > end - start + 1 {
            try? FileManager.default.removeItem(at: partURL(itemId: item.id, index: i))
            have = 0
        }
        if have == end - start + 1 { return }  // 这段下完了
        guard var req = ImageLoader.request(for: item.url) else { return }
        req.setValue("bytes=\(start + have)-\(end)", forHTTPHeaderField: "Range")
        let ctx = SegmentContext(itemId: item.id, index: i,
                                 start: start, end: end, received: have)
        ctx.retries = retries
        let part = partURL(itemId: item.id, index: i)
        if !FileManager.default.fileExists(atPath: part.path) {
            FileManager.default.createFile(atPath: part.path, contents: nil)
        }
        ctx.handle = try? FileHandle(forWritingTo: part)
        ctx.handle?.seekToEndOfFile()
        let task = session.dataTask(with: req)
        task.taskDescription = item.id
        ctx.task = task
        segmentTasks[task.taskIdentifier] = ctx
        task.resume()
    }

    private func segmentProgress(itemId: String) {
        if Date().timeIntervalSince(lastSegmentProgressAt) < 0.5 { return }
        lastSegmentProgressAt = Date()
        guard let idx = items.firstIndex(where: { $0.id == itemId }),
              let total = items[idx].segmentTotal, total > 0,
              let count = items[idx].segmentCount, count > 0 else { return }
        var done: Int64 = 0
        for i in 0..<count { done += partSize(itemId: itemId, index: i) }
        let progress = min(1, Double(done) / Double(total))
        if abs(items[idx].progress - progress) > 0.005 || progress >= 1 {
            items[idx].progress = progress
            saveAndNotify()
        }
    }

    /// 各段都下完就拼文件
    private func checkSegmentsDone(itemId: String) {
        guard segmentItemId == itemId, segmentTasks.isEmpty,
              let idx = items.firstIndex(where: { $0.id == itemId }),
              let total = items[idx].segmentTotal,
              let count = items[idx].segmentCount, count > 0,
              let segSize = items[idx].segmentSize else { return }
        for i in 0..<count {
            let start = Int64(i) * segSize
            let end = min(total - 1, start + segSize - 1)
            if partSize(itemId: itemId, index: i) != end - start + 1 { return }
        }
        // 按顺序拼
        let merged = downloadsDir.appendingPathComponent(itemId + ".merged")
        try? FileManager.default.removeItem(at: merged)
        FileManager.default.createFile(atPath: merged.path, contents: nil)
        guard let out = try? FileHandle(forWritingTo: merged) else {
            segmentFailed(itemId: itemId, errorText: "保存文件失败，点继续重试")
            return
        }
        var ok = true
        for i in 0..<count {
            // 分块拼，别把几百 MB 一次读进内存
            guard let inp = try? FileHandle(forReadingFrom: partURL(itemId: itemId, index: i)) else {
                ok = false; break
            }
            while true {
                let chunk = inp.readData(ofLength: 1024 * 1024)
                if chunk.isEmpty { break }
                out.write(chunk)
            }
            inp.closeFile()
        }
        out.closeFile()
        let mergedSize = (try? FileManager.default
            .attributesOfItem(atPath: merged.path))?[.size] as? NSNumber
        guard ok, mergedSize?.int64Value == total else {
            try? FileManager.default.removeItem(at: merged)
            segmentFailed(itemId: itemId, errorText: "拼文件对不上大小，点继续重试")
            return
        }
        let safeName = items[idx].name.replacingOccurrences(of: "/", with: "_")
        let fileName = itemId + "-" + safeName
        let dest = downloadsDir.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: merged, to: dest)
        } catch {
            segmentFailed(itemId: itemId, errorText: "保存文件失败，点继续重试")
            return
        }
        clearParts(itemId: itemId)
        try? FileManager.default.removeItem(at: resumeDataURL(itemId: itemId))
        segmentItemId = nil
        items[idx].state = "done"
        items[idx].progress = 1
        items[idx].localFileName = fileName
        items[idx].errorText = nil
        saveAndNotify()
        notice("「\(items[idx].name)」下完了")
        pumpQueue()
    }

    private func segmentFailed(itemId: String, errorText: String,
                               linkExpired: Bool = false) {
        cancelSegments()
        finishWithFailure(itemId: itemId, errorText: errorText,
                          linkExpired: linkExpired)
    }

    /// 服务器不支持 Range（回 200 整文件）：退回单线程，别把整文件写进分段
    private func segmentFallbackToSingle(itemId: String) {
        cancelSegments()
        clearParts(itemId: itemId)
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else {
            pumpQueue()
            return
        }
        items[idx].segmentCount = -1
        items[idx].progress = 0
        notice("「\(items[idx].name)」服务器不支持分段，单线程下载")
        startSingleDownload(index: idx)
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
                    self.clearParts(itemId: self.items[i].id)
                    self.items[i].segmentCount = nil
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
                if changed && self.items[i].state == "downloading"
                    && self.segmentItemId == self.items[i].id {
                    self.cancelSegments()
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

extension DownloadManager: URLSessionDownloadDelegate, URLSessionDataDelegate {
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


    // MARK: - 分段下载的 data 回调

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let ctx = segmentTasks[dataTask.taskIdentifier] else {
            completionHandler(.allow)
            return
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 206 {
            completionHandler(.allow)
        } else {
            // 200=服务器不支持 Range 回整文件；403/404/410=链接可能过期；
            // 其他=真错误。都先取消，didComplete 里统一处理。
            ctx.badStatus = code
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive data: Data) {
        guard let ctx = segmentTasks[dataTask.taskIdentifier] else { return }
        ctx.handle?.write(data)
        ctx.received += Int64(data.count)
        let itemId = ctx.itemId
        DispatchQueue.main.async { self.segmentProgress(itemId: itemId) }
    }

    private func segmentTaskCompleted(task: URLSessionTask, error: Error?) {
        guard let ctx = segmentTasks.removeValue(forKey: task.taskIdentifier) else { return }
        ctx.handle?.closeFile()
        ctx.handle = nil
        if segmentCancelled || segmentItemId != ctx.itemId { return }
        let itemId = ctx.itemId
        if let code = ctx.badStatus {
            if code == 200 {
                segmentFallbackToSingle(itemId: itemId)
            } else if [403, 404, 410].contains(code),
                      let item = items.first(where: { $0.id == itemId }),
                      !item.notYetExpired {
                segmentFailed(itemId: itemId,
                              errorText: "链接过期（服务器返回 \(code)）",
                              linkExpired: true)
            } else {
                segmentFailed(itemId: itemId,
                              errorText: "服务器返回 \(code)，点继续重试")
            }
            return
        }
        let have = partSize(itemId: itemId, index: ctx.index)
        if error == nil && have == ctx.expected {
            segmentProgress(itemId: itemId)
            checkSegmentsDone(itemId: itemId)
            return
        }
        // 这段断了/没下满：单独重试这一段（最多 3 次），其他段不受影响
        if ctx.retries < 3,
           let idx = items.firstIndex(where: { $0.id == itemId }),
           let segSize = items[idx].segmentSize,
           let total = items[idx].segmentTotal {
            let item = items[idx]
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard self.segmentItemId == itemId, !self.segmentCancelled else { return }
                self.launchSegment(item: item, index: ctx.index,
                                   segSize: segSize, total: total,
                                   retries: ctx.retries + 1)
            }
            return
        }
        let msg = error?.localizedDescription ?? "分段没下完整"
        segmentFailed(itemId: itemId, errorText: "\(msg)，点继续重试")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        // 分段任务走自己的完成处理
        if segmentTasks[task.taskIdentifier] != nil {
            DispatchQueue.main.async {
                self.segmentTaskCompleted(task: task, error: error)
            }
            return
        }
        guard task is URLSessionDownloadTask,
              let itemId = task.taskDescription else { return }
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
        if segmentItemId == itemId {
            cancelSegments()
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
