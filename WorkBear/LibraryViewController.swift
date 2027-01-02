import UIKit
import AVFoundation
import CoreImage

/// 资源库：电影网站式海报墙，一页 15 个（3 列 × 5 行），上一页/下一页，
/// 搜索标题，筛选日期/片商/分类，封面上显示片子时长，铅笔编辑
/// 封面（相册自己换）/标题/分类/片商/日期。
/// 只收群里成员登记时带 in_library 标记的成人影片，普通视频不进库。
/// 点海报走现有播放器：隧道直链播、能拖进度、能下载，链接失效走
/// 现有换链逻辑（一分钟催办、原位换链），资源库里接着播。
final class LibraryViewController: UIViewController,
    UICollectionViewDataSource, UICollectionViewDelegateFlowLayout,
    UISearchBarDelegate {

    private let searchBar = UISearchBar()
    private let dateButton = UIButton(type: .system)
    private let studioButton = UIButton(type: .system)
    private let categoryButton = UIButton(type: .system)
    private var collectionView: UICollectionView!
    private let emptyLabel = UILabel()
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let pageLabel = UILabel()

    private var items: [WBResource] = []
    private var page = 1
    private var pages = 1
    private var total = 0
    private var query = ""
    private var studio = ""
    private var category = ""
    private var dateRange = ""        // "" / 近7天 / 近30天 / 近90天
    private var sortOld = false
    private var studios: [String] = []
    private var categories: [String] = []
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "资源库"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "贴链接", style: .plain, target: self,
            action: #selector(addLinkTapped))
        view.backgroundColor = UIColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)

        searchBar.placeholder = "搜索标题"
        searchBar.delegate = self
        searchBar.returnKeyType = .search
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        let filterRow = UIStackView(arrangedSubviews: [dateButton, studioButton, categoryButton])
        filterRow.axis = .horizontal
        filterRow.distribution = .fillEqually
        filterRow.spacing = 8
        filterRow.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(filterRow)
        for (btn, action) in [(dateButton, #selector(dateTapped)),
                              (studioButton, #selector(studioTapped)),
                              (categoryButton, #selector(categoryTapped))] {
            btn.backgroundColor = .white
            btn.layer.cornerRadius = 8
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 14)
            btn.setTitleColor(UIColor.darkGray, for: .normal)
            btn.addTarget(self, action: action, for: .touchUpInside)
        }
        updateFilterTitles()

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(LibraryPosterCell.self,
                                forCellWithReuseIdentifier: LibraryPosterCell.reuseId)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        emptyLabel.text = "资源库还没有影片\n员工发成人影片登记带标记会自动进库\n群里长按视频卡也能加进来"
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.font = UIFont.systemFont(ofSize: 15)
        emptyLabel.textColor = UIColor.gray
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        // 分页：一页 15 个，上一页 / 第几页共几页 / 下一页
        let pageBar = UIView()
        pageBar.backgroundColor = .white
        pageBar.layer.shadowColor = UIColor.black.cgColor
        pageBar.layer.shadowOpacity = 0.08
        pageBar.layer.shadowOffset = CGSize(width: 0, height: -1)
        pageBar.layer.shadowRadius = 3
        pageBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageBar)

        prevButton.setTitle("上一页", for: .normal)
        nextButton.setTitle("下一页", for: .normal)
        for btn in [prevButton, nextButton] {
            btn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
            btn.setTitleColor(WBColor.accent, for: .normal)
            btn.setTitleColor(UIColor.lightGray, for: .disabled)
            btn.translatesAutoresizingMaskIntoConstraints = false
            pageBar.addSubview(btn)
        }
        prevButton.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
        pageLabel.font = UIFont.systemFont(ofSize: 15)
        pageLabel.textColor = UIColor.darkGray
        pageLabel.textAlignment = .center
        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        pageBar.addSubview(pageLabel)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            filterRow.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 6),
            filterRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            filterRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            filterRow.heightAnchor.constraint(equalToConstant: 36),

            collectionView.topAnchor.constraint(equalTo: filterRow.bottomAnchor, constant: 4),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: pageBar.topAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: collectionView.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30),

            pageBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pageBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            // 不能用 height = safeArea.height + 52：safeArea 高度本身随
            // pageBar 高度变，约束自相矛盾，分页条会撑满下半屏把海报墙
            // 挤没（2027-01-02 老板截图：2 部在库但啥也不显示）。
            // 改成按钮底边贴安全区底边，高度由按钮撑出来。
            prevButton.bottomAnchor.constraint(
                equalTo: pageBar.safeAreaLayoutGuide.bottomAnchor, constant: -6),

            prevButton.leadingAnchor.constraint(equalTo: pageBar.leadingAnchor, constant: 16),
            prevButton.topAnchor.constraint(equalTo: pageBar.topAnchor, constant: 6),
            prevButton.heightAnchor.constraint(equalToConstant: 40),
            prevButton.widthAnchor.constraint(equalToConstant: 80),

            nextButton.trailingAnchor.constraint(equalTo: pageBar.trailingAnchor, constant: -16),
            nextButton.topAnchor.constraint(equalTo: pageBar.topAnchor, constant: 6),
            nextButton.heightAnchor.constraint(equalToConstant: 40),
            nextButton.widthAnchor.constraint(equalToConstant: 80),

            pageLabel.centerXAnchor.constraint(equalTo: pageBar.centerXAnchor),
            pageLabel.centerYAnchor.constraint(equalTo: prevButton.centerYAnchor)
        ])

        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        load()   // 编辑回来、群里刚加进来的都要刷新；空库时也要拉，不然加了还显示空
    }

    private func updateFilterTitles() {
        let dateText = sortOld ? "旧到新" : (dateRange.isEmpty ? "日期" : dateRange)
        dateButton.setTitle(dateText + " ▾", for: .normal)
        studioButton.setTitle((studio.isEmpty ? "片商" : studio) + " ▾", for: .normal)
        categoryButton.setTitle((category.isEmpty ? "分类" : category) + " ▾", for: .normal)
    }

    private func load() {
        if loading { return }
        loading = true
        APIClient.shared.fetchLibrary(query: query, studio: studio, category: category,
                                      dateRange: dateRange, sortOld: sortOld, page: page) {
            [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loading = false
                switch result {
                case .success(let r):
                    self.items = r.items
                    self.total = r.total
                    self.page = r.page
                    self.pages = r.pages
                    if !r.studios.isEmpty { self.studios = r.studios }
                    if !r.categories.isEmpty { self.categories = r.categories }
                    self.collectionView.reloadData()
                    self.collectionView.setContentOffset(.zero, animated: false)
                    self.emptyLabel.isHidden = !r.items.isEmpty
                    self.pageLabel.text = "第\(r.page)页 / 共\(r.pages)页（\(r.total)部）"
                    self.prevButton.isEnabled = r.page > 1
                    self.nextButton.isEnabled = r.page < r.pages
                case .failure(let e):
                    self.wbAlert("资源库没拉到", e.message)
                }
            }
        }
    }

    @objc private func prevTapped() {
        if page > 1 { page -= 1; load() }
    }

    @objc private func nextTapped() {
        if page < pages { page += 1; load() }
    }

    // MARK: - 搜索 / 筛选

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        query = (searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        page = 1
        searchBar.resignFirstResponder()
        load()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty && !query.isEmpty {
            query = ""
            page = 1
            load()
        }
    }

    private func pickOption(title: String, options: [String], source: UIView,
                            choose: @escaping (String) -> Void) {
        let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for opt in options {
            sheet.addAction(UIAlertAction(title: opt, style: .default) { _ in choose(opt) })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = source
            pop.sourceRect = source.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func dateTapped() {
        pickOption(title: "日期", options: ["全部日期（新到旧）", "近7天", "近30天", "近90天", "旧到新"],
                   source: dateButton) { [weak self] opt in
            guard let self = self else { return }
            self.sortOld = (opt == "旧到新")
            self.dateRange = opt.hasPrefix("近") ? opt : ""
            self.page = 1
            self.updateFilterTitles()
            self.load()
        }
    }

    @objc private func studioTapped() {
        pickOption(title: "片商", options: ["全部片商"] + studios,
                   source: studioButton) { [weak self] opt in
            guard let self = self else { return }
            self.studio = opt == "全部片商" ? "" : opt
            self.page = 1
            self.updateFilterTitles()
            self.load()
        }
    }

    @objc private func categoryTapped() {
        pickOption(title: "分类", options: ["全部分类"] + categories,
                   source: categoryButton) { [weak self] opt in
            guard let self = self else { return }
            self.category = opt == "全部分类" ? "" : opt
            self.page = 1
            self.updateFilterTitles()
            self.load()
        }
    }

    // MARK: - 海报墙

    func collectionView(_ collectionView: UICollectionView,
                        numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = (collectionView.bounds.width - 24 - 16) / 3
        return CGSize(width: w, height: w * 1.32 + 58)
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: LibraryPosterCell.reuseId, for: indexPath) as! LibraryPosterCell
        let item = items[indexPath.item]
        cell.configure(item: item)
        cell.onEdit = { [weak self] in
            let vc = LibraryEditViewController(item: item, studios: self?.studios ?? [], categories: self?.categories ?? [])
            self?.navigationController?.pushViewController(vc, animated: true)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        didSelectItemAt indexPath: IndexPath) {
        play(item: items[indexPath.item])
    }

    /// 贴 xhamster 等原站页面链接直接进库：只存页面地址，
    /// 点播时实时现抓直链嵌入播放，不下载、不走员工隧道。
    @objc private func addLinkTapped() {
        let alert = UIAlertController(
            title: "贴影片链接进资源库",
            message: "贴 xhamster 等原站页面链接。库里只存页面地址，点海报时实时现抓直链在 App 里播，直链过期也不怕。",
            preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "https://xhamster.com/videos/…"
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
            tf.text = UIPasteboard.general.string?.contains("http") == true
                ? UIPasteboard.general.string : nil
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "加进资源库", style: .default) { [weak self] _ in
            let raw = (alert.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let self = self, let u = URL(string: raw),
                  let host = u.host?.lowercased(),
                  Message.isVideoPageLink(host: host, path: u.path) else {
                self?.wbAlert("链接不对", "要贴 xhamster 这类影片页面链接，不是直链文件也不是普通网页")
                return
            }
            self.wbToast("正在抓片名封面…")
            WBVideoLinkResolver.resolveInfo(pageURL: raw) { [weak self] info in
                guard let self = self else { return }
                let slug = u.path.split(separator: "/").last.map(String.init) ?? "影片"
                let title = info.title.isEmpty
                    ? slug.replacingOccurrences(of: "-", with: " ") : info.title
                var extra: [String: Any] = ["in_library": true, "title": title,
                                            "studio": "xHamster"]
                if !info.cover.isEmpty {
                    extra["cover_url"] = info.cover
                    extra["thumb_url"] = info.cover
                }
                if let d = info.durationSec, d > 0 { extra["duration_sec"] = d }
                APIClient.shared.createResource(
                    name: title, kind: "link", url: raw, size: 0,
                    mime: "text/html", extra: extra) { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success:
                            self.wbToast("加进资源库了，点海报实时现抓播放")
                            self.page = 1
                            self.load()
                        case .failure(let e):
                            self.wbAlert("没加成", e.message)
                        }
                    }
                }
            }
        })
        present(alert, animated: true)
    }

    /// 点海报播放：隧道片走现有播放器；xhamster 等原站片实时现抓直链嵌入播。
    private func play(item: WBResource) {
        if item.mediaKind == "link" && item.isVideoPageLink {
            wbToast("正在抓新直链…")
            WBVideoLinkResolver.resolve(pageURL: item.url) { [weak self] direct in
                guard let self = self else { return }
                if let direct = direct, !direct.isEmpty {
                    var video = item
                    video.kind = "video"
                    video.mime = "video/mp4"
                    video.url = direct
                    video.pageUrl = item.url
                    self.presentViewer(video)
                } else if let url = URL(string: item.url) {
                    self.wbToast("直链没抓到，去原站看")
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
            return
        }
        var video = item
        if video.mediaKind != "video" {
            video.kind = "video"
            video.mime = "video/mp4"
        }
        presentViewer(video)
    }

    private func presentViewer(_ video: WBResource) {
        let viewer = MediaViewerViewController(resources: [video], startIndex: 0)
        viewer.modalPresentationStyle = .fullScreen
        view.endEditing(true)
        var top: UIViewController = self
        while let presented = top.presentedViewController { top = presented }
        top.present(viewer, animated: true, completion: nil)
    }
}

// MARK: - 海报卡

final class LibraryPosterCell: UICollectionViewCell {
    static let reuseId = "LibraryPosterCell"
    var onEdit: (() -> Void)?

    private let poster = UIImageView()
    private let durationLabel = UILabel()
    private let editButton = UIButton(type: .custom)
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private var posterURL: String? = nil

    override init(frame: CGRect) {
        super.init(frame: frame)
        poster.backgroundColor = UIColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1)
        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = 8
        poster.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(poster)

        // 封面上显示片子时间（右下角黑底白字）
        durationLabel.font = UIFont.boldSystemFont(ofSize: 12)
        durationLabel.textColor = .white
        durationLabel.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        durationLabel.layer.cornerRadius = 4
        durationLabel.layer.masksToBounds = true
        durationLabel.textAlignment = .center
        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        poster.addSubview(durationLabel)

        // 右上角小铅笔：编辑封面/标题/分类/片商/日期
        editButton.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        editButton.layer.cornerRadius = 14
        editButton.setImage(UIImage(systemName: "pencil"), for: .normal)
        editButton.tintColor = .white
        editButton.translatesAutoresizingMaskIntoConstraints = false
        editButton.addTarget(self, action: #selector(editTapped), for: .touchUpInside)
        contentView.addSubview(editButton)

        titleLabel.font = UIFont.systemFont(ofSize: 13)
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        subLabel.font = UIFont.systemFont(ofSize: 11)
        subLabel.textColor = UIColor.gray
        subLabel.numberOfLines = 1
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(subLabel)

        NSLayoutConstraint.activate([
            poster.topAnchor.constraint(equalTo: contentView.topAnchor),
            poster.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            poster.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            poster.heightAnchor.constraint(equalTo: poster.widthAnchor, multiplier: 1.32),

            durationLabel.trailingAnchor.constraint(equalTo: poster.trailingAnchor, constant: -5),
            durationLabel.bottomAnchor.constraint(equalTo: poster.bottomAnchor, constant: -5),
            durationLabel.heightAnchor.constraint(equalToConstant: 18),
            durationLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),

            editButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            editButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -5),
            editButton.widthAnchor.constraint(equalToConstant: 28),
            editButton.heightAnchor.constraint(equalToConstant: 28),

            titleLabel.topAnchor.constraint(equalTo: poster.bottomAnchor, constant: 5),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            subLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func editTapped() { onEdit?() }

    func configure(item: WBResource) {
        titleLabel.text = item.displayTitle
        var parts = [item.studio, item.libDateText].filter { !$0.isEmpty }
        if item.isVideoPageLink { parts.append("原站现抓") }
        subLabel.text = parts.joined(separator: " · ")
        durationLabel.text = item.durationText
        durationLabel.isHidden = item.durationText.isEmpty
        poster.image = nil
        posterURL = item.posterUrl
        if let url = item.posterUrl, !url.isEmpty {
            ImageLoader.shared.loadImage(urlString: url) { [weak self] image in
                guard let self = self, self.posterURL == url else { return }
                self.poster.image = image
            }
        } else if item.isVideoPageLink {
            // 原站片没封面：从页面拿 og 封面，绝不拿网页抽帧（抽不到还卡）
            let page = item.url
            WBVideoLinkResolver.resolveInfo(pageURL: page) { [weak self] info in
                guard let self = self, self.posterURL == nil,
                      !info.cover.isEmpty else { return }
                ImageLoader.shared.loadImage(urlString: info.cover) { [weak self] image in
                    guard let self = self, self.posterURL == nil else { return }
                    self.poster.image = image
                }
            }
        } else if !item.url.isEmpty {
            // 没封面时从影片抽一帧当海报
            let url = item.url
            ImageLoader.shared.loadVideoThumbnail(urlString: url) { [weak self] image in
                guard let self = self, self.posterURL == nil else { return }
                self.poster.image = image
            }
        }
    }
}

// MARK: - 铅笔编辑：封面自己换（相册/选帧）/ 标题 / 分类 / 片商 / 日期 / 时长
// 片商和分类可自定义：直接打字填新的就是新增；填过的在下拉和快捷签里选。
// 键盘：点空白收、键盘上方有上一个/下一个/完成、回车跳下一框、页面能滚。

final class LibraryEditViewController: UIViewController,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate,
    UITextFieldDelegate {

    private var item: WBResource
    private var studios: [String]
    private var categories: [String]
    private let scrollView = UIScrollView()
    private let coverView = UIImageView()
    private let titleField = UITextField()
    private let studioField = UITextField()
    private let categoryField = UITextField()
    private let durationField = UITextField()
    private let dateField = UITextField()
    private let studioChips = UIScrollView()
    private let categoryChips = UIScrollView()
    private var pickedCoverURL: String? = nil
    private var activeField: UITextField? = nil
    private var uploadingCover = false

    private var allFields: [UITextField] {
        [titleField, studioField, categoryField, durationField, dateField]
    }

    init(item: WBResource, studios: [String] = [], categories: [String] = []) {
        self.item = item
        self.studios = studios
        self.categories = categories
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "编辑影片"
        view.backgroundColor = UIColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "保存", style: .done, target: self, action: #selector(saveTapped))

        // 整页可滚，键盘弹起不挡框；下拉/点空白收键盘
        scrollView.keyboardDismissMode = .interactive
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        let content = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        content.addGestureRecognizer(tap)

        coverView.backgroundColor = UIColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1)
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        coverView.layer.cornerRadius = 10
        coverView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(coverView)
        if let url = item.posterUrl, !url.isEmpty {
            ImageLoader.shared.loadImage(urlString: url) { [weak self] image in
                self?.coverView.image = image
            }
        }
        // 没封面时编辑页不再自己去隧道抽帧：海报墙已经在抽（去重后只抽一次），
        // 编辑页再抽只会和选帧/播放抢同一条慢隧道，界面像死了。
        // 这里留深色占位，老板从相册换或选一帧即可。

        // 封面两个入口：相册选图 / 从影片里选一帧
        let albumButton = makeCoverButton("从相册换封面", action: #selector(pickCover))
        let frameButton = makeCoverButton("从影片选一帧", action: #selector(pickFrame))
        let coverRow = UIStackView(arrangedSubviews: [albumButton, frameButton])
        coverRow.axis = .horizontal
        coverRow.distribution = .fillEqually
        coverRow.spacing = 10
        coverRow.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(coverRow)

        let infoLabel = UILabel()
        var infoParts: [String] = []
        if let emp = item.employee, !emp.isEmpty { infoParts.append(emp + " 发的") }
        let sizeText = WBFormat.size(item.size)
        if !sizeText.isEmpty { infoParts.append(sizeText) }
        if !item.name.isEmpty { infoParts.append(item.name) }
        infoLabel.text = infoParts.joined(separator: " · ")
        infoLabel.font = UIFont.systemFont(ofSize: 12)
        infoLabel.textColor = UIColor.gray
        infoLabel.numberOfLines = 2
        infoLabel.textAlignment = .center
        infoLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(infoLabel)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        stack.addArrangedSubview(fieldRow(label: "标题", field: titleField,
                                          value: item.displayTitle,
                                          placeholder: "影片标题"))
        stack.addArrangedSubview(fieldRow(
            label: "片商（打字填新的就是新增，点 ▾ 选填过的）",
            field: studioField, value: item.studio,
            placeholder: "比如 SAMSON", dropdown: #selector(studioDropdown),
            chips: studioChips))
        stack.addArrangedSubview(fieldRow(
            label: "分类（打字填新的就是新增，点 ▾ 选填过的）",
            field: categoryField, value: item.category,
            placeholder: "比如 互操 / 内射", dropdown: #selector(categoryDropdown),
            chips: categoryChips))
        stack.addArrangedSubview(fieldRow(label: "时长（92:57 这样写）",
                                          field: durationField, value: item.durationText,
                                          placeholder: "92:57"))
        stack.addArrangedSubview(fieldRow(label: "日期（2027-01-02 这样写）",
                                          field: dateField, value: item.libDateText,
                                          placeholder: "2027-01-02"))
        durationField.keyboardType = .numbersAndPunctuation
        dateField.keyboardType = .numbersAndPunctuation
        for f in [studioField, categoryField, durationField, dateField] {
            f.autocorrectionType = .no
            f.autocapitalizationType = .none
        }
        for (i, f) in allFields.enumerated() {
            f.delegate = self
            f.returnKeyType = i == allFields.count - 1 ? .done : .next
            f.inputAccessoryView = keyboardToolbar()
        }
        rebuildChips()

        let removeButton = UIButton(type: .system)
        removeButton.setTitle("移出资源库", for: .normal)
        removeButton.setTitleColor(WBColor.danger, for: .normal)
        removeButton.titleLabel?.font = UIFont.systemFont(ofSize: 16)
        removeButton.translatesAutoresizingMaskIntoConstraints = false
        removeButton.addTarget(self, action: #selector(removeTapped), for: .touchUpInside)
        content.addSubview(removeButton)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            coverView.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            coverView.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            coverView.widthAnchor.constraint(equalToConstant: 150),
            coverView.heightAnchor.constraint(equalToConstant: 198),

            coverRow.topAnchor.constraint(equalTo: coverView.bottomAnchor, constant: 12),
            coverRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            coverRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            coverRow.heightAnchor.constraint(equalToConstant: 44),

            infoLabel.topAnchor.constraint(equalTo: coverRow.bottomAnchor, constant: 8),
            infoLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            infoLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            stack.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            removeButton.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 24),
            removeButton.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            removeButton.heightAnchor.constraint(equalToConstant: 42),
            removeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil)

        refreshOptions()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func makeCoverButton(_ title: String, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        b.backgroundColor = .white
        b.layer.cornerRadius = 10
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    private func fieldRow(label: String, field: UITextField, value: String,
                          placeholder: String, dropdown: Selector? = nil,
                          chips: UIScrollView? = nil) -> UIView {
        let row = UIStackView()
        row.axis = .vertical
        row.spacing = 4
        let lab = UILabel()
        lab.text = label
        lab.font = UIFont.systemFont(ofSize: 13)
        lab.textColor = UIColor.gray
        lab.numberOfLines = 0
        row.addArrangedSubview(lab)

        field.text = value
        field.placeholder = placeholder
        field.font = UIFont.systemFont(ofSize: 16)
        field.backgroundColor = .white
        field.layer.cornerRadius = 8
        field.clearButtonMode = .whileEditing
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 44).isActive = true

        if let dropdown = dropdown {
            let drop = UIButton(type: .system)
            drop.setTitle("▾", for: .normal)
            drop.titleLabel?.font = UIFont.systemFont(ofSize: 20)
            drop.backgroundColor = .white
            drop.layer.cornerRadius = 8
            drop.widthAnchor.constraint(equalToConstant: 48).isActive = true
            drop.addTarget(self, action: dropdown, for: .touchUpInside)
            let h = UIStackView(arrangedSubviews: [field, drop])
            h.axis = .horizontal
            h.spacing = 8
            row.addArrangedSubview(h)
        } else {
            row.addArrangedSubview(field)
        }
        if let chips = chips {
            chips.showsHorizontalScrollIndicator = false
            chips.heightAnchor.constraint(equalToConstant: 32).isActive = true
            row.addArrangedSubview(chips)
        }
        return row
    }

    // MARK: - 片商/分类下拉与快捷签（填过的可选，打字填新就是新增）

    private func refreshOptions() {
        APIClient.shared.fetchLibrary(query: "", studio: "", category: "",
                                      dateRange: "", sortOld: false, page: 1) {
            [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, case .success(let r) = result else { return }
                if !r.studios.isEmpty { self.studios = r.studios }
                if !r.categories.isEmpty { self.categories = r.categories }
                self.rebuildChips()
            }
        }
    }

    private func rebuildChips() {
        fillChips(studioChips, options: studios, field: studioField)
        fillChips(categoryChips, options: categories, field: categoryField)
        studioChips.isHidden = studios.isEmpty
        categoryChips.isHidden = categories.isEmpty
    }

    private func fillChips(_ scroll: UIScrollView, options: [String], field: UITextField) {
        scroll.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 0
        for opt in options {
            let b = UIButton(type: .system)
            b.setTitle(opt, for: .normal)
            b.titleLabel?.font = UIFont.systemFont(ofSize: 13)
            b.setTitleColor(WBColor.accent, for: .normal)
            b.backgroundColor = UIColor.white
            b.layer.cornerRadius = 14
            b.layer.borderWidth = 1
            b.layer.borderColor = WBColor.accent.withAlphaComponent(0.4).cgColor
            let w = opt.size(withAttributes: [.font: b.titleLabel!.font!]).width + 24
            b.frame = CGRect(x: x, y: 2, width: w, height: 28)
            b.addAction(UIAction { [weak field] _ in field?.text = opt }, for: .touchUpInside)
            scroll.addSubview(b)
            x += w + 8
        }
        scroll.contentSize = CGSize(width: max(x, 1), height: 32)
    }

    @objc private func studioDropdown() {
        showDropdown(title: "选片商（没有就打字填新的）", options: studios, field: studioField)
    }

    @objc private func categoryDropdown() {
        showDropdown(title: "选分类（没有就打字填新的）", options: categories, field: categoryField)
    }

    private func showDropdown(title: String, options: [String], field: UITextField) {
        view.endEditing(true)
        if options.isEmpty {
            wbToast("还没有填过的，直接打字填新的就行")
            field.becomeFirstResponder()
            return
        }
        let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for opt in options {
            sheet.addAction(UIAlertAction(title: opt, style: .default) { _ in
                field.text = opt
            })
        }
        sheet.addAction(UIAlertAction(title: "打字填新的", style: .default) { _ in
            field.becomeFirstResponder()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = field
            pop.sourceRect = field.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    // MARK: - 键盘

    private func keyboardToolbar() -> UIToolbar {
        let bar = UIToolbar()
        bar.sizeToFit()
        bar.items = [
            UIBarButtonItem(title: "上一个", style: .plain,
                            target: self, action: #selector(prevField)),
            UIBarButtonItem(title: "下一个", style: .plain,
                            target: self, action: #selector(nextField)),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(title: "完成", style: .done,
                            target: self, action: #selector(dismissKeyboard))
        ]
        return bar
    }

    @objc private func dismissKeyboard() { view.endEditing(true) }

    @objc private func prevField() { moveField(step: -1) }
    @objc private func nextField() { moveField(step: 1) }

    private func moveField(step: Int) {
        guard let cur = activeField, let i = allFields.firstIndex(of: cur) else { return }
        let j = i + step
        if j < 0 || j >= allFields.count {
            view.endEditing(true)
        } else {
            allFields[j].becomeFirstResponder()
        }
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        activeField = textField
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.activeField === textField else { return }
            let rect = textField.convert(textField.bounds, to: self.scrollView)
            self.scrollView.scrollRectToVisible(
                rect.insetBy(dx: 0, dy: -60), animated: true)
        }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        if activeField === textField { activeField = nil }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        activeField = textField
        moveField(step: 1)
        return true
    }

    @objc private func keyboardWillShow(_ note: Notification) {
        let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        let h = frame?.height ?? 0
        scrollView.contentInset.bottom = h
        scrollView.verticalScrollIndicatorInsets.bottom = h
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        scrollView.contentInset.bottom = 0
        scrollView.verticalScrollIndicatorInsets.bottom = 0
    }

    // MARK: - 封面：相册 / 选帧

    @objc private func pickCover() {
        view.endEditing(true)
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.image"]
        picker.allowsEditing = true
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        // 等相册页退完再处理，别在退场动画里压图卡界面
        picker.dismiss(animated: true) { [weak self] in
            guard let image = image else { return }
            self?.uploadCover(image)
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    @objc private func pickFrame() {
        view.endEditing(true)
        guard !item.url.isEmpty, URL(string: item.url) != nil else {
            wbAlert("选不了帧", "这部片子没有能打开的视频链接，先点刷新换链再来选帧")
            return
        }
        if item.isVideoPageLink {
            wbToast("正在现抓直链选帧…")
            WBVideoLinkResolver.resolve(pageURL: item.url) { [weak self] direct in
                guard let self = self else { return }
                guard let direct = direct, !direct.isEmpty else {
                    self.wbAlert("选不了帧", "原站直链没抓到，稍后再试，或从相册换封面")
                    return
                }
                self.presentFramePicker(urlString: direct)
            }
            return
        }
        presentFramePicker(urlString: item.url)
    }

    private func presentFramePicker(urlString: String) {
        let vc = LibraryFramePickerViewController(
            videoURLString: urlString, durationSec: item.durationSec ?? 0)
        vc.onPick = { [weak self] image in
            self?.uploadCover(image)
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true, completion: nil)
    }

    private func uploadCover(_ image: UIImage) {
        coverView.image = image
        if uploadingCover { return }
        uploadingCover = true
        wbToast("正在上传封面…")
        // 压图/转 JPEG/编码全放后台：以前在主线程做，相册大图
        // 选完界面就卡住像死了（老板 2027-01-02）。
        // 封面走服务器上传（图片不受 10MB 限制），拿到地址保存时一起存，
        // 服务器记手动封面，以后换链新封面不覆盖老板自己换的。
        let itemId = item.id
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let maxSide: CGFloat = 720
            let scale = min(1, maxSide / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale,
                              height: image.size.height * scale)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            guard let data = resized.jpegData(compressionQuality: 0.85) else {
                DispatchQueue.main.async {
                    self?.uploadingCover = false
                    self?.wbAlert("封面没传上", "这张图处理不了，换一张试试")
                }
                return
            }
            APIClient.shared.upload(
                name: "cover-\(itemId)-\(Int(Date().timeIntervalSince1970)).jpg",
                mime: "image/jpeg", data: data) { [weak self] result in
                DispatchQueue.main.async {
                    self?.uploadingCover = false
                    switch result {
                    case .success(let url):
                        self?.pickedCoverURL = url
                        self?.wbToast("封面传好了，点保存生效")
                    case .failure(let e):
                        self?.wbAlert("封面没传上", e.message)
                    }
                }
            }
        }
    }

    // MARK: - 保存 / 移出

    private func parseDuration(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        let nums = parts.compactMap { Double($0) }
        if nums.count == 2 { return nums[0] * 60 + nums[1] }
        if nums.count == 3 { return nums[0] * 3600 + nums[1] * 60 + nums[2] }
        return nums.first
    }

    private func parseDate(_ text: String) -> Double? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        return f.date(from: text.trimmingCharacters(in: .whitespaces))?.timeIntervalSince1970
    }

    @objc private func saveTapped() {
        view.endEditing(true)
        if uploadingCover {
            wbToast("封面还在上传，等传好再点保存")
            return
        }
        func clean(_ f: UITextField) -> String {
            (f.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        APIClient.shared.updateLibrary(
            id: item.id,
            title: clean(titleField),
            studio: clean(studioField),
            category: clean(categoryField),
            durationSec: parseDuration(durationField.text ?? ""),
            dateTs: parseDate(dateField.text ?? ""),
            coverURL: pickedCoverURL) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.wbToast("保存好了")
                    self?.navigationController?.popViewController(animated: true)
                case .failure(let e):
                    self?.wbAlert("没保存成", e.message)
                }
            }
        }
    }

    @objc private func removeTapped() {
        view.endEditing(true)
        let sheet = UIAlertController(title: "移出资源库？",
                                      message: "影片还在群里，只是不在资源库海报墙显示",
                                      preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: "移出", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            APIClient.shared.updateLibrary(id: self.item.id, inLibrary: false) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        self.navigationController?.popViewController(animated: true)
                    case .failure(let e):
                        self.wbAlert("没移出", e.message)
                    }
                }
            }
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        present(sheet, animated: true, completion: nil)
    }
}

// MARK: - 从影片选一帧当封面：拖进度条找画面，点「用这一帧」
// 加载必须有状态：转圈+文字，失败/超时给重试，取消永远能点。
// 以前没状态没超时，链接拉不动就黑屏 0:00，界面像死了（老板 2027-01-02）。

final class LibraryFramePickerViewController: UIViewController {
    var onPick: ((UIImage) -> Void)?

    private let videoURLString: String
    private var durationSec: Double
    private var player: AVPlayer?
    private var playerItem: AVPlayerItem?
    private var playerLayer: AVPlayerLayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var keepUpObservation: NSKeyValueObservation?
    private var preferredTransform: CGAffineTransform = .identity
    private var loadGeneration = 0
    private var isReady = false
    private var loadFailed = false

    private let videoBox = UIView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let statusLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private let slider = UISlider()
    private let timeLabel = UILabel()
    private let playButton = UIButton(type: .system)
    private var scrubbing = false
    private var capturing = false

    init(videoURLString: String, durationSec: Double) {
        self.videoURLString = videoURLString
        self.durationSec = durationSec
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "选一帧当封面"
        view.backgroundColor = .black
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消", style: .plain, target: self, action: #selector(cancelTapped))
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "用这一帧", style: .done, target: self, action: #selector(useFrameTapped))

        videoBox.backgroundColor = UIColor(white: 0.12, alpha: 1)
        videoBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoBox)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        videoBox.addSubview(spinner)

        statusLabel.font = UIFont.systemFont(ofSize: 15)
        statusLabel.textColor = .white
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        videoBox.addSubview(statusLabel)

        retryButton.setTitle("重新加载", for: .normal)
        retryButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        retryButton.isHidden = true
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        videoBox.addSubview(retryButton)

        let hint = UILabel()
        hint.text = "拖下面进度条找画面，也可以播放着找，找到点右上角「用这一帧」"
        hint.font = UIFont.systemFont(ofSize: 13)
        hint.textColor = UIColor.lightGray
        hint.numberOfLines = 0
        hint.textAlignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        slider.minimumValue = 0
        slider.maximumValue = Float(max(durationSec, 1))
        slider.isEnabled = false
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderEnded),
                         for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(slider)

        timeLabel.text = "加载中…"
        timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        timeLabel.textColor = .white
        timeLabel.textAlignment = .center
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(timeLabel)

        playButton.setTitle("播放", for: .normal)
        playButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        let backButton = UIButton(type: .system)
        backButton.setTitle("退10秒", for: .normal)
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        let fwdButton = UIButton(type: .system)
        fwdButton.setTitle("进10秒", for: .normal)
        fwdButton.addTarget(self, action: #selector(fwdTapped), for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [backButton, playButton, fwdButton])
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)

        NSLayoutConstraint.activate([
            videoBox.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            videoBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoBox.heightAnchor.constraint(equalTo: videoBox.widthAnchor, multiplier: 0.75),

            spinner.centerXAnchor.constraint(equalTo: videoBox.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: videoBox.centerYAnchor, constant: -34),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: videoBox.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: videoBox.trailingAnchor, constant: -24),
            retryButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            retryButton.centerXAnchor.constraint(equalTo: videoBox.centerXAnchor),
            retryButton.heightAnchor.constraint(equalToConstant: 44),

            hint.topAnchor.constraint(equalTo: videoBox.bottomAnchor, constant: 12),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            slider.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 16),
            slider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            slider.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            timeLabel.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 8),
            timeLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            row.topAnchor.constraint(equalTo: timeLabel.bottomAnchor, constant: 14),
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            row.heightAnchor.constraint(equalToConstant: 44)
        ])

        setupPlayer()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer?.frame = videoBox.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        player?.pause()
    }

    deinit { teardownPlayer() }

    private func setLoading(_ text: String) {
        statusLabel.text = text
        statusLabel.isHidden = false
        retryButton.isHidden = true
        spinner.startAnimating()
    }

    private func setFailed(_ text: String) {
        loadFailed = true
        isReady = false
        spinner.stopAnimating()
        statusLabel.text = text
        statusLabel.isHidden = false
        retryButton.isHidden = false
        timeLabel.text = "没加载出来"
        playButton.setTitle("重新加载", for: .normal)
    }

    private func teardownPlayer() {
        loadGeneration += 1
        statusObservation?.invalidate(); statusObservation = nil
        keepUpObservation?.invalidate(); keepUpObservation = nil
        if let obs = timeObserver { player?.removeTimeObserver(obs); timeObserver = nil }
        NotificationCenter.default.removeObserver(self)
        player?.pause()
        playerLayer?.removeFromSuperlayer(); playerLayer = nil
        player = nil; playerItem = nil; videoOutput = nil
    }

    @objc private func retryTapped() { setupPlayer() }

    private func setupPlayer() {
        teardownPlayer()
        isReady = false
        loadFailed = false
        slider.isEnabled = false
        playButton.setTitle("播放", for: .normal)
        timeLabel.text = "加载中…"
        setLoading("正在加载影片…\n隧道慢的话要等几秒")
        guard let url = URL(string: videoURLString) else {
            setFailed("视频链接不对，选不了帧")
            return
        }
        let generation = loadGeneration
        var headers: [String: String] = [:]
        if ImageLoader.isServeo(url) {
            headers["serveo-skip-browser-warning"] = "true"
        }
        for (k, v) in WBVideoLinkResolver.playbackHeaders(for: url) {
            headers[k] = v
        }
        if let base = URL(string: APIClient.shared.baseURLString),
           url.host == base.host,
           let t = APIClient.shared.token, !t.isEmpty {
            headers["X-Token"] = t
        }
        let options: [String: Any]? = headers.isEmpty ? nil
            : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        // 选帧前取消封面抽帧，隧道带宽全给选帧播放
        ImageLoader.shared.cancelAllVideoThumbnails()
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 2
        // 挂画面输出口：点「用这一帧」直接截正在播放/停住的画面，
        // 不再重新去隧道拉一遍影片找帧（隧道慢，重新拉容易超时失败）。
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        item.add(output)
        videoOutput = output
        playerItem = item
        let player = AVPlayer(playerItem: item)
        player.isMuted = true   // 选帧不用出声，免得突然响
        player.automaticallyWaitsToMinimizeStalling = false
        self.player = player
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        videoBox.layer.insertSublayer(layer, at: 0)
        playerLayer = layer
        layer.frame = videoBox.bounds

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self, generation == self.loadGeneration else { return }
                switch item.status {
                case .readyToPlay:
                    self.playerBecameReady(asset: asset)
                case .failed:
                    self.setFailed("影片加载失败，链接可能失效了\n点重新加载，或先回群里刷新换链再来选帧")
                default:
                    break
                }
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(playbackStalled),
            name: .AVPlayerItemPlaybackStalled, object: item)
        NotificationCenter.default.addObserver(
            self, selector: #selector(playbackFailed),
            name: .AVPlayerItemFailedToPlayToEndTime, object: item)

        // 时长/方向异步读，别在主线程同步读轨道（会卡界面）
        asset.loadValuesAsynchronously(forKeys: ["duration", "tracks"]) { [weak self] in
            let d = CMTimeGetSeconds(asset.duration)
            let transform = asset.tracks(withMediaType: .video).first?.preferredTransform
            DispatchQueue.main.async {
                guard let self = self, generation == self.loadGeneration else { return }
                if let transform = transform { self.preferredTransform = transform }
                if d.isFinite && d > 0 {
                    self.durationSec = d
                    self.slider.maximumValue = Float(d)
                    if self.isReady {
                        self.updateTimeLabel(seconds: Double(self.slider.value))
                    }
                }
            }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main) { [weak self] time in
            guard let self = self, self.isReady, !self.scrubbing else { return }
            let sec = CMTimeGetSeconds(time)
            if sec.isFinite {
                self.slider.value = Float(sec)
                self.updateTimeLabel(seconds: sec)
            }
            self.playButton.setTitle(
                self.player?.rate == 0 ? "播放" : "暂停", for: .normal)
        }
        // 超时兜底：25 秒还没准备好就明说，别黑屏装死。取消一直能点。
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self = self, generation == self.loadGeneration,
                  !self.isReady, !self.loadFailed else { return }
            self.setFailed("加载太慢，25 秒还没出来\n链接可能失效了，点重新加载，或先回群里刷新换链")
        }
    }

    private func playerBecameReady(asset: AVURLAsset) {
        guard !isReady else { return }
        isReady = true
        loadFailed = false
        spinner.stopAnimating()
        statusLabel.isHidden = true
        retryButton.isHidden = true
        slider.isEnabled = true
        let d = CMTimeGetSeconds(asset.duration)
        if d.isFinite && d > 0 {
            durationSec = d
            slider.maximumValue = Float(d)
        }
        // 直接播起来找画面（静音），不用老板再点播放等缓冲
        player?.play()
        playButton.setTitle("暂停", for: .normal)
        updateTimeLabel(seconds: Double(slider.value))
    }

    @objc private func playbackStalled() {
        guard isReady else { return }
        statusLabel.text = "缓冲中…"
        statusLabel.isHidden = false
        spinner.startAnimating()
        // 缓冲恢复了就把提示收掉，别一直挂着
        let generation = loadGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, generation == self.loadGeneration else { return }
            if (self.player?.rate ?? 0) > 0 {
                self.spinner.stopAnimating()
                self.statusLabel.isHidden = true
            }
        }
    }

    @objc private func playbackFailed() {
        setFailed("播放到一半断了，链接可能失效\n点重新加载，或先回群里刷新换链再来选帧")
    }

    private func updateTimeLabel(seconds: Double) {
        func fmt(_ s: Double) -> String {
            let t = max(0, Int(s.rounded()))
            let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
            return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec)
                         : String(format: "%d:%02d", m, sec)
        }
        timeLabel.text = durationSec > 0
            ? "\(fmt(seconds)) / \(fmt(durationSec))" : fmt(seconds)
    }

    private func seek(to seconds: Double) {
        guard isReady, let player = player else { return }
        player.currentItem?.cancelPendingSeeks()
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        // 隧道拉流精确跳帧慢，给 2 秒容差，画面附近就行
        let tol = CMTime(seconds: 2, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: tol, toleranceAfter: tol)
    }

    @objc private func sliderChanged() {
        // 拖动时只更新时间文字，不连续 seek 冲隧道
        // （以前每动一下就 seek，隧道被打爆、画面永远出不来）
        scrubbing = true
        player?.pause()
        playButton.setTitle("播放", for: .normal)
        updateTimeLabel(seconds: Double(slider.value))
    }

    @objc private func sliderEnded() {
        scrubbing = false
        seek(to: Double(slider.value))
    }

    @objc private func playTapped() {
        if loadFailed || player == nil {
            setupPlayer()
            return
        }
        guard isReady, let player = player else {
            wbToast("还在加载，等画面出来")
            return
        }
        if player.rate == 0 {
            player.play()
            playButton.setTitle("暂停", for: .normal)
        } else {
            player.pause()
            playButton.setTitle("播放", for: .normal)
        }
    }

    @objc private func backTapped() { jump(step: -10) }
    @objc private func fwdTapped() { jump(step: 10) }

    private func jump(step: Double) {
        guard isReady else { return }
        let cur = player.map { CMTimeGetSeconds($0.currentTime()) } ?? 0
        let target = min(max(0, (cur.isFinite ? cur : 0) + step),
                         durationSec > 0 ? durationSec : .greatestFiniteMagnitude)
        slider.value = Float(target)
        updateTimeLabel(seconds: target)
        seek(to: target)
    }

    @objc private func cancelTapped() {
        teardownPlayer()
        dismiss(animated: true, completion: nil)
    }

    /// 直接截播放器当前画面（正在播放或拖动停住的那一帧），不重新拉流。
    /// 拿像素在主线程（快），转图放后台，别卡界面。
    private func captureCurrentFrame(completion: @escaping (UIImage?) -> Void) {
        guard let player = player, let output = videoOutput else {
            completion(nil); return
        }
        let now = player.currentTime()
        guard now.isValid, now.isNumeric,
              let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil)
        else { completion(nil); return }
        let transform = preferredTransform
        DispatchQueue.global(qos: .userInitiated).async {
            var image = CIImage(cvPixelBuffer: buffer)
            image = image.transformed(by: transform)
            image = image.transformed(by: CGAffineTransform(
                translationX: -image.extent.origin.x, y: -image.extent.origin.y))
            let maxDim = max(image.extent.width, image.extent.height)
            if maxDim > 720 {
                let scale = 720 / maxDim
                image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
            let context = CIContext(options: nil)
            let cg = context.createCGImage(image, from: image.extent)
            DispatchQueue.main.async { completion(cg.map { UIImage(cgImage: $0) }) }
        }
    }

    @objc private func useFrameTapped() {
        if capturing { return }
        if loadFailed || !isReady {
            wbAlert("还没加载出来", "等画面出来再点「用这一帧」，加载失败就点重新加载")
            return
        }
        guard let url = URL(string: videoURLString) else { return }
        capturing = true
        player?.pause()
        playButton.setTitle("播放", for: .normal)
        // 先截眼前正在播放/停住的画面，秒截，不重新去隧道拉影片
        captureCurrentFrame { [weak self] image in
            guard let self = self else { return }
            if let image = image {
                self.capturing = false
                self.teardownPlayer()
                self.dismiss(animated: true) { self.onPick?(image) }
                return
            }
            // 当前帧实在拿不到才兜底：用已加载的 asset 重新找帧，
            // 容差放宽，且 12 秒超时取消，别无限等把界面拖死。
            let sec = Double(self.slider.value)
            let loadedAsset = self.player?.currentItem?.asset
            self.wbToast("正在截这一帧…")
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var headers: [String: String] = [:]
                if ImageLoader.isServeo(url) {
                    headers["serveo-skip-browser-warning"] = "true"
                }
                if let base = URL(string: APIClient.shared.baseURLString),
                   url.host == base.host,
                   let t = APIClient.shared.token, !t.isEmpty {
                    headers["X-Token"] = t
                }
                let options: [String: Any]? = headers.isEmpty ? nil
                    : ["AVURLAssetHTTPHeaderFieldsKey": headers]
                let asset = loadedAsset ?? AVURLAsset(url: url, options: options)
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 720, height: 720)
                gen.requestedTimeToleranceBefore = CMTime(seconds: 5, preferredTimescale: 600)
                gen.requestedTimeToleranceAfter = CMTime(seconds: 5, preferredTimescale: 600)
                DispatchQueue.global().asyncAfter(deadline: .now() + 12) {
                    gen.cancelAllCGImageGeneration()
                }
                var image: UIImage? = nil
                if let cg = try? gen.copyCGImage(
                    at: CMTime(seconds: sec, preferredTimescale: 600), actualTime: nil) {
                    image = UIImage(cgImage: cg)
                }
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.capturing = false
                    if let image = image {
                        self.teardownPlayer()
                        self.dismiss(animated: true) { self.onPick?(image) }
                    } else {
                        self.wbAlert("这一帧没截到",
                                     "先播放几秒、等画面出来再点「用这一帧」，或者换个时间点再试")
                    }
                }
            }
        }
    }
}
