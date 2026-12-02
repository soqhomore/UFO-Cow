import AppKit
import SpriteKit

/// 소·UFO·광선·말풍선을 그리는 장면. 상태는 갖지 않고 PetPose를 절대값으로 적용만 한다.
final class PetScene: SKScene {
    /// 창은 바닥의 소부터 화면 위쪽 끝까지 늘어난다. 높이가 이보다 작아지지는 않는다.
    static let minimumSize = CGSize(width: 280, height: 360)

    // 배치 기준점 (pt). 소·쪽지·말풍선은 아래쪽 기준, UFO는 위쪽 기준이다.
    static let cowRest = CGPoint(x: 140, y: 62)
    static let groundY: CGFloat = 14
    static let ufoTopInset: CGFloat = 44
    static let payloadRest = CGPoint(x: 214, y: 26)
    /// 말풍선 아래 끝. 사진이 들어가 키가 커져도 소를 가리지 않게 아래 기준으로 놓는다.
    static let bubbleBottom: CGFloat = 146
    /// 상세 카드의 아래 끝 (창 아래에서부터).
    static let cardBottom: CGFloat = 112
    private static let beamTopOffset: CGFloat = 22
    private static let beamBottomY: CGFloat = 8
    /// 공중 정지 때 소의 중심과 UFO 중심 사이 거리.
    private static let cowUnderUFO: CGFloat = 62

    var ufoHover: CGPoint { CGPoint(x: Self.cowRest.x, y: size.height - Self.ufoTopInset) }

    /// 소가 바닥에서 UFO 바로 아래까지 올라가는 높이.
    var maxLift: CGFloat { max(0, ufoHover.y - Self.cowUnderUFO - Self.cowRest.y) }

    var onFrame: ((TimeInterval) -> Void)?

    private let cowRoot = SKNode()
    private let cowBody = PetScene.sprite("cow_body")
    /// 다리 묶음. UFO에 끌려갈 때는 이 묶음 전체가 흔들리고, 걷기·버둥거림은 다리 하나하나가 움직인다.
    private let cowLegs = SKNode()
    /// 뒷다리 둘, 앞다리 둘 순서. 각자 위쪽 끝을 축으로 돈다.
    private let legs = PetScene.legSprites()
    private let cowTail = PetScene.sprite("cow_tail")
    private let shadow = PetScene.sprite("shadow")
    private let ufoRoot = SKNode()
    private let ufoBody = PetScene.sprite("ufo_body")
    private var ufoLights: [SKSpriteNode] = []
    private let beam = PetScene.sprite("beam")
    private let payload = PetScene.sprite("note")
    private let noteTexture: SKTexture?
    private let noteSize: CGSize
    private var bubble: SKNode?

    private static let beamTint = NSColor(calibratedRed: 0.55, green: 1.0, blue: 0.3, alpha: 1)

    override init(size: CGSize) {
        noteTexture = payload.texture
        noteSize = payload.size
        super.init(size: size)
        backgroundColor = .clear
        scaleMode = .resizeFill
        buildNodes()
        apply(.rest, time: 0)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func update(_ currentTime: TimeInterval) {
        onFrame?(CACurrentMediaTime())
    }

    /// 창 높이가 바뀌면 광선이 UFO에서 바닥까지 닿도록 세로로 늘린다.
    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        let unscaledHeight = beam.size.height / beam.yScale
        let length = ufoHover.y - Self.beamTopOffset - Self.beamBottomY
        beam.yScale = max(1, length) / unscaledHeight
    }

    // MARK: 구성

    /// 리소스의 PNG는 Retina 2x 픽셀이므로 pt 크기는 절반이다.
    private static func sprite(_ name: String) -> SKSpriteNode {
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Sprites")
        guard let url, let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            NSLog("UFOCow: 스프라이트 %@ 를 찾지 못해 자리표시 사각형을 씁니다.", name)
            return SKSpriteNode(color: .magenta, size: CGSize(width: 20, height: 20))
        }
        let texture = SKTexture(cgImage: cg)
        texture.filteringMode = .linear
        return SKSpriteNode(texture: texture, size: CGSize(width: cg.width / 2, height: cg.height / 2))
    }

    /// cow_legs.png(160×64px)에서 다리 네 개를 잘라 낸다. 가로 픽셀 범위는 그림에서 잰 값이다.
    private static let legColumns: [ClosedRange<Int>] = [17...32, 33...49, 111...126, 127...142]

    private static func legSprites() -> [SKSpriteNode] {
        let sheet = sprite("cow_legs")
        guard let texture = sheet.texture else { return [sheet] }
        let pixels = texture.size()
        return legColumns.map { column in
            let x = CGFloat(column.lowerBound) / pixels.width
            let width = CGFloat(column.count) / pixels.width
            let leg = SKSpriteNode(texture: SKTexture(rect: CGRect(x: x, y: 0, width: width, height: 1), in: texture),
                                   size: CGSize(width: CGFloat(column.count) / 2, height: pixels.height / 2))
            leg.anchorPoint = CGPoint(x: 0.5, y: 1)
            // 원래 한 장짜리 그림의 가운데가 묶음의 원점이다.
            leg.position = CGPoint(x: (CGFloat(column.lowerBound + column.upperBound + 1) / 2 - pixels.width / 2) / 2,
                                   y: 0)
            return leg
        }
    }

    private func buildNodes() {
        shadow.position = CGPoint(x: Self.cowRest.x - 6, y: Self.groundY)
        shadow.zPosition = 0
        addChild(shadow)

        // 광선은 소 뒤에 깔고, 소에는 연두색을 얹어 광선 안에 있는 느낌을 준다.
        beam.anchorPoint = CGPoint(x: 0.5, y: 1)
        beam.zPosition = 1
        beam.blendMode = .add
        addChild(beam)

        cowRoot.zPosition = 2
        addChild(cowRoot)
        cowRoot.addChild(cowBody)

        cowLegs.position = CGPoint(x: -10, y: -16)
        cowLegs.zPosition = -1
        cowBody.addChild(cowLegs)
        for leg in legs { cowLegs.addChild(leg) }

        cowTail.anchorPoint = CGPoint(x: 0.8, y: 0.97)
        // 꼬리 윗끝을 둥근 엉덩이 윤곽 안쪽에 고정한다.
        cowTail.position = CGPoint(x: -42, y: 0)
        cowTail.zPosition = -1
        cowBody.addChild(cowTail)

        payload.zPosition = 3
        addChild(payload)

        ufoRoot.zPosition = 4
        addChild(ufoRoot)
        ufoRoot.addChild(ufoBody)
        // 접시 아래쪽 테두리를 따라 조명을 놓고 순서대로 밝혀 회전하는 인상을 준다.
        let rx: CGFloat = 61, ry: CGFloat = 15, centerY: CGFloat = -6.5
        for i in 0..<7 {
            let angle = CGFloat.pi * (1.12 + 0.76 * CGFloat(i) / 6)
            let light = Self.sprite("ufo_light")
            light.size = CGSize(width: 10, height: 10)
            light.position = CGPoint(x: rx * cos(angle), y: centerY + ry * sin(angle))
            light.blendMode = .add
            ufoBody.addChild(light)
            ufoLights.append(light)
        }
    }

    // MARK: 적용

    func apply(_ pose: PetPose, time: TimeInterval) {
        let lift = CGFloat(pose.cowLift)
        cowRoot.position = CGPoint(x: Self.cowRest.x, y: Self.cowRest.y + lift)
        cowRoot.zRotation = CGFloat(pose.cowRotation)
        cowRoot.xScale = CGFloat(pose.cowScaleX)
        cowRoot.yScale = CGFloat(pose.cowScaleY)
        cowLegs.zRotation = CGFloat(pose.legSwing)
        applyLimbs(time: time)

        let height = min(1, lift / 140)
        shadow.setScale(1 - 0.55 * height)
        shadow.alpha = 0.55 * (1 - 0.6 * height)

        let tint = CGFloat(min(1, pose.beamAlpha / 0.85)) * 0.35
        for node in [cowBody, cowTail] + legs {
            node.color = Self.beamTint
            node.colorBlendFactor = tint
        }

        let ufoX = ufoHover.x + CGFloat(pose.ufoOffsetX)
        let ufoY = ufoHover.y + CGFloat(pose.ufoBob)
        ufoRoot.position = CGPoint(x: ufoX, y: ufoY)
        ufoRoot.zRotation = CGFloat(pose.ufoTilt)
        ufoRoot.alpha = CGFloat(pose.ufoAlpha)
        ufoRoot.isHidden = pose.ufoAlpha <= 0

        beam.position = CGPoint(x: ufoX, y: ufoY - Self.beamTopOffset)
        beam.alpha = CGFloat(pose.beamAlpha)
        beam.isHidden = pose.beamAlpha <= 0

        payload.alpha = CGFloat(pose.payloadAlpha)
        payload.isHidden = pose.payloadAlpha <= 0
        payload.position = CGPoint(x: Self.payloadRest.x,
                                   y: Self.payloadRest.y + 30 * CGFloat(1 - pose.payloadAlpha))

        if !ufoRoot.isHidden {
            for (i, light) in ufoLights.enumerated() {
                let wave = cos(time * 7 - Double(i) * 0.9)
                light.alpha = CGFloat(0.35 + 0.65 * max(0, wave))
            }
        }
    }

    // MARK: 말풍선

    /// 배달물을 사진으로 바꾼다. nil이면 기본 쪽지.
    func setPayload(_ image: CGImage?) {
        guard let image else {
            payload.texture = noteTexture
            payload.size = noteSize
            return
        }
        let side: CGFloat = 46
        let scale = side / CGFloat(max(image.width, image.height))
        payload.texture = SKTexture(cgImage: image)
        payload.size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    }

    func showBubble(for event: PetEvent, image: CGImage? = nil) {
        hideBubble(animated: false)
        let node = SKNode()
        node.zPosition = 10

        // 긴 말(TMI)은 글자를 조금 줄이고 폭을 넓혀 줄 수를 줄인다.
        let long = event.line.count > 40
        let font = NSFont(name: Broadcast.bodyFont, size: long ? 14 : 15) ?? .boldSystemFont(ofSize: 14)
        // 줄 사이를 글자 크기의 0.7배만큼 띄운다. 줄바꿈은 wrapByWords가 미리 넣는다.
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = font.pointSize * 0.7
        paragraph.alignment = .left
        let text = SKLabelNode(attributedText: NSAttributedString(
            string: Self.wrapByWords(event.line, font: font, width: long ? 236 : 210),
            attributes: [.font: font, .foregroundColor: NSColor(calibratedWhite: 0.08, alpha: 1),
                         .paragraphStyle: paragraph]))
        text.numberOfLines = 0
        text.horizontalAlignmentMode = .center
        text.verticalAlignmentMode = .center

        var tag: SKLabelNode?
        if event.isTestContent {
            let label = SKLabelNode(text: "테스트 문구")
            label.fontName = Broadcast.bodyFont
            label.fontSize = 10
            label.fontColor = NSColor(calibratedRed: 0.55, green: 0.2, blue: 0.15, alpha: 1)
            label.horizontalAlignmentMode = .center
            label.verticalAlignmentMode = .center
            tag = label
        }

        // 사진 배달이면 흰 테두리를 두른 사진을 맨 위에 놓는다.
        var photo: SKNode?
        if let image {
            let scale = min(170 / CGFloat(image.width), 120 / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            let frame = SKSpriteNode(color: .white, size: CGSize(width: size.width + 8, height: size.height + 8))
            let picture = SKSpriteNode(texture: SKTexture(cgImage: image), size: size)
            frame.addChild(picture)
            photo = frame
        }

        let textSize = text.frame.size
        let tagHeight: CGFloat = tag == nil ? 0 : 14
        let photoHeight: CGFloat = photo.map { $0.frame.height + 6 } ?? 0
        let width = max(textSize.width, tag?.frame.width ?? 0, photo?.frame.width ?? 0) + 24
        let height = textSize.height + tagHeight + photoHeight + 16
        let box = SKShapeNode(path: Self.bubbleOutline(width: width, height: height))
        box.zPosition = -1
        box.fillColor = NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.93, alpha: 0.97)
        box.strokeColor = NSColor(calibratedWhite: 0.15, alpha: 1)
        box.lineWidth = 1.5

        node.addChild(box)
        if let photo {
            photo.position = CGPoint(x: 0, y: height / 2 - 8 - tagHeight - (photoHeight - 6) / 2)
            node.addChild(photo)
        }
        text.position = CGPoint(x: 0, y: height / 2 - 8 - tagHeight - photoHeight - textSize.height / 2)
        node.addChild(text)
        if let tag {
            tag.position = CGPoint(x: 0, y: height / 2 - 11)
            node.addChild(tag)
        }

        node.position = CGPoint(x: Self.cowRest.x, y: Self.bubbleBottom + height / 2)
        node.alpha = 0
        node.run(.fadeIn(withDuration: 0.12))
        addChild(node)
        bubble = node
    }

    private static func bubbleOutline(width: CGFloat, height: CGFloat) -> CGPath {
        let right = width / 2, top = height / 2
        let left = -right, bottom = -top
        let radius = min(8, right, top)
        let tailHalfWidth = min(7, right - radius)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -tailHalfWidth, y: bottom))
        path.addLine(to: CGPoint(x: -2, y: bottom - 12))
        path.addLine(to: CGPoint(x: tailHalfWidth, y: bottom))
        let corners = [CGPoint(x: right, y: bottom), CGPoint(x: right, y: top),
                       CGPoint(x: left, y: top), CGPoint(x: left, y: bottom)]
        for (corner, next) in zip(corners, corners.dropFirst() + [corners[0]]) {
            path.addArc(tangent1End: corner, tangent2End: next, radius: radius)
        }
        path.closeSubpath()
        return path
    }

    /// 한국어가 단어 중간에서 끊기지 않게 띄어쓰기(어절) 단위로 줄을 나눈다.
    /// 한 어절이 폭보다 길면 그 어절만 한 줄을 차지한다.
    private static func wrapByWords(_ text: String, font: NSFont, width: CGFloat) -> String {
        func measure(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ").map(String.init) {
            let candidate = current.isEmpty ? word : current + " " + word
            if current.isEmpty || measure(candidate) <= width {
                current = candidate
            } else {
                lines.append(current)
                current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.joined(separator: "\n")
    }

    func hideBubble(animated: Bool) {
        guard let node = bubble else { return }
        bubble = nil
        if animated {
            node.run(.sequence([.fadeOut(withDuration: 0.15), .removeFromParent()]))
        } else {
            node.removeFromParent()
        }
    }

    private static func label(_ text: String, size: CGFloat, color: NSColor,
                              font: String = Broadcast.bodyFont) -> SKLabelNode {
        let label = SKLabelNode(text: text)
        label.fontName = font
        label.fontSize = size
        label.fontColor = color
        label.verticalAlignmentMode = .center
        return label
    }

    // MARK: 다리·꼬리 움직임

    /// 다리·꼬리·몸통의 작은 움직임. SKAction 대신 시작 시각으로부터 매 프레임 직접 계산한다.
    /// 장면이 시스템에 의해 일시 정지되거나 그리기가 멈췄다 돌아와도 중간에 굳거나 완료 신호를 잃지 않는다.
    private enum Limbs {
        case rest
        case walk(since: TimeInterval)
        case carry(since: TimeInterval)
        case land(since: TimeInterval, fromTilt: CGFloat)
        case twitch(since: TimeInterval)
    }

    private var limbs = Limbs.rest
    private var carryTilt: CGFloat = 0

    static let twitchDuration: TimeInterval = 0.54
    private static let walkStep = 0.32
    private static let twitchKeys: [(value: CGFloat, duration: Double)] = [(0.35, 0.12), (-0.2, 0.14), (0.22, 0.12), (0, 0.16)]
    private static let landKeys: [(value: CGFloat, duration: Double)] = [(0.84, 0.07), (1.06, 0.11), (1, 0.12)]
    private static let landTiltDuration = 0.07

    /// 소가 바라보는 방향. 그림은 오른쪽을 보고 있으므로 왼쪽이면 몸을 뒤집는다.
    func setFacing(left: Bool) {
        cowBody.xScale = left ? -1 : 1
    }

    /// 대각선 다리끼리 짝지어 번갈아 내딛고, 몸을 살짝 들썩이며 꼬리를 흔든다. 창 이동은 컨트롤러가 한다.
    func startWalkCycle() { setLimbs(.walk(since: CACurrentMediaTime())) }

    func stopWalkCycle() {
        if case .walk = limbs { setLimbs(.rest) }
    }

    /// 드래그로 들려 있는 동안: 다리와 꼬리를 허우적거린다. 흔들림 각도는 setCarryTilt로 준다.
    func startCarry() {
        carryTilt = 0
        setLimbs(.carry(since: CACurrentMediaTime()))
    }

    /// 몸이 마우스를 따라오며 대롱대롱 흔들리는 각도.
    func setCarryTilt(_ angle: CGFloat) {
        carryTilt = angle
        cowBody.zRotation = angle
    }

    /// 내려놓기. 살짝 찌그러졌다가 원래 크기·각도로 돌아온다.
    func endCarry(animated: Bool) {
        setLimbs(animated ? .land(since: CACurrentMediaTime(), fromTilt: carryTilt) : .rest)
        carryTilt = 0
    }

    func playIdleTwitch() { setLimbs(.twitch(since: CACurrentMediaTime())) }

    func stopIdleTwitch() {
        if case .twitch = limbs { setLimbs(.rest) }
    }

    private func setLimbs(_ next: Limbs) {
        limbs = next
        applyLimbs(time: CACurrentMediaTime())
    }

    private func applyLimbs(time: TimeInterval) {
        var legAngles = [CGFloat](repeating: 0, count: legs.count)
        var tail: CGFloat = 0
        var bob: CGFloat = 0
        var bodyScaleY: CGFloat = 1
        var bodyRotation: CGFloat = 0

        switch limbs {
        case .rest:
            break
        case .walk(let since):
            let t = time - since
            let step = Self.walkStep
            for i in legAngles.indices {
                // 뒷다리 하나와 반대쪽 앞다리 하나가 같은 박자로 움직인다.
                let swing: CGFloat = (i == 0 || i == 3) ? 0.3 : -0.3
                legAngles[i] = swing * CGFloat(sin(.pi * t / step))
            }
            bob = 1.5 * CGFloat(0.5 - 0.5 * cos(2 * .pi * t / step))
            tail = 0.03 + 0.15 * CGFloat(sin(2 * .pi * t / (step * 3)))
        case .carry(let since):
            let t = time - since
            // 다리마다 박자를 어긋나게 해서 제각각 허우적거린다.
            for i in legAngles.indices {
                let kick = 0.08 + 0.015 * Double(i)
                let wave = CGFloat(sin(.pi * t / kick))
                legAngles[i] = i % 2 == 0 ? 0.05 + 0.4 * wave : -0.4 * wave
            }
            tail = 0.075 + 0.375 * CGFloat(sin(.pi * t / 0.12))
            bodyRotation = carryTilt
        case .land(let since, let fromTilt):
            let t = time - since
            if let scale = Self.keyframe(Self.landKeys, from: 1, at: t) {
                bodyScaleY = scale
                bodyRotation = fromTilt * (1 - Self.ease(min(1, t / Self.landTiltDuration)))
            } else {
                limbs = .rest
            }
        case .twitch(let since):
            if let angle = Self.keyframe(Self.twitchKeys, from: 0, at: time - since) {
                tail = angle
            } else {
                limbs = .rest
            }
        }

        for (leg, angle) in zip(legs, legAngles) { leg.zRotation = angle }
        cowTail.zRotation = tail
        cowBody.position = CGPoint(x: 0, y: bob)
        cowBody.yScale = bodyScaleY
        cowBody.zRotation = bodyRotation
    }

    /// 구간마다 부드럽게 다음 값으로 옮겨 간다. 마지막 구간이 끝났으면 nil.
    private static func keyframe(_ keys: [(value: CGFloat, duration: Double)], from start: CGFloat,
                                 at t: Double) -> CGFloat? {
        var value = start
        var elapsed = t
        for key in keys {
            if elapsed < key.duration {
                return value + (key.value - value) * ease(elapsed / key.duration)
            }
            elapsed -= key.duration
            value = key.value
        }
        return nil
    }

    private static func ease(_ x: Double) -> CGFloat {
        let x = max(0, min(1, x))
        return CGFloat(x * x * (3 - 2 * x))
    }

    // MARK: 클릭 판정과 검증

    /// 소와 말풍선 위에서만 마우스를 받는다. 나머지 투명 영역은 아래 앱으로 넘긴다.
    func isInteractive(at point: CGPoint) -> Bool {
        if cowRoot.calculateAccumulatedFrame().insetBy(dx: 4, dy: 4).contains(point) { return true }
        if let bubble, bubble.calculateAccumulatedFrame().contains(point) { return true }
        return false
    }

    var cowFrame: CGRect { cowRoot.calculateAccumulatedFrame() }

    /// 반복 재생 후 기본값으로 돌아왔는지 비교하기 위한 노드 값.
    func snapshot() -> [String: Double] {
        var values: [String: Double] = [:]
        let nodes: [(String, SKNode)] = [("cowRoot", cowRoot), ("cowBody", cowBody), ("cowLegs", cowLegs),
                                         ("cowTail", cowTail), ("shadow", shadow), ("ufoRoot", ufoRoot),
                                         ("beam", beam), ("payload", payload)]
            + legs.enumerated().map { ("leg\($0.offset)", $0.element as SKNode) }
        for (name, node) in nodes {
            values["\(name).x"] = Double(node.position.x)
            values["\(name).y"] = Double(node.position.y)
            values["\(name).rotation"] = Double(node.zRotation)
            values["\(name).xScale"] = Double(node.xScale)
            values["\(name).yScale"] = Double(node.yScale)
            values["\(name).alpha"] = Double(node.alpha)
        }
        return values
    }
}
