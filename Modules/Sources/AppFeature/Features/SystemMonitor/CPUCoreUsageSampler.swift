import Darwin
import SystemMonitor

/// The cumulative scheduler counters of one logical CPU. They wrap around at `UInt32.max`.
struct CPUCoreTicks: Equatable, Sendable {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32
}

enum CPUCoreUsageSampler {
    /// Busy fraction of each core since `previous`; `nil` without a baseline for the same cores.
    static func usages(previous: [CPUCoreTicks]?, current: [CPUCoreTicks]) -> [Double]? {
        guard let previous, current.isEmpty == false, previous.count == current.count else { return nil }
        return zip(previous, current).map { before, after in
            let busy = UInt64(after.user &- before.user)
                + UInt64(after.system &- before.system)
                + UInt64(after.nice &- before.nice)
            let total = busy + UInt64(after.idle &- before.idle)
            return total == 0 ? 0 : Double(busy) / Double(total)
        }
    }

    /// `nil` unless the topology names every core exactly once.
    static func groups(usages: [Double], topology: CPUCoreTopology) -> [SystemMonitorCPUCoreGroup]? {
        guard usages.isEmpty == false,
              topology.groups.flatMap(\.cpuIndices).sorted() == Array(usages.indices) else { return nil }
        return topology.groups.map { group in
            SystemMonitorCPUCoreGroup(kind: group.kind, usages: group.cpuIndices.map { usages[$0] })
        }
    }

    /// Ticks of every logical CPU, in logical CPU order.
    static func readTicks() -> [CPUCoreTicks]? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: info)),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }

        let stateCount = Int(CPU_STATE_MAX)
        guard Int(infoCount) >= Int(cpuCount) * stateCount else { return nil }
        return (0 ..< Int(cpuCount)).map { cpu in
            func ticks(_ state: Int32) -> UInt32 {
                UInt32(bitPattern: info[cpu * stateCount + Int(state)])
            }
            return CPUCoreTicks(
                user: ticks(CPU_STATE_USER),
                system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE),
                nice: ticks(CPU_STATE_NICE)
            )
        }
    }
}
