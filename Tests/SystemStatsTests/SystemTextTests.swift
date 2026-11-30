import Foundation
import Testing

@testable import SystemStats

@Suite struct SystemTextTests {
    @Test func formatsRates() {
        #expect(SystemText.rate(nil) == "측정 중")
        #expect(SystemText.rate(512) == "512 B/s")
        #expect(SystemText.rate(12 * 1024) == "12 KB/s")
        #expect(SystemText.rate(640 * 1024) == "640 KB/s")
        #expect(SystemText.rate(8.4 * 1024 * 1024) == "8.4 MB/s")
        #expect(SystemText.rate(1.5 * 1024 * 1024 * 1024) == "1.5 GB/s")
        #expect(SystemText.rate(-3) == "0 B/s")
    }

    @Test func formatsPercentAndDetails() {
        #expect(SystemText.percent(41.6) == "42%")
        #expect(SystemText.percent(nil) == "—")
        #expect(SystemText.cpuDetail(CPUUsage(user: 30.2, system: 11.8)) == "사용자 30 · 시스템 12")
        let usage = MemoryUsage(usedBytes: 10_900 * 1024 * 1024, totalBytes: 16 * Fixture.gibibyte)
        #expect(SystemText.memoryDetail(usage, pressure: .normal) == "10.6 / 16 GB · 압박 보통")
    }

    @Test func formatsBattery() {
        #expect(SystemText.batteryDetail(Fixture.battery(76)) == "약 1:30 남음")
        #expect(SystemText.batteryDetail(Fixture.battery(76, charging: true)) == "충전 중")
        #expect(SystemText.batteryDetail(Fixture.battery(100, external: true)) == "전원 연결됨")
        let calculating = BatteryReading(
            percent: 50, isCharging: false, isOnExternalPower: false, minutesToEmpty: nil)
        #expect(SystemText.batteryDetail(calculating) == "남은 시간 계산 중")
        #expect(SystemText.batterySymbol(18) == "battery.25percent")
        #expect(SystemText.batterySymbol(5) == "battery.0percent")
        #expect(SystemText.batterySymbol(nil) == "battery.100percent")
    }

    @Test func liveTextMatchesMockup() {
        var snapshot = SystemSnapshot()
        snapshot.cpu = CPUUsage(user: 71, system: 21)
        snapshot.battery = Fixture.battery(18)

        #expect(SystemText.liveText(.cpu, snapshot: snapshot) == "CPU 92%")
        #expect(SystemText.liveText(.battery, snapshot: snapshot) == "배터리 18%")
        #expect(SystemText.liveText(.memory, snapshot: snapshot) == "메모리 압박")
        #expect(SystemText.badge(.memory, pressure: .critical) == "위험")
        #expect(SystemText.badge(.memory, pressure: .normal) == "경고")
    }
}
