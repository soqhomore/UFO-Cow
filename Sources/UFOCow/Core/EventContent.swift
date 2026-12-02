import Foundation

/// 배달을 소가 하는 말과 연출로 바꾼다. 측정치와 사실은 지어내지 않고 실제 값을 말에 넣는다.
enum EventContent {
    static let photoLine = "네 저장고에서 파냈어."

    static let nonsenseLines = [
        "오늘은 중력이 좀 세네.",
        "소가 협조를 안 해 줘.",
        "아무것도 안 가져왔어. 그냥 왔어.",
    ]

    /// TMI: 확인된 사실을 먼저 말하고 농담을 붙인다.
    static func tmi(_ item: TMIItem) -> PetEvent {
        PetEvent(line: speech(item), isTestContent: false)
    }

    static func speech(_ item: TMIItem) -> String { "\(item.fact) \(item.petComment)" }

    /// 사진: 같은 납치 연출에 배달물만 사진으로 바꾼다. 파일 이름은 상세 카드에 있다.
    static func photo() -> PetEvent {
        PetEvent(line: photoLine, isTestContent: false)
    }

    /// pick(n)은 0..<n 중 하나를 고른다.
    static func nonsense(pick: (Int) -> Int) -> PetEvent {
        PetEvent(line: nonsenseLines[pick(nonsenseLines.count)], isTestContent: false, act: .failedAbduction)
    }

    static func alert(_ kind: AlertKind, snapshot: SystemSnapshot, now: Date,
                      isTestContent: Bool = false) -> PetEvent {
        let busy = (snapshot.freshCPU(at: now)?.value ?? 0) > AlertRules().cpuHigh
        let line: String
        var fact: String?
        switch kind {
        case .batteryCritical, .batteryLow:
            line = kind == .batteryCritical ? "지구인, 이번엔 진짜 콘센트 찾아." : "지구인, 콘센트 좀 찾아 봐."
            fact = snapshot.freshBattery(at: now).map { "배터리 \(percent($0.percent / 100)) 남았어." }
        case .diskLow:
            line = "여기 짐이 좀 많다."
            fact = snapshot.freshDisk(at: now).map {
                "남은 공간이 \(gb($0.availableGB))밖에 없어. 전체는 \(gb($0.totalGB))야."
            }
        case .cpuHigh:
            line = "안에서 엄청 열심히 일하고 있네."
            fact = snapshot.freshCPU(at: now).map { "CPU가 \(percent($0.value))로 1분 넘게 돌고 있어." }
        }
        // CPU가 바쁠 때는 회전 없이 조용히 알린다.
        return PetEvent(line: [line, fact].compactMap { $0 }.joined(separator: " "), isTestContent: isTestContent,
                        act: .alert(calm: kind == .cpuHigh || busy))
    }

    // MARK: 표기

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func gb(_ value: Double) -> String {
        String(format: value >= 100 ? "%.0fGB" : "%.1fGB", value)
    }
}
