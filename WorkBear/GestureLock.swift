import UIKit
import CryptoKit

/// 手势解锁：九宫格画图。手势只存哈希，不存原样。
/// 设置里开关；开的时候画两遍确认，关/改的时候先画旧的验一下。
/// 打开 App、从后台回来都要画；忘了手势可以走密码登录，登录成功手势自动关。
enum WBGestureLock {
    private static let enabledKey = "wb.gestureEnabled"
    private static let hashKey = "wb.gestureHash"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) && hasPattern }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var hasPattern: Bool {
        !(UserDefaults.standard.string(forKey: hashKey) ?? "").isEmpty
    }

    static func save(pattern: [Int]) {
        UserDefaults.standard.set(hash(pattern), forKey: hashKey)
        UserDefaults.standard.set(true, forKey: enabledKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: hashKey)
        UserDefaults.standard.set(false, forKey: enabledKey)
    }

    static func verify(pattern: [Int]) -> Bool {
        guard let saved = UserDefaults.standard.string(forKey: hashKey) else { return false }
        return saved == hash(pattern)
    }

    private static func hash(_ pattern: [Int]) -> String {
        let text = "workbear-gesture:" + pattern.map(String.init).joined(separator: "-")
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// 九宫格画图板
final class WBGesturePadView: UIView {
    var onFinish: (([Int]) -> Void)?
    private(set) var selected: [Int] = []
    private var currentPoint: CGPoint?
    var lineColor = WBColor.accent

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reset() {
        selected = []
        currentPoint = nil
        lineColor = WBColor.accent
        setNeedsDisplay()
    }

    private func center(of index: Int) -> CGPoint {
        let col = CGFloat(index % 3)
        let row = CGFloat(index / 3)
        let stepX = bounds.width / 3
        let stepY = bounds.height / 3
        return CGPoint(x: stepX * (col + 0.5), y: stepY * (row + 0.5))
    }

    private func index(at point: CGPoint) -> Int? {
        // 判定圈放大一点，手指粗也好画
        let radius = min(bounds.width, bounds.height) / 3 * 0.42
        for i in 0..<9 {
            let c = center(of: i)
            if hypot(point.x - c.x, point.y - c.y) <= radius { return i }
        }
        return nil
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        // 连线
        if !selected.isEmpty {
            ctx.setStrokeColor(lineColor.cgColor)
            ctx.setLineWidth(4)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            let first = center(of: selected[0])
            ctx.move(to: first)
            for i in selected.dropFirst() { ctx.addLine(to: center(of: i)) }
            if let p = currentPoint { ctx.addLine(to: p) }
            ctx.strokePath()
        }
        // 九个点
        for i in 0..<9 {
            let c = center(of: i)
            let picked = selected.contains(i)
            let outer: CGFloat = picked ? 30 : 26
            let ring = CGRect(x: c.x - outer, y: c.y - outer,
                              width: outer * 2, height: outer * 2)
            ctx.setStrokeColor((picked ? lineColor : UIColor.lightGray).cgColor)
            ctx.setLineWidth(2)
            ctx.strokeEllipse(in: ring)
            let dot: CGFloat = picked ? 11 : 8
            let dotRect = CGRect(x: c.x - dot, y: c.y - dot,
                                 width: dot * 2, height: dot * 2)
            ctx.setFillColor((picked ? lineColor : UIColor.gray).cgColor)
            ctx.fillEllipse(in: dotRect)
        }
    }

    private func touch(_ point: CGPoint) {
        currentPoint = point
        if let i = index(at: point), !selected.contains(i) {
            // 跳过中间点时自动补上，比如 0 直接划到 2，中间的 1 算上
            if let last = selected.last {
                let midRow = (last / 3 + i / 3)
                let midCol = (last % 3 + i % 3)
                if midRow % 2 == 0 && midCol % 2 == 0 {
                    let mid = (midRow / 2) * 3 + (midCol / 2)
                    if mid != last && mid != i && !selected.contains(mid) {
                        selected.append(mid)
                    }
                }
            }
            selected.append(i)
        }
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        selected = []
        lineColor = WBColor.accent
        if let t = touches.first { touch(t.location(in: self)) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = touches.first { touch(t.location(in: self)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        currentPoint = nil
        setNeedsDisplay()
        let pattern = selected
        if !pattern.isEmpty { onFinish?(pattern) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        reset()
    }
}

/// 手势页面：解锁 / 设置新（画两遍）/ 验旧（关或改之前）
final class GestureLockViewController: UIViewController {
    enum Mode {
        case unlock          // 打开 App 解锁
        case setup           // 第一次设置（或改：已验过旧的）
        case verify          // 关掉/修改前验旧手势
    }

    private let mode: Mode
    var onSuccess: (() -> Void)?
    var onCancel: (() -> Void)?
    var onForgot: (() -> Void)?   // 解锁时「忘了手势，用密码登录」

    private let titleLabel = UILabel()
    private let hintLabel = UILabel()
    private let pad = WBGesturePadView()
    private var firstPattern: [Int]?   // setup 第一遍

    init(mode: Mode) {
        self.mode = mode
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let logo = UIImageView(image: UIImage(named: "Logo"))
        logo.contentMode = .scaleAspectFill
        logo.layer.cornerRadius = 20
        logo.layer.masksToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logo)

        titleLabel.font = UIFont.boldSystemFont(ofSize: 24)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        hintLabel.font = UIFont.systemFont(ofSize: 15)
        hintLabel.textColor = UIColor.gray
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        pad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pad)
        pad.onFinish = { [weak self] pattern in
            self?.handle(pattern)
        }

        let side = min(UIScreen.main.bounds.width - 64, 320)
        NSLayoutConstraint.activate([
            logo.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 40),
            logo.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logo.widthAnchor.constraint(equalToConstant: 88),
            logo.heightAnchor.constraint(equalToConstant: 88),

            titleLabel.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 16),
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            hintLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            hintLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            hintLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),

            pad.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 28),
            pad.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pad.widthAnchor.constraint(equalToConstant: side),
            pad.heightAnchor.constraint(equalToConstant: side)
        ])

        switch mode {
        case .unlock:
            titleLabel.text = "手势解锁"
            hintLabel.text = "画一下你设的手势"
            addBottomButton(title: "忘了手势，用密码登录") { [weak self] in
                self?.onForgot?()
            }
        case .setup:
            titleLabel.text = "设置手势"
            hintLabel.text = "画一个手势，至少连 4 个点"
            addBottomButton(title: "取消") { [weak self] in
                self?.onCancel?()
            }
        case .verify:
            titleLabel.text = "先画旧手势"
            hintLabel.text = "画对了才能改"
            addBottomButton(title: "取消") { [weak self] in
                self?.onCancel?()
            }
        }
    }

    private func addBottomButton(title: String, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 16)
        button.setTitleColor(WBColor.accent, for: .normal)
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: pad.bottomAnchor, constant: 24),
            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            button.heightAnchor.constraint(equalToConstant: 44)
        ])
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    private func fail(_ text: String) {
        hintLabel.text = text
        hintLabel.textColor = WBColor.danger
        pad.lineColor = WBColor.danger
        pad.setNeedsDisplay()
        // 抖一下，0.6 秒后清掉重画
        let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
        anim.values = [0, -10, 10, -6, 6, 0]
        anim.duration = 0.35
        pad.layer.add(anim, forKey: "shake")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.pad.reset()
        }
    }

    private func okHint(_ text: String) {
        hintLabel.text = text
        hintLabel.textColor = UIColor.gray
    }

    private func handle(_ pattern: [Int]) {
        switch mode {
        case .unlock, .verify:
            if WBGestureLock.verify(pattern: pattern) {
                onSuccess?()
            } else {
                fail("手势不对，再画一次")
            }
        case .setup:
            if pattern.count < 4 {
                fail("太短了，至少连 4 个点")
                return
            }
            if let first = firstPattern {
                if first == pattern {
                    WBGestureLock.save(pattern: pattern)
                    onSuccess?()
                } else {
                    firstPattern = nil
                    fail("两遍画得不一样，重新画")
                }
            } else {
                firstPattern = pattern
                okHint("再画一遍确认")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.pad.reset()
                }
            }
        }
    }
}
