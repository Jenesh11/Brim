import BrimCore
import CoreGraphics
import Foundation
import Testing

@Suite("Formatting")
struct FormattingTests {
    @Test func clock() {
        #expect(BrimFormat.clock(5) == "0:05")
        #expect(BrimFormat.clock(754) == "12:34")
        #expect(BrimFormat.clock(3_723) == "1:02:03")
        #expect(BrimFormat.clock(0.2, roundingUp: true) == "0:01")
        #expect(BrimFormat.clock(-4) == "0:00")
    }

    @Test func compactDuration() {
        #expect(BrimFormat.compactDuration(45) == "45s")
        #expect(BrimFormat.compactDuration(25 * 60) == "25m")
        #expect(BrimFormat.compactDuration(65 * 60) == "1h 5m")
        #expect(BrimFormat.compactDuration(120 * 60) == "2h")
    }

    @Test func age() {
        let now = Date(timeIntervalSince1970: 100_000)
        #expect(BrimFormat.age(of: now.addingTimeInterval(-10), now: now) == "now")
        #expect(BrimFormat.age(of: now.addingTimeInterval(-300), now: now) == "5m")
        #expect(BrimFormat.age(of: now.addingTimeInterval(-7_200), now: now) == "2h")
        #expect(BrimFormat.age(of: now.addingTimeInterval(-172_800), now: now) == "2d")
    }

    @Test func percent() {
        #expect(BrimFormat.percent(0.424) == "42%")
        #expect(BrimFormat.percent(3) == "100%")
    }
}

@Suite("System maths")
struct SystemMathTests {
    @Test func cpuUsageAcrossCores() {
        let before = [CPUTicks(user: 100, system: 50, idle: 850, nice: 0), CPUTicks(user: 0, system: 0, idle: 1_000, nice: 0)]
        let after = [CPUTicks(user: 150, system: 100, idle: 900, nice: 0), CPUTicks(user: 0, system: 0, idle: 1_150, nice: 0)]
        // Core 1: 100 busy of 150. Core 2: 0 busy of 150. Overall 100 / 300.
        #expect(abs(SystemMath.cpuUsage(previous: before, current: after) - 1.0 / 3.0) < 0.0001)
        #expect(SystemMath.cpuUsage(previous: [], current: after) == 0)
    }

    @Test func counterResetsReadAsZero() {
        #expect(SystemMath.rate(previous: 1_000, current: 3_000, interval: 2) == 1_000)
        #expect(SystemMath.rate(previous: 5_000, current: 10, interval: 2) == 0)
    }

    @Test func sampleHistoryKeepsTheNewestValues() {
        var history = SampleHistory(capacity: 3)
        [1, 2, 3, 4].forEach { history.append(Double($0)) }
        #expect(history.values == [2, 3, 4])
        #expect(history.peak == 4)
    }
}

@Suite("Notch geometry")
struct NotchGeometryTests {
    @Test func measuresTheCameraHousing() {
        // A 1710-point-wide MacBook Air display with a 208-point notch.
        let size = NotchGeometry.notchSize(screenWidth: 1_710, safeAreaTop: 37.5, leftAreaWidth: 751, rightAreaWidth: 751)
        #expect(size == CGSize(width: 208, height: 37.5))
        #expect(NotchGeometry.notchSize(screenWidth: 1_920, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil) == nil)
    }

    @Test func centresOnTheScreenTop() {
        let screen = CGRect(x: 0, y: 0, width: 1_000, height: 800)
        let rect = NotchGeometry.topCentered(CGSize(width: 200, height: 40), in: screen)
        #expect(rect == CGRect(x: 400, y: 760, width: 200, height: 40))
        let hit = NotchGeometry.hitRect(for: rect, horizontalSlop: 10, bottomSlop: 5)
        #expect(hit == CGRect(x: 390, y: 755, width: 220, height: 45))
    }
}
