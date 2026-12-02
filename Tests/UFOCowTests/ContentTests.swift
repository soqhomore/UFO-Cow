import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// 매번 같은 순서를 돌려주는 선택기.
private func cycling() -> (Int) -> Int {
    var n = 0
    return { count in defer { n += 1 }; return n % count }
}

@Suite struct ShuffleBagTests {
    @Test func 한_순환_안에서는_반복하지_않는다() {
        var bag = ShuffleBag<String>()
        let items = ["a", "b", "c", "d"]
        let pick = cycling()
        let first = (0..<4).compactMap { _ in bag.draw(from: items, pick: pick) }
        #expect(Set(first) == Set(items))
    }

    @Test func 새_순환의_첫_항목은_직전_항목이_아니다() {
        for choice in 0..<3 {
            var bag = ShuffleBag<String>()
            let items = ["a", "b", "c"]
            let drawn = (0..<3).compactMap { _ in bag.draw(from: items, pick: { _ in 0 }) }
            let next = bag.draw(from: items, pick: { min(choice, $0 - 1) })
            #expect(next != nil && next != drawn.last)
        }
    }

    @Test func 제외한_항목은_나오지_않고_모두_제외면_nil() {
        var bag = ShuffleBag<String>()
        for _ in 0..<10 {
            #expect(bag.draw(from: ["a", "b"], excluding: ["a"], pick: { $0 - 1 }) == "b")
        }
        #expect(bag.draw(from: ["a"], excluding: ["a"], pick: { _ in 0 }) == nil)
        #expect(bag.draw(from: [], pick: { _ in 0 }) == nil)
    }

    @Test func 항목이_하나면_계속_그것을_준다() {
        var bag = ShuffleBag<String>()
        #expect(bag.draw(from: ["a"], pick: { _ in 0 }) == "a")
        #expect(bag.draw(from: ["a"], pick: { _ in 0 }) == "a")
    }

    @Test func 저장했다_복원해도_순환이_이어진다() throws {
        var bag = ShuffleBag<String>()
        let items = ["a", "b", "c"]
        let pick = cycling()
        let a = bag.draw(from: items, pick: pick)!
        var restored = try JSONDecoder().decode(ShuffleBag<String>.self, from: JSONEncoder().encode(bag))
        let rest = (0..<2).compactMap { _ in restored.draw(from: items, pick: pick) }
        #expect(Set([a] + rest) == Set(items))
    }
}

@Suite struct TMIDataTests {
    static let fileURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/UFOCow/Resources/TMI/tmi.json")

    @Test func 앱에_포함된_TMI는_출처와_확인일을_갖는다() throws {
        let items = try TMILibrary.decode(Data(contentsOf: Self.fileURL))
        #expect(items.count >= 15)
        #expect(Set(items.map(\.id)).count == items.count)
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        for item in items {
            #expect(!item.fact.isEmpty && !item.petComment.isEmpty, "\(item.id)")
            #expect(item.sourceURL.hasPrefix("https://") && URL(string: item.sourceURL)?.host != nil, "\(item.id)")
            #expect(format.date(from: item.verifiedAt) != nil, "\(item.id)")
        }
    }
}

@Suite struct DeliveryLogTests {
    @Test func 최신이_앞에_오고_20개만_남는다() {
        var log = DeliveryLog()
        for i in 0..<25 {
            log.add(DeliveryRecord(date: Date(timeIntervalSince1970: Double(i)), kind: .tmi, line: "\(i)"))
        }
        #expect(log.records.count == 20)
        #expect(log.records.first?.line == "24")
        #expect(log.records.last?.line == "5")
    }

    @Test func 저장했다_복원할_수_있다() throws {
        var log = DeliveryLog()
        let record = DeliveryRecord(date: Date(timeIntervalSince1970: 100), kind: .photo, line: "x",
                                    photoPath: "/tmp/a.jpg")
        log.add(record)
        let restored = try JSONDecoder().decode(DeliveryLog.self, from: JSONEncoder().encode(log))
        #expect(restored == log)
        #expect(restored.record(record.id)?.photoPath == "/tmp/a.jpg")
    }
}

// MARK: 사진

private func makeTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ufocow-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func solidImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: 0.3, green: 0.6, blue: 0.2, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

private func writeImage(_ url: URL, type: UTType, width: Int = 40, height: Int = 30, frames: Int = 1) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames, nil)!
    for _ in 0..<frames { CGImageDestinationAddImage(destination, solidImage(width: width, height: height), nil) }
    CGImageDestinationFinalize(destination)
}

@Suite struct PhotoScanTests {
    @Test func 지원_형식만_하위_폴더까지_찾고_숨김과_링크는_건너뛴다() throws {
        let root = try makeTempDir()
        let outside = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: outside) }
        let fm = FileManager.default
        for name in ["a.jpg", "b.PNG", "c.heic", "d.gif", "e.txt", ".hidden.jpg"] {
            fm.createFile(atPath: root.appendingPathComponent(name).path, contents: Data([1]))
        }
        try fm.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        fm.createFile(atPath: root.appendingPathComponent("sub/f.jpeg").path, contents: Data([1]))
        fm.createFile(atPath: outside.appendingPathComponent("outside.jpg").path, contents: Data([1]))
        try fm.createSymbolicLink(at: root.appendingPathComponent("linkdir"), withDestinationURL: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent("link.jpg"),
                                  withDestinationURL: outside.appendingPathComponent("outside.jpg"))

        guard case .photos(let urls) = PhotoScan.scan(folder: root) else {
            Issue.record("폴더를 읽지 못함"); return
        }
        #expect(Set(urls.map(\.lastPathComponent)) == ["a.jpg", "b.PNG", "c.heic", "f.jpeg"])
    }

    @Test func 빈_폴더와_없는_폴더() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(PhotoScan.scan(folder: root) == .photos([]))
        #expect(PhotoScan.scan(folder: root.appendingPathComponent("nope")) == .unreadable)
    }

    @Test func 개수_상한을_넘지_않는다() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        for i in 0..<10 {
            FileManager.default.createFile(atPath: root.appendingPathComponent("\(i).jpg").path, contents: Data([1]))
        }
        guard case .photos(let urls) = PhotoScan.scan(folder: root, limit: 4) else { Issue.record(); return }
        #expect(urls.count == 4)
    }

    @Test func 큰_사진은_화면용_크기로_줄이고_원본은_그대로() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("big.png")
        writeImage(url, type: .png, width: 3000, height: 2000)
        let before = try Data(contentsOf: url)

        let thumb = try #require(PhotoScan.thumbnail(of: url, maxPixel: 480))
        #expect(max(thumb.width, thumb.height) <= 480)
        #expect(thumb.width > thumb.height)
        #expect(try Data(contentsOf: url) == before)
    }

    @Test func 손상_파일과_애니메이션은_썸네일을_만들지_않는다() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let broken = root.appendingPathComponent("broken.jpg")
        try Data((0..<512).map { UInt8($0 % 251) }).write(to: broken)
        #expect(PhotoScan.thumbnail(of: broken, maxPixel: 480) == nil)

        let animated = root.appendingPathComponent("anim.png")
        writeImage(animated, type: .gif, frames: 2)
        #expect(PhotoScan.thumbnail(of: animated, maxPixel: 480) == nil)
    }
}
