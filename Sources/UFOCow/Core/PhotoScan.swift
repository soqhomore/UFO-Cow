import Foundation
import ImageIO

/// 사용자가 고른 폴더와 하위 폴더에서 사진 후보를 찾는다. 원본은 읽기만 한다.
enum PhotoScan {
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic"]
    /// 너무 큰 폴더에서 인덱스가 끝없이 커지지 않게 막는다.
    static let defaultLimit = 5000

    enum Result: Equatable {
        case photos([URL])
        /// 폴더가 없거나 읽기 권한이 없다.
        case unreadable
    }

    /// 숨김 파일, 심볼릭 링크(폴더 밖으로 이어질 수 있음), 클라우드에만 있는 파일은 건너뛴다.
    static func scan(folder: URL, limit: Int = defaultLimit) -> Result {
        let manager = FileManager.default
        guard (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) != nil else {
            return .unreadable
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey,
                                      .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let walker = manager.enumerator(at: folder, includingPropertiesForKeys: keys,
                                              options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                              errorHandler: { _, _ in true }) else { return .unreadable }
        var found: [URL] = []
        for case let url as URL in walker {
            guard extensions.contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true else { continue }
            if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current { continue }
            found.append(url)
            if found.count >= limit { break }
        }
        return .photos(found)
    }

    /// 화면용 썸네일만 만든다. 원본 전체를 메모리에 올리지 않고 원본 파일도 바꾸지 않는다.
    /// 손상 파일, 애니메이션·연속 이미지는 nil.
    static func thumbnail(of url: URL, maxPixel: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
              CGImageSourceGetCount(source) == 1 else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}
