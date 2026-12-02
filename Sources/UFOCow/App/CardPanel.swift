import AppKit

/// 상세 카드에 담을 내용. 측정치(gauges), 글(lines), 누를 수 있는 버튼(buttons).
struct CardContent {
    struct Action {
        var title: String
        var run: () -> Void
    }

    /// 아이콘 + 큰 값 + 그래프 한 줄.
    struct Gauge {
        enum Graph {
            case none
            /// 0...1 채움 막대.
            case bar(Double, NSColor)
            /// 0...1 값들의 꺾은선 (오래된 것부터).
            case spark([Double], NSColor)
        }

        var symbol: String
        var title: String
        var value: String
        /// 큰 값 아래 작은 말 (예: "사용").
        var caption: String? = nil
        var detail: String?
        var graph: Graph = .none
    }

    var title: String
    var homeTab: HomeTab?
    /// 제목 아래 작은 영문 머리글. 방송 자막처럼 보이게 한다.
    var subtitle: String?
    var image: CGImage?
    var gauges: [Gauge] = []
    var lines: [String] = []
    var buttons: [Action] = []
    /// 자동으로 닫히기까지의 시간. 마우스가 카드 위에 있는 동안은 닫지 않는다.
    var duration: TimeInterval = 10
}

/// 80~90년대 TV 방송 그래픽 느낌의 색과 글꼴. 특정 방송사 로고나 문구는 쓰지 않는다.
enum Broadcast {
    static let backgroundTop = NSColor(calibratedRed: 0.18, green: 0.17, blue: 0.21, alpha: 1)
    static let backgroundBottom = NSColor(calibratedRed: 0.08, green: 0.07, blue: 0.11, alpha: 1)
    static let purple = NSColor(calibratedRed: 0.42, green: 0.22, blue: 0.74, alpha: 1)
    static let magenta = NSColor(calibratedRed: 0.88, green: 0.34, blue: 0.70, alpha: 1)
    static let neon = NSColor(calibratedRed: 0.50, green: 1.0, blue: 0.34, alpha: 1)
    static let teal = NSColor(calibratedRed: 0.34, green: 0.86, blue: 0.78, alpha: 1)
    static let amber = NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.24, alpha: 1)
    static let red = NSColor(calibratedRed: 1.0, green: 0.34, blue: 0.32, alpha: 1)
    static let text = NSColor(calibratedWhite: 0.93, alpha: 1)
    static let dim = NSColor(calibratedWhite: 0.64, alpha: 1)

    /// 조선일보 글꼴. 앱 안에 넣어 두므로 설치하지 않아도 된다.
    static let logoFont = "ChosunLo"
    static let boldFont = "ChosunKg"
    static let bodyFont = "ChosunGu"

    static func font(_ name: String, _ size: CGFloat) -> NSFont {
        NSFont(name: name, size: size) ?? .boldSystemFont(ofSize: size)
    }

    /// 은색 금속 글자용 위→아래 그라데이션. 가운데 수평선에서 밝기가 꺾인다.
    static let chrome = NSGradient(colors: [
        NSColor(calibratedWhite: 1.0, alpha: 1), NSColor(calibratedWhite: 0.86, alpha: 1),
        NSColor(calibratedWhite: 0.52, alpha: 1), NSColor(calibratedWhite: 0.92, alpha: 1),
        NSColor(calibratedWhite: 0.70, alpha: 1),
    ], atLocations: [0, 0.42, 0.5, 0.56, 1], colorSpace: .deviceRGB)!

    static func glow(_ color: NSColor, radius: CGFloat = 5) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = color.withAlphaComponent(0.75)
        shadow.shadowBlurRadius = radius
        shadow.shadowOffset = .zero
        return shadow
    }
}

/// 펫 위에 뜨는 방송 화면풍 카드. 버튼을 누를 수 있지만 키 창이 되지 않아 다른 앱의 포커스를 빼앗지 않는다.
final class CardPanel: NSPanel {
    static let width: CGFloat = 300
    var onEditShortcuts: (() -> Void)?
    private(set) var displayedTab: HomeTab?
    @objc private func editShortcuts() { onEditShortcuts?() }

    var onSelectTab: ((HomeTab) -> Void)?

    var onHover: ((Bool) -> Void)?

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 내용을 새로 그리고 크기를 맞춘다. 위치는 호출자가 정한다.
    func display(_ content: CardContent, shortcuts: [ShortcutEntry] = []) {
        displayedTab = content.homeTab
        let root = BroadcastBackground()
        root.onHover = { [weak self] inside in self?.onHover?(inside) }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        let inner = Self.width - 28
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            root.widthAnchor.constraint(equalToConstant: Self.width),
        ])

        let header = TitleBand(title: content.homeTab == nil ? content.title : "", subtitle: content.subtitle)
        if let selected = content.homeTab {
            let buttons = HomeTab.allCases.map { tab in
                RetroButton(title: tab.title, tabSelected: tab == selected) { [weak self] in
                    self?.onSelectTab?(tab)
                }
            }
            if selected == .shortcuts {
                let gear = FirstClickButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "단축키 편집")!,
                                            target: self, action: #selector(editShortcuts))
                gear.isBordered = false
                gear.contentTintColor = Broadcast.text
                gear.toolTip = "단축키 편집"
                gear.setAccessibilityLabel("단축키 편집")
                gear.translatesAutoresizingMaskIntoConstraints = false
                header.addSubview(gear)
                NSLayoutConstraint.activate([
                    gear.trailingAnchor.constraint(equalTo: header.trailingAnchor),
                    gear.topAnchor.constraint(equalTo: header.topAnchor, constant: 7),
                    gear.widthAnchor.constraint(equalToConstant: 28),
                    gear.heightAnchor.constraint(equalToConstant: 28),
                ])
            }
            let tabs = NSStackView(views: buttons)
            tabs.orientation = .horizontal
            tabs.spacing = 6
            tabs.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(tabs)
            NSLayoutConstraint.activate([
                tabs.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 37),
                tabs.topAnchor.constraint(equalTo: header.topAnchor, constant: 7),
            ])
        }
        header.widthAnchor.constraint(equalToConstant: inner).isActive = true
        stack.addArrangedSubview(header)
        stack.setCustomSpacing(14, after: header)

        if content.homeTab == .shortcuts {
            if shortcuts.isEmpty {
                stack.addArrangedSubview(Self.label("표시할 단축키가 없어요", size: 13, color: Broadcast.dim, width: inner))
            } else {
                stack.addArrangedSubview(shortcutList(width: inner, entries: shortcuts))
            }
        }

        if let image = content.image {
            let ratio = CGFloat(image.height) / CGFloat(max(1, image.width))
            let size = CGSize(width: inner, height: min(200, (inner - 8) * ratio + 8))
            let frame = FramedImage(image: image)
            frame.widthAnchor.constraint(equalToConstant: size.width).isActive = true
            frame.heightAnchor.constraint(equalToConstant: size.height).isActive = true
            stack.addArrangedSubview(frame)
        }

        for (i, gauge) in content.gauges.enumerated() {
            if i > 0 {
                let rule = Self.rule(width: inner)
                stack.addArrangedSubview(rule)
                stack.setCustomSpacing(10, after: rule)
            }
            stack.addArrangedSubview(Self.gaugeRow(gauge, width: inner))
        }
        if !content.gauges.isEmpty && !content.lines.isEmpty {
            stack.addArrangedSubview(Self.rule(width: inner))
        }

        for line in content.lines {
            stack.addArrangedSubview(Self.label(line, size: 11.5, color: Broadcast.text, width: inner))
        }

        if !content.buttons.isEmpty {
            let row = NSStackView(views: content.buttons.map { RetroButton(title: $0.title, run: $0.run) })
            row.orientation = .horizontal
            row.spacing = 6
            stack.setCustomSpacing(12, after: stack.arrangedSubviews.last ?? header)
            stack.addArrangedSubview(row)
        }

        // 주사선·잡티는 맨 위에 얹되 클릭은 통과시킨다.
        let scanlines = ScanlineOverlay()
        scanlines.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scanlines)
        NSLayoutConstraint.activate([
            scanlines.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scanlines.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scanlines.topAnchor.constraint(equalTo: root.topAnchor),
            scanlines.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        contentView = root
        root.layoutSubtreeIfNeeded()
        setContentSize(CGSize(width: Self.width, height: root.fittingSize.height))
    }

    // MARK: 구성 요소

    private static func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImageView {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        let view = NSImageView(image: image ?? NSImage())
        view.contentTintColor = color
        view.shadow = Broadcast.glow(color, radius: 4)
        view.setContentHuggingPriority(.required, for: .horizontal)
        return view
    }

    /// 아이콘 | 이름·설명·그래프 | 큰 값. 큰 값은 오른쪽 열에서 세로 가운데에 놓고, 그래프는 가운데 열 안에서만 그린다.
    private static func gaugeRow(_ gauge: CardContent.Gauge, width: CGFloat) -> NSView {
        let accent: NSColor
        switch gauge.graph {
        case .bar(_, let color), .spark(_, let color): accent = color
        case .none: accent = Broadcast.dim
        }
        let iconWidth: CGFloat = 30
        let valueWidth: CGFloat = 74
        let gap: CGFloat = 12
        let columnWidth = width - iconWidth - valueWidth - gap * 2

        let icon = symbol(gauge.symbol, size: 20, color: accent)
        icon.widthAnchor.constraint(equalToConstant: iconWidth).isActive = true

        let name = NSTextField(labelWithAttributedString: NSAttributedString(string: gauge.title, attributes: [
            .font: Broadcast.font(Broadcast.boldFont, 13), .foregroundColor: Broadcast.text, .kern: 1.4,
        ]))
        let column = NSStackView(views: [name])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        if let detail = gauge.detail {
            let text = NSTextField(labelWithAttributedString: NSAttributedString(string: detail, attributes: [
                .font: Broadcast.font(Broadcast.bodyFont, 10.5), .foregroundColor: Broadcast.dim, .kern: 0.3,
            ]))
            column.addArrangedSubview(text)
            column.setCustomSpacing(6, after: text)
        }
        switch gauge.graph {
        case .none: break
        case .bar(let fraction, let color):
            let bar = GraphView(kind: .bar(fraction), color: color)
            bar.widthAnchor.constraint(equalToConstant: columnWidth).isActive = true
            bar.heightAnchor.constraint(equalToConstant: 7).isActive = true
            column.addArrangedSubview(bar)
        case .spark(let values, let color):
            let spark = GraphView(kind: .spark(values), color: color)
            spark.widthAnchor.constraint(equalToConstant: columnWidth).isActive = true
            spark.heightAnchor.constraint(equalToConstant: 18).isActive = true
            column.addArrangedSubview(spark)
        }
        column.widthAnchor.constraint(equalToConstant: columnWidth).isActive = true

        let value = NSTextField(labelWithAttributedString: NSAttributedString(string: gauge.value, attributes: [
            .font: Broadcast.font(Broadcast.boldFont, 26), .foregroundColor: accent,
            .shadow: Broadcast.glow(accent), .kern: 0.4,
        ]))
        value.alignment = .right
        let valueColumn = NSStackView(views: [value])
        valueColumn.orientation = .vertical
        valueColumn.alignment = .trailing
        valueColumn.spacing = 0
        if let caption = gauge.caption {
            valueColumn.addArrangedSubview(NSTextField(labelWithAttributedString: NSAttributedString(
                string: caption, attributes: [.font: Broadcast.font(Broadcast.bodyFont, 10),
                                              .foregroundColor: accent.withAlphaComponent(0.8), .kern: 1.5])))
        }
        valueColumn.widthAnchor.constraint(equalToConstant: valueWidth).isActive = true

        let row = NSStackView(views: [icon, column, valueColumn])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = gap
        row.edgeInsets = NSEdgeInsets(top: 2, left: 0, bottom: 2, right: 0)
        return row
    }

    private static func label(_ text: String, size: CGFloat, color: NSColor, width: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = Broadcast.font(Broadcast.bodyFont, size)
        label.textColor = color
        label.preferredMaxLayoutWidth = width
        label.isSelectable = false
        return label
    }

    /// 청록 점선 구분선.
    private static func rule(width: CGFloat) -> NSView {
        let line = DashedRule()
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }
}

// MARK: - 그리는 뷰들

/// 보라→분홍 테두리, 짙은 회색 바탕, 사선 줄무늬, 희미한 별. 마우스가 올라와 있는지 알린다.
private final class BroadcastBackground: NSView {
    var onHover: ((Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    override func draw(_ dirtyRect: NSRect) {
        // 테두리: 바깥을 그라데이션으로 칠한 뒤 안쪽을 바탕으로 덮는다.
        NSGradient(starting: Broadcast.purple, ending: Broadcast.magenta)?.draw(in: bounds, angle: 0)
        let inside = bounds.insetBy(dx: 2, dy: 2)
        NSGradient(starting: Broadcast.backgroundTop, ending: Broadcast.backgroundBottom)?.draw(in: inside, angle: -90)

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: inside).setClip()

        // 사선 줄무늬
        NSColor(calibratedWhite: 1, alpha: 0.05).setStroke()
        let stripes = NSBezierPath()
        stripes.lineWidth = 1.2
        var x = -bounds.height
        while x < bounds.width {
            stripes.move(to: CGPoint(x: x, y: 0))
            stripes.line(to: CGPoint(x: x + bounds.height * 0.7, y: bounds.height))
            x += 22
        }
        stripes.stroke()

        // 희미한 별. 매번 같은 자리에 찍는다.
        var seed: UInt64 = 0x5EED
        for _ in 0..<28 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let px = CGFloat(seed >> 40 & 0xFFFF) / 65535 * bounds.width
            let py = CGFloat(seed >> 20 & 0xFFFF) / 65535 * bounds.height
            let r: CGFloat = (seed & 7) == 0 ? 1.3 : 0.7
            NSColor(calibratedWhite: 1, alpha: (seed & 3) == 0 ? 0.55 : 0.25).setFill()
            NSBezierPath(ovalIn: CGRect(x: px, y: py, width: r * 2, height: r * 2)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// 보라→분홍 띠 위의 은색 입체 제목과, 궤도를 도는 작은 지구.
final class TitleBand: NSView {
    private let title: String
    private let subtitle: String?
    private static let titleFont = Broadcast.font(Broadcast.logoFont, 20)
    private static let subtitleFont = Broadcast.font(Broadcast.bodyFont, 10)

    init(title: String, subtitle: String?) {
        self.title = title
        self.subtitle = subtitle
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: subtitle == nil ? 38 : 50).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let top = bounds.maxY
        let bandRect = CGRect(x: 0, y: top - 32, width: bounds.width, height: 22)
        NSGradient(colors: [Broadcast.purple, Broadcast.magenta, Broadcast.magenta.withAlphaComponent(0)],
                   atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)?.draw(in: bandRect, angle: 0)
        // 띠 위쪽 얇은 밝은 선
        NSColor(calibratedWhite: 1, alpha: 0.35).setFill()
        CGRect(x: bandRect.minX, y: bandRect.maxY - 1, width: bandRect.width * 0.7, height: 1).fill()

        drawEarth(center: CGPoint(x: 15, y: top - 21))

        if !title.isEmpty {
            let size = NSAttributedString(string: title, attributes: [.font: Self.titleFont, .kern: 1.0]).size()
            let origin = CGPoint(x: 38, y: top - 21 - size.height / 2 + 1)
            ChromeText.draw(title, font: Self.titleFont, kern: 1.0, at: origin, in: context)
        }

        if let subtitle {
            NSAttributedString(string: subtitle.uppercased(), attributes: [
                .font: Self.subtitleFont, .foregroundColor: Broadcast.text, .kern: 2.6,
            ]).draw(at: CGPoint(x: 39, y: top - 48))
        }
    }

    /// 청록 궤도 고리와 작은 지구. 고리 앞쪽이 지구를 지나가게 두 번 나눠 그린다.
    private func drawEarth(center: CGPoint) {
        let ring = CGRect(x: center.x - 15, y: center.y - 5.5, width: 30, height: 11)
        let back = NSBezierPath(ovalIn: ring)
        back.lineWidth = 2.6
        Broadcast.teal.withAlphaComponent(0.55).setStroke()
        back.stroke()

        let earth = CGRect(x: center.x - 7, y: center.y - 7, width: 14, height: 14)
        NSGradient(starting: NSColor(calibratedRed: 0.45, green: 0.7, blue: 1, alpha: 1),
                   ending: NSColor(calibratedRed: 0.12, green: 0.25, blue: 0.7, alpha: 1))?
            .draw(in: NSBezierPath(ovalIn: earth), relativeCenterPosition: NSPoint(x: -0.4, y: 0.4))
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: earth).setClip()
        NSColor(calibratedRed: 0.45, green: 0.75, blue: 0.3, alpha: 0.9).setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - 5, y: center.y - 1, width: 6, height: 5)).fill()
        NSColor(calibratedRed: 0.95, green: 0.7, blue: 0.25, alpha: 0.85).setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x + 1, y: center.y - 5, width: 5, height: 4)).fill()
        NSGraphicsContext.restoreGraphicsState()

        // 고리의 앞쪽(아래) 절반
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: CGRect(x: ring.minX - 2, y: ring.minY - 2, width: ring.width + 4, height: ring.height / 2 + 2))
            .setClip()
        let front = NSBezierPath(ovalIn: ring)
        front.lineWidth = 2.6
        Broadcast.teal.setStroke()
        front.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// 은색 금속 글자: 검은 그림자, 빨강·파랑 색 번짐, 금속 그라데이션 순서로 겹쳐 그린다.
enum ChromeText {
    static func draw(_ string: String, font: NSFont, kern: CGFloat, at origin: CGPoint, in context: CGContext) {
        func layer(_ color: NSColor, _ offset: CGPoint) {
            NSAttributedString(string: string, attributes: [.font: font, .kern: kern, .foregroundColor: color])
                .draw(at: CGPoint(x: origin.x + offset.x, y: origin.y + offset.y))
        }
        layer(NSColor(calibratedWhite: 0, alpha: 0.8), CGPoint(x: 2, y: -2))
        layer(NSColor(calibratedRed: 1, green: 0.2, blue: 0.3, alpha: 0.45), CGPoint(x: -1.2, y: 0))
        layer(NSColor(calibratedRed: 0.2, green: 0.5, blue: 1, alpha: 0.45), CGPoint(x: 1.2, y: 0))

        let text = NSAttributedString(string: string, attributes: [.font: font, .kern: kern,
                                                                   .foregroundColor: NSColor.white])
        let size = text.size()
        guard let mask = mask(for: text, size: size) else { return layer(.white, .zero) }
        let rect = CGRect(origin: origin, size: CGSize(width: ceil(size.width), height: ceil(size.height)))
        context.saveGState()
        context.clip(to: rect, mask: mask)
        Broadcast.chrome.draw(in: rect, angle: -90)
        context.restoreGState()
    }

    /// 글자 모양의 회색조 마스크(흰색 = 칠할 곳). 레티나에 맞게 2배로 만든다.
    private static func mask(for text: NSAttributedString, size: CGSize) -> CGImage? {
        let scale: CGFloat = 2
        let width = Int(ceil(size.width) * scale), height = Int(ceil(size.height) * scale)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        text.draw(at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}

/// 보라→분홍 액자 안의 사진.
private final class FramedImage: NSView {
    init(image: CGImage) {
        super.init(frame: .zero)
        let view = NSImageView(image: NSImage(cgImage: image, size: .zero))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            view.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: Broadcast.magenta, ending: Broadcast.purple)?.draw(in: bounds, angle: -45)
        NSColor.black.setFill()
        bounds.insetBy(dx: 4, dy: 4).fill()
    }
}

/// VHS 화면처럼 가로 주사선과 잡티를 얹는다. 클릭은 아래로 통과한다.
private final class ScanlineOverlay: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0, alpha: 0.18).setFill()
        var y: CGFloat = 0
        while y < bounds.height {
            CGRect(x: 0, y: y, width: bounds.width, height: 1).fill()
            y += 3
        }
        var seed: UInt64 = 0xC0FFEE
        NSColor(calibratedWhite: 1, alpha: 0.07).setFill()
        for _ in 0..<220 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let px = CGFloat(seed >> 40 & 0xFFFF) / 65535 * bounds.width
            let py = CGFloat(seed >> 20 & 0xFFFF) / 65535 * bounds.height
            CGRect(x: px, y: py, width: 1, height: 1).fill()
        }
    }
}

private final class DashedRule: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 0, y: 0.5))
        path.line(to: CGPoint(x: bounds.width, y: 0.5))
        path.setLineDash([3, 3], count: 2, phase: 0)
        path.lineWidth = 1
        Broadcast.teal.withAlphaComponent(0.35).setStroke()
        path.stroke()
    }
}

/// 보라→분홍 그라데이션 단추. 첫 클릭부터 동작해 카드가 키 창이 아니어도 바로 눌린다.
private final class RetroButton: NSButton {
    private let run: () -> Void

    private let tabSelected: Bool?

    init(title: String, tabSelected: Bool? = nil, run: @escaping () -> Void) {
        self.tabSelected = tabSelected
        self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(fire)
        if let tabSelected {
            setAccessibilityRole(.radioButton)
            setAccessibilityValue(tabSelected ? 1 : 0)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var label: NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .font: Broadcast.font(Broadcast.boldFont, tabSelected == nil ? 11.5 : 14),
            .foregroundColor: tabSelected == true ? Broadcast.neon : Broadcast.text, .kern: 0.8,
        ])
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(label.size().width) + 22, height: tabSelected == nil ? 24 : 28)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 0.5, dy: 0.5)
        if let tabSelected {
            let size = label.size()
            let x = (bounds.width - size.width) / 2
            label.draw(at: CGPoint(x: x, y: (bounds.height - size.height) / 2))
            if tabSelected {
                Broadcast.neon.setFill()
                CGRect(x: x, y: 0, width: size.width, height: 2).fill()
            }
            return
        }
        let pressed = isHighlighted
        NSGradient(starting: pressed ? Broadcast.magenta : Broadcast.purple,
                   ending: pressed ? Broadcast.purple : Broadcast.magenta)?.draw(in: box, angle: 0)
        NSColor(calibratedWhite: 1, alpha: 0.35).setFill()
        CGRect(x: box.minX, y: box.maxY - 1, width: box.width, height: 1).fill()
        NSColor(calibratedWhite: 0, alpha: 0.5).setStroke()
        NSBezierPath(rect: box).stroke()
        let size = label.size()
        label.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }

    @objc private func fire() { run() }
}

/// 상태 카드의 작은 그래프. 막대는 채움 비율, 꺾은선은 최근 값의 흐름. 네온처럼 살짝 번지게 그린다.
private final class GraphView: NSView {
    enum Kind {
        case bar(Double)
        case spark([Double])
    }

    private let kind: Kind
    private let color: NSColor

    init(kind: Kind, color: NSColor) {
        self.kind = kind
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 1, dy: 1)
        switch kind {
        case .bar(let fraction):
            NSColor(calibratedWhite: 1, alpha: 0.08).setFill()
            box.fill()
            var fill = box
            fill.size.width = box.width * CGFloat(min(1, max(0, fraction)))
            NSGraphicsContext.saveGraphicsState()
            Broadcast.glow(color, radius: 4).set()
            color.setFill()
            fill.fill()
            NSGraphicsContext.restoreGraphicsState()
            // 눈금
            NSColor(calibratedWhite: 0, alpha: 0.45).setFill()
            for i in 1..<10 {
                CGRect(x: box.minX + box.width * CGFloat(i) / 10, y: box.minY, width: 1, height: box.height).fill()
            }
            Broadcast.teal.withAlphaComponent(0.4).setStroke()
            NSBezierPath(rect: box).stroke()

        case .spark(let values):
            Broadcast.teal.withAlphaComponent(0.3).setStroke()
            let base = NSBezierPath()
            base.move(to: CGPoint(x: box.minX, y: box.minY))
            base.line(to: CGPoint(x: box.maxX, y: box.minY))
            base.stroke()
            guard values.count > 1 else { return }
            // 최대 개수 기준으로 오른쪽 끝에 붙여 그린다. 모자란 앞부분은 비워 둔다.
            let slots = max(values.count, SystemMonitor.cpuHistoryLimit)
            let step = box.width / CGFloat(slots - 1)
            let startX = box.maxX - step * CGFloat(values.count - 1)
            let points = values.enumerated().map { i, v in
                CGPoint(x: startX + step * CGFloat(i), y: box.minY + box.height * CGFloat(min(1, max(0, v))))
            }
            let area = NSBezierPath()
            area.move(to: CGPoint(x: points[0].x, y: box.minY))
            points.forEach { area.line(to: $0) }
            area.line(to: CGPoint(x: points[points.count - 1].x, y: box.minY))
            area.close()
            color.withAlphaComponent(0.22).setFill()
            area.fill()
            let line = NSBezierPath()
            line.move(to: points[0])
            points.dropFirst().forEach { line.line(to: $0) }
            line.lineWidth = 1.6
            NSGraphicsContext.saveGraphicsState()
            Broadcast.glow(color, radius: 4).set()
            color.setStroke()
            line.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

private final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
