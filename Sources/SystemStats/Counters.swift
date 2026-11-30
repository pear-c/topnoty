import Foundation

public struct CoreTicks: Sendable, Equatable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public struct CPUTicks: Sendable, Equatable {
    public var cores: [CoreTicks]

    public init(cores: [CoreTicks]) {
        self.cores = cores
    }
}

public enum MemoryPressure: Int, Sendable, Comparable, CaseIterable {
    case normal = 1
    case warning = 2
    case critical = 4

    public static func < (lhs: MemoryPressure, rhs: MemoryPressure) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct MemoryPages: Sendable, Equatable {
    public var pageSize: UInt64
    public var internalPages: UInt64
    public var purgeablePages: UInt64
    public var wiredPages: UInt64
    public var compressedPages: UInt64

    public init(
        pageSize: UInt64, internalPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64,
        compressedPages: UInt64
    ) {
        self.pageSize = pageSize
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
    }
}

public struct BatteryReading: Sendable, Equatable {
    public var percent: Int
    public var isCharging: Bool
    public var isOnExternalPower: Bool
    public var minutesToEmpty: Int?

    public init(percent: Int, isCharging: Bool, isOnExternalPower: Bool, minutesToEmpty: Int?) {
        self.percent = percent
        self.isCharging = isCharging
        self.isOnExternalPower = isOnExternalPower
        self.minutesToEmpty = minutesToEmpty
    }
}

public struct InterfaceBytes: Sendable, Equatable {
    public var received: UInt32
    public var sent: UInt32

    public init(received: UInt32, sent: UInt32) {
        self.received = received
        self.sent = sent
    }
}

public struct NetworkCounters: Sendable, Equatable {
    public var interfaces: [String: InterfaceBytes]

    public init(interfaces: [String: InterfaceBytes]) {
        self.interfaces = interfaces
    }
}

public struct RawSample: Sendable, Equatable {
    public var cpu: CPUTicks?
    public var memory: MemoryPages?
    public var physicalMemory: UInt64
    public var pressure: MemoryPressure
    public var battery: BatteryReading?
    public var network: NetworkCounters?

    public init(
        cpu: CPUTicks?, memory: MemoryPages?, physicalMemory: UInt64,
        pressure: MemoryPressure, battery: BatteryReading?, network: NetworkCounters?
    ) {
        self.cpu = cpu
        self.memory = memory
        self.physicalMemory = physicalMemory
        self.pressure = pressure
        self.battery = battery
        self.network = network
    }
}
