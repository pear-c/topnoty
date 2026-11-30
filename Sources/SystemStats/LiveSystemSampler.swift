import Darwin
import Foundation
import IOKit.ps

public protocol SystemSampling: Sendable {
    func sample() -> RawSample
}

/// Reads counters through public Mach, sysctl, IOKit power-source and getifaddrs calls only.
/// Nothing here opens a connection; network figures are the kernel's interface byte counters.
public struct LiveSystemSampler: SystemSampling {
    private let host = mach_host_self()

    public init() {}

    public func sample() -> RawSample {
        RawSample(
            cpu: cpuTicks(),
            memory: memoryPages(),
            physicalMemory: ProcessInfo.processInfo.physicalMemory,
            pressure: memoryPressure(),
            battery: BatteryDescription.reading(from: internalBatteryDescription()),
            network: networkCounters()
        )
    }

    func cpuTicks() -> CPUTicks? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            let size = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), size)
        }
        let stride = Int(CPU_STATE_MAX)
        let cores = (0..<Int(cpuCount)).map { core in
            let tick = { (state: Int32) in UInt32(bitPattern: info[core * stride + Int(state)]) }
            return CoreTicks(
                user: tick(CPU_STATE_USER),
                system: tick(CPU_STATE_SYSTEM),
                idle: tick(CPU_STATE_IDLE),
                nice: tick(CPU_STATE_NICE)
            )
        }
        return CPUTicks(cores: cores)
    }

    func memoryPages() -> MemoryPages? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else {
            return nil
        }
        return MemoryPages(
            pageSize: UInt64(pageSize),
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            wiredPages: UInt64(stats.wire_count),
            compressedPages: UInt64(stats.compressor_page_count)
        )
    }

    func memoryPressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        guard result == 0 else { return .normal }
        return MemoryPressure(rawValue: Int(level)) ?? .normal
    }

    func internalBatteryDescription() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard
                let description = IOPSGetPowerSourceDescription(info, source)?
                    .takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            return description
        }
        return nil
    }

    func networkCounters() -> NetworkCounters? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        var interfaces: [String: InterfaceBytes] = [:]
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let address = entry.pointee
            guard let family = address.ifa_addr?.pointee.sa_family,
                InterfaceFilter.counts(family: family, flags: address.ifa_flags),
                let data = address.ifa_data
            else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            interfaces[String(cString: address.ifa_name)] = InterfaceBytes(
                received: stats.ifi_ibytes, sent: stats.ifi_obytes)
        }
        return NetworkCounters(interfaces: interfaces)
    }
}

enum InterfaceFilter {
    /// Link-level entries carry the byte counters; loopback traffic never leaves the Mac.
    static func counts(family: sa_family_t, flags: UInt32) -> Bool {
        family == sa_family_t(AF_LINK)
            && flags & UInt32(IFF_LOOPBACK) == 0
            && flags & UInt32(IFF_UP) != 0
    }
}

enum BatteryDescription {
    static func reading(from description: [String: Any]?) -> BatteryReading? {
        guard let description,
            let current = description[kIOPSCurrentCapacityKey] as? Int,
            let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
        else { return nil }
        let minutes = description[kIOPSTimeToEmptyKey] as? Int
        return BatteryReading(
            percent: min(100, max(0, current * 100 / maximum)),
            isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
            isOnExternalPower: description[kIOPSPowerSourceStateKey] as? String
                == kIOPSACPowerValue,
            minutesToEmpty: minutes.flatMap { $0 > 0 ? $0 : nil }
        )
    }
}
