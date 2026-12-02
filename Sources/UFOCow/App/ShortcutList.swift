import AppKit

enum HomeTab: String, CaseIterable {
    case status, shortcuts

    var title: String { self == .status ? "내 상태" : "단축키 현황" }
}

private final class ShortcutDocument: NSView {
    override var isFlipped: Bool { true }
}

func shortcutList(width: CGFloat, entries: [ShortcutEntry]) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
    scroll.heightAnchor.constraint(equalToConstant: 224).isActive = true
    let document = ShortcutDocument()
    // 스크롤 막대가 항상 표시되는 시스템 설정에서도 오른쪽 키가 가려지지 않게 한다.
    let inner = width - 20
    var y: CGFloat = 0
    for (section, rows) in ShortcutEntry.groups(entries) {
        if y > 0 { y += 8 }
        let heading = NSTextField(labelWithString: section)
        heading.font = Broadcast.font(Broadcast.boldFont, 11)
        heading.textColor = Broadcast.teal
        heading.sizeToFit()
        heading.frame.size.width = min(inner, heading.frame.width)
        heading.toolTip = section
        heading.setFrameOrigin(CGPoint(x: 0, y: y + 3))
        document.addSubview(heading)
        y += 24
        for entry in rows {
            let name = entry.name, keys = entry.keys
            let label = NSTextField(labelWithString: name)
            label.font = Broadcast.font(Broadcast.bodyFont, 13)
            label.textColor = Broadcast.text
            label.sizeToFit()
            label.setFrameOrigin(CGPoint(x: 0, y: y + (25 - label.frame.height) / 2))
            document.addSubview(label)

            let combo = NSTextField(labelWithString: keys)
            combo.font = .systemFont(ofSize: 14, weight: .semibold)
            combo.textColor = Broadcast.text
            combo.sizeToFit()
            combo.frame.size.width = 98
            combo.alignment = .left
            label.frame.size.width = min(label.frame.width, inner - combo.frame.width - 8)
            combo.lineBreakMode = .byTruncatingTail
            label.lineBreakMode = .byTruncatingTail
            combo.toolTip = keys
            label.toolTip = entry.hint ?? name
            combo.setFrameOrigin(CGPoint(x: inner - combo.frame.width, y: y + (25 - combo.frame.height) / 2))
            document.addSubview(combo)
            y += 25
        }
    }
    document.frame = CGRect(x: 0, y: 0, width: inner, height: y)
    scroll.documentView = document
    return scroll
}
