import AppKit
import SpriteKit

/// 테두리 없는 투명 패널. 키 창이 되지 않으므로 다른 앱의 입력 포커스를 빼앗지 않는다.
final class PetPanel: NSPanel {
    init(contentSize: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: contentSize),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = true
        // fullScreenAuxiliary를 넣지 않아 전체 화면 앱 위로는 올라가지 않는다.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// 소를 들어 올리면 창 윗부분(UFO 자리)이 화면 위로 나간다. macOS가 이를 막지 않게 한다.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 마우스 입력을 컨트롤러로 넘기는 SpriteKit 뷰.
final class PetView: SKView {
    weak var controller: PetController?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { controller?.mouseDown(at: NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { controller?.mouseDragged(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { controller?.mouseUp() }
    override func rightMouseDown(with event: NSEvent) { controller?.rightMouseDown(event, in: self) }
}
