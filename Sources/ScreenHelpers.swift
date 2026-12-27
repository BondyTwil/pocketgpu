import Combine
import Foundation
import SwiftUI

// Stable repeating timer that survives parent SwiftUI view rebuilds.
final class RepeatingTick: ObservableObject {
    let fired = PassthroughSubject<Date, Never>()
    private var timer: Timer?

    init(every seconds: TimeInterval) {
        let t = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            self?.fired.send(Date())
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    deinit {
        timer?.invalidate()
    }
}

// Thermal state indicator colors and labels shared by DeviceStatus.
enum ThermalSignal {
    static func color(_ t: ProcessInfo.ThermalState) -> Color {
        switch t {
        case .nominal: return .green
        case .fair: return .yellow
        default: return .red
        }
    }

    static func text(_ t: ProcessInfo.ThermalState) -> String {
        switch t {
        case .nominal: return L("正常", "Normal")
        case .fair: return L("やや高い", "Warm")
        case .serious: return L("高い", "Hot")
        case .critical: return L("危険", "Critical")
        @unknown default: return "?"
        }
    }
}
