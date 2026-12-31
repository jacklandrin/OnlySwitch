import Darwin
import Dispatch
import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

struct MacSystemMonitorCollectorTests {
    @Test(arguments: [
        ("sp78", [UInt8(0x2E), 0x80], 46.5),
        ("sp78", [UInt8(0x15), 0x00], 21.0),
        ("flt ", [UInt8(0x00), 0x00, 0x3A, 0x42], 46.5)
    ])
    func temperatureCodecDecodesSupportedSMCPayloads(
        dataType: String,
        bytes: [UInt8],
        expectedCelsius: Double
    ) {
        let decoded = SMCTemperatureCodec.decode(
            dataType: fourCharacterCode(dataType),
            bytes: bytes
        )

        #expect(decoded == expectedCelsius)
    }

    @Test(arguments: [
        ("sp78", [UInt8(0x2E)]),
        ("flt ", [UInt8(0x00), 0x00, 0x3A]),
        ("ui32", [UInt8(0x00), 0x00, 0x00, 0x2E]),
        ("flt ", [UInt8(0x00), 0x00, 0x80, 0x7F]),
        ("flt ", [UInt8(0x00), 0x00, 0xC0, 0x7F])
    ])
    func temperatureCodecRejectsUnsupportedMalformedAndNonFinitePayloads(
        dataType: String,
        bytes: [UInt8]
    ) {
        let decoded = SMCTemperatureCodec.decode(
            dataType: fourCharacterCode(dataType),
            bytes: bytes
        )

        #expect(decoded == nil)
    }

    @Test(arguments: [
        (10.0, true),
        (124.9, true),
        (9.9, false),
        (125.0, false),
        (-1.0, false),
        (Double.infinity, false),
        (Double.nan, false)
    ])
    func temperaturePlausibilityBoundsPreventBogusSensorValues(
        celsius: Double,
        isPlausible: Bool
    ) {
        #expect(SMCTemperatureCodec.isPlausible(celsius) == isPlausible)
    }

    @Test
    func sensorKeySelectionKeepsCPUAndGPUClassesSeparate() {
        let cpuPerformance = fourCharacterCode("Tp0P")
        let cpuEfficiency = fourCharacterCode("Te0P")
        let m3CPU = fourCharacterCode("Tf04")
        let m3GPU = fourCharacterCode("Tf14")
        let gpu = fourCharacterCode("Tg0P")

        #expect(SMCTemperatureCodec.isCPUKey(cpuPerformance, chipModel: "Apple M4 Max"))
        #expect(SMCTemperatureCodec.isCPUKey(cpuEfficiency, chipModel: "Apple M4 Max"))
        #expect(SMCTemperatureCodec.isCPUKey(m3CPU, chipModel: "Apple M3 Max"))
        #expect(SMCTemperatureCodec.isCPUKey(m3GPU, chipModel: "Apple M3 Max") == false)
        #expect(SMCTemperatureCodec.isCPUKey(m3CPU, chipModel: "Apple M4 Max") == false)
        #expect(SMCTemperatureCodec.isCPUKey(gpu, chipModel: "Apple M4 Max") == false)
        #expect(SMCTemperatureCodec.isGPUKey(m3GPU, chipModel: "Apple M3 Max"))
        #expect(SMCTemperatureCodec.isGPUKey(m3CPU, chipModel: "Apple M3 Max") == false)
        #expect(SMCTemperatureCodec.isGPUKey(gpu, chipModel: "Apple M4 Max"))
        #expect(SMCTemperatureCodec.isGPUKey(cpuPerformance, chipModel: "Apple M4 Max") == false)
    }

    @Test
    func resetNetworkCounterProducesZeroRate() {
        #expect(NetworkRate.delta(current: 20, previous: 40, seconds: 1) == 0)
    }

    @Test
    func networkCountersUseOnlyOneLinkLayerEntryPerActiveInterface() {
        var seenNames = Set<String>()

        #expect(NetworkInterfaceFilter.shouldInclude(
            family: sa_family_t(AF_INET),
            flags: UInt32(IFF_UP),
            name: "en0",
            seenNames: &seenNames
        ) == false)
        #expect(NetworkInterfaceFilter.shouldInclude(
            family: sa_family_t(AF_LINK),
            flags: UInt32(IFF_UP),
            name: "en0",
            seenNames: &seenNames
        ))
        #expect(NetworkInterfaceFilter.shouldInclude(
            family: sa_family_t(AF_LINK),
            flags: UInt32(IFF_UP),
            name: "en0",
            seenNames: &seenNames
        ) == false)
    }

    @Test(arguments: [
        (DispatchSource.MemoryPressureEvent.normal, SystemMonitorMemoryPressure.normal),
        (DispatchSource.MemoryPressureEvent.warning, SystemMonitorMemoryPressure.warning),
        (DispatchSource.MemoryPressureEvent.critical, SystemMonitorMemoryPressure.critical)
    ])
    func memoryPressureEventsMapToStatus(
        event: DispatchSource.MemoryPressureEvent,
        expected: SystemMonitorMemoryPressure
    ) {
        #expect(MemoryPressureSampler.status(for: event) == expected)
    }

    @Test
    func processRowsAreSortedAndLimited() {
        let fixtures = (0 ..< 16).map { index in
            SystemMonitorProcess(
                pid: Int32(index + 1),
                name: "Process \(index + 1)",
                cpuUsage: .available(Double(index) / 100),
                memoryBytes: .available(UInt64(index))
            )
        }

        let rows = ProcessSampler.topRows(from: fixtures, limit: 12)

        #expect(rows.count == 12)
        #expect(rows.first?.pid == 16)
        #expect(rows.last?.pid == 5)
    }

    @Test
    func memoryProcessesAreTheLargestOnesInOrder() async throws {
        let snapshot = await MacSystemMonitorCollector().sample()
        let processes = try #require(snapshot.memoryProcesses)
        let sizes = processes.compactMap(\.memoryBytes.value)

        #expect(processes.count == 12)
        #expect(sizes.count == 12)
        #expect(sizes == sizes.sorted(by: >))
        // Chosen from every process, not only from the busiest ones.
        let largestBusyProcess = snapshot.processes.compactMap(\.memoryBytes.value).max() ?? 0
        #expect(try #require(sizes.first) >= largestBusyProcess)
    }

    @Test
    func firstSampleIncludesRealProcessRows() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample()

        #expect(snapshot.processes.isEmpty == false)
        #expect(snapshot.processes.allSatisfy { process in
            process.pid > 0 && process.name.isEmpty == false && process.cpuUsage.value != nil
        })
    }

    @Test
    func lightweightProfileDoesNotReuseAFullSnapshotOrCollectUnrequestedMetrics() async {
        let collector = MacSystemMonitorCollector()
        _ = await collector.sample()

        let snapshot = await collector.sample(metrics: [.cpu], includeDetails: false)

        #expect(snapshot.cpuTemperatureCelsius == .unavailable)
        #expect(snapshot.gpuUsage == .unavailable)
        #expect(snapshot.gpuTemperatureCelsius == .unavailable)
        #expect(snapshot.gpuStatistics == nil)
        #expect(snapshot.memory == .unavailable)
        #expect(snapshot.disks.isEmpty)
        #expect(snapshot.network == .unavailable)
        #expect(snapshot.processes.isEmpty)
        #expect(snapshot.battery == nil)
    }

    @Test
    func batteryIsSampledOnlyWhenRequested() async {
        let collector = MacSystemMonitorCollector(batteryReader: .init { [MacBatteryReaderTests.source(toEmpty: 90)] })
        let requested = await collector.sample(metrics: [.battery], includeDetails: false)
        #expect(requested.battery == .available(.init(charge: 0.8, state: .discharging, minutesRemaining: 90)))
        let other = await collector.sample(metrics: [.cpu], includeDetails: false)
        #expect(other.battery == nil)
    }

    @Test
    func lightweightNetworkProfileOmitsNetworkDetails() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample(metrics: [.network], includeDetails: false)

        #expect(snapshot.network.value?.details == nil)
    }

    @Test
    func privateGPUReadingsAreEitherUnavailableOrSane() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample()

        #expect(snapshot.gpuUsage.value.map { $0 >= 0 && $0 <= 1 } ?? true)
        #expect(snapshot.gpuTemperatureCelsius.value.map { $0 >= 10 && $0 < 125 } ?? true)
        #expect(snapshot.cpuTemperatureCelsius.value.map { $0 >= 10 && $0 < 125 } ?? true)
        #expect(snapshot.disks.allSatisfy { $0.temperatureCelsius == .unavailable })
    }

    @Test
    func lightweightGPUProfileOmitsGPUStatistics() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample(metrics: [.gpu], includeDetails: false)

        #expect(snapshot.gpuStatistics == nil)
    }

    @Test
    func detailedProfileWithoutGPUOmitsGPUStatistics() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample(metrics: [.cpu], includeDetails: true)

        #expect(snapshot.gpuStatistics == nil)
    }

    @Test
    func detailedGPUStatisticsAreEitherMissingOrSane() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample(metrics: [.gpu], includeDetails: true)

        // Virtual machines and Intel Macs have no AGXAccelerator statistics.
        guard let statistics = snapshot.gpuStatistics else { return }
        #expect(statistics.isEmpty == false)
        #expect(statistics.rendererUsage.map { (0 ... 1).contains($0) } ?? true)
        #expect(statistics.tilerUsage.map { (0 ... 1).contains($0) } ?? true)
    }

    /// Samples twice, because the first sample never has core groups and would hide a wrong condition.
    @Test(arguments: [
        ([.cpu], false),
        ([.gpu], true)
    ] as [(Set<SystemMonitorMetric>, Bool)])
    func cpuCoreGroupsNeedDetailsAndTheCPUMetric(
        metrics: Set<SystemMonitorMetric>,
        includeDetails: Bool
    ) async throws {
        let collector = MacSystemMonitorCollector()
        let first = await collector.sample(metrics: metrics, includeDetails: includeDetails)
        try await Task.sleep(for: .seconds(1.1))
        let second = await collector.sample(metrics: metrics, includeDetails: includeDetails)

        try #require(second.timestamp > first.timestamp, "The second sample came from the cache")
        #expect(second.cpuCoreGroups == nil)
    }

    @Test
    func detailedCPUCoreGroupsNeedABaselineAndThenCoverEveryCore() async throws {
        let collector = MacSystemMonitorCollector()
        let first = await collector.sample(metrics: [.cpu], includeDetails: true)
        #expect(first.cpuCoreGroups == nil)

        // The collector returns its cached snapshot within one second.
        try await Task.sleep(for: .seconds(1.1))
        let second = await collector.sample(metrics: [.cpu], includeDetails: true)
        try #require(second.timestamp > first.timestamp, "The second sample came from the cache")

        let groups = try #require(second.cpuCoreGroups)
        #expect(groups.allSatisfy { $0.usages.isEmpty == false })
        #expect(groups.flatMap(\.usages).allSatisfy { (0 ... 1).contains($0) })
        #expect(groups.map(\.usages.count).reduce(0, +) == ProcessInfo.processInfo.activeProcessorCount)
    }

    @Test
    func streamStartsWithCPUCoreGroups() async throws {
        let stream = MacSystemMonitorCollector().snapshotStream(metrics: [.cpu])
        let first = try #require(try await stream.first { _ in true })
        #expect(first.cpuCoreGroups != nil)
    }

    @Test
    func gpuParserReadsEveryStatistic() {
        let properties: [String: Any] = [
            "Device Utilization %": NSNumber(value: 50),
            "Renderer Utilization %": NSNumber(value: 25),
            "Tiler Utilization %": NSNumber(value: 75),
            "In use system memory": NSNumber(value: UInt64(6_442_450_944)),
            "Alloc system memory": NSNumber(value: UInt64(9_000_000_000))
        ]

        #expect(AppleSiliconGPUStatisticsParser.usage(from: properties) == 0.5)
        #expect(AppleSiliconGPUStatisticsParser.statistics(from: properties) == .init(
            rendererUsage: 0.25,
            tilerUsage: 0.75,
            memoryInUseBytes: 6_442_450_944
        ))
    }

    @Test
    func gpuParserKeepsZeroDistinctFromMissing() {
        let idle: [String: Any] = [
            "Renderer Utilization %": NSNumber(value: 0),
            "In use system memory": NSNumber(value: 0)
        ]

        #expect(AppleSiliconGPUStatisticsParser.usage(from: idle) == nil)
        #expect(AppleSiliconGPUStatisticsParser.statistics(from: idle)
            == .init(rendererUsage: 0, memoryInUseBytes: 0))
    }

    @Test
    func gpuParserDropsOnlyTheValuesWithAWrongType() {
        let properties: [String: Any] = [
            "Device Utilization %": "50",
            "Renderer Utilization %": "25",
            "Tiler Utilization %": NSNumber(value: 75),
            "In use system memory": ["bytes": 1]
        ]

        #expect(AppleSiliconGPUStatisticsParser.usage(from: properties) == nil)
        #expect(AppleSiliconGPUStatisticsParser.statistics(from: properties) == .init(tilerUsage: 0.75))
    }

    @Test
    func gpuParserRejectsBooleans() {
        let properties: [String: Any] = [
            "Device Utilization %": true,
            "Renderer Utilization %": true,
            "In use system memory": true
        ]

        #expect(AppleSiliconGPUStatisticsParser.usage(from: properties) == nil)
        #expect(AppleSiliconGPUStatisticsParser.statistics(from: properties) == nil)
    }

    @Test(arguments: [
        (-5.0, 0.0),
        (100.0, 1.0),
        (150.0, 1.0),
        (Double.nan, nil),
        (Double.infinity, nil),
        (-Double.infinity, nil)
    ] as [(Double, Double?)])
    func gpuParserClampsPercentagesAndRejectsNonFiniteOnes(percent: Double, expected: Double?) {
        let properties: [String: Any] = [
            "Device Utilization %": NSNumber(value: percent),
            "Renderer Utilization %": NSNumber(value: percent),
            "Tiler Utilization %": NSNumber(value: percent),
            "In use system memory": NSNumber(value: 1_024)
        ]
        let statistics = AppleSiliconGPUStatisticsParser.statistics(from: properties)

        #expect(AppleSiliconGPUStatisticsParser.usage(from: properties) == expected)
        #expect(statistics == .init(rendererUsage: expected, tilerUsage: expected, memoryInUseBytes: 1_024))
    }

    @Test(arguments: [-1.0, Double.nan, Double.infinity, -Double.infinity])
    func gpuParserRejectsImpossibleMemoryWithoutLosingUsage(bytes: Double) {
        let properties: [String: Any] = [
            "Renderer Utilization %": NSNumber(value: 25),
            "In use system memory": NSNumber(value: bytes)
        ]

        #expect(AppleSiliconGPUStatisticsParser.statistics(from: properties) == .init(rendererUsage: 0.25))
    }

    @Test
    func gpuParserReturnsNilWhenNoStatisticIsPresent() {
        #expect(AppleSiliconGPUStatisticsParser.usage(from: [:]) == nil)
        #expect(AppleSiliconGPUStatisticsParser.statistics(from: [:]) == nil)
        #expect(AppleSiliconGPUStatisticsParser.statistics(
            from: ["Device Utilization %": NSNumber(value: 50)]
        ) == nil)
    }

    @Test
    func hardwareIdentityKeepsUnavailableGPUCoreCountDistinctFromZero() async {
        let collector = MacSystemMonitorCollector()
        let snapshot = await collector.sample()

        #expect(snapshot.hardware.gpu.physicalCoreCount.value.map { $0 > 0 } ?? true)
        #expect(snapshot.hardware.gpu.logicalCoreCount == .unavailable)
        #expect(snapshot.hardware.cpu.physicalCoreCount.value.map { $0 > 0 } ?? true)
        #expect(snapshot.memory.value.map { $0.usage >= 0 && $0.usage <= 1 } ?? true)
    }

    @Test
    func networkWithoutDetailsKeepsExistingCallSitesAndLegacySnapshotsCompatible() throws {
        let createdWithoutDetails = SystemMonitorNetwork(
            totalDownloadedBytes: 120,
            totalUploadedBytes: 60,
            downloadBytesPerSecond: 12,
            uploadBytesPerSecond: 6
        )
        #expect(createdWithoutDetails.details == nil)

        let legacyJSON = """
        {
          "totalDownloadedBytes": 120,
          "totalUploadedBytes": 60,
          "downloadBytesPerSecond": 12,
          "uploadBytesPerSecond": 6
        }
        """
        let decoded = try JSONDecoder().decode(
            SystemMonitorNetwork.self,
            from: Data(legacyJSON.utf8)
        )

        #expect(decoded == createdWithoutDetails)
        #expect(decoded.details == nil)
    }

    @Test(arguments: [
        ("192.168.1.42", true),
        ("2001:db8::42", true),
        ("fe80::1%en0", true),
        ("999.1.1.1", false),
        ("not-an-address", false),
        ("", false)
    ])
    func IPAddressValidationAcceptsIPv4AndIPv6LiteralsOnly(
        address: String,
        isValid: Bool
    ) {
        #expect(NetworkAddressParser.isValidIPLiteral(address) == isValid)
    }

    @Test
    func addressGroupingKeepsValidNonLoopbackAddressesByFamily() {
        let grouped = NetworkAddressParser.group(
            addresses: [
                "192.168.1.42",
                "2001:db8::42",
                "192.168.1.42",
                "127.0.0.1",
                "::1",
                "not-an-address",
                "fe80::1%en0"
            ]
        )

        #expect(grouped.ipv4 == ["192.168.1.42"])
        #expect(grouped.ipv6 == ["2001:db8::42", "fe80::1%en0"])
    }

    @Test(arguments: [
        ("en0", "IEEE80211", SystemMonitorNetworkInterface.Kind.wifi),
        ("en5", "Ethernet", SystemMonitorNetworkInterface.Kind.ethernet),
        ("bridge0", "Bridge", SystemMonitorNetworkInterface.Kind.other),
        ("utun4", nil, SystemMonitorNetworkInterface.Kind.other)
    ])
    func interfaceClassificationUsesHardwareTypeRatherThanBsdName(
        name: String,
        hardwareType: String?,
        expected: SystemMonitorNetworkInterface.Kind
    ) {
        #expect(
            NetworkInterfaceClassifier.kind(
                interfaceName: name,
                hardwareType: hardwareType
            ) == expected
        )
    }

    @Test
    func networkDetailsCarryWiFiAndAddressMetadata() {
        let wifi = SystemMonitorNetworkInterface(
            name: "en0",
            displayName: "Wi-Fi",
            kind: .wifi,
            isActive: true,
            macAddress: "AA:BB:CC:DD:EE:FF",
            localIPv4Addresses: ["192.168.1.42"],
            localIPv6Addresses: ["2001:db8::42"],
            ssid: "OnlySwitch Wi-Fi",
            signalStrength: -47,
            transmitRateMbps: 1_200
        )
        let details = SystemMonitorNetworkDetails(
            interfaces: [wifi],
            publicIPv4Address: "203.0.113.42",
            publicIPv6Address: "2001:db8:abcd::42"
        )
        let network = SystemMonitorNetwork(
            totalDownloadedBytes: 120,
            totalUploadedBytes: 60,
            downloadBytesPerSecond: 12,
            uploadBytesPerSecond: 6,
            details: details
        )

        #expect(network.details?.interfaces == [wifi])
        #expect(network.details?.publicIPv4Address == "203.0.113.42")
        #expect(network.details?.publicIPv6Address == "2001:db8:abcd::42")
    }

    private func fourCharacterCode(_ value: String) -> UInt32 {
        value.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    @Test
    @MainActor
    func enrichingProcessesKeepsEveryOtherReading() {
        let snapshot = SystemMonitorSnapshot(
            timestamp: Date(timeIntervalSince1970: 1),
            cpuUsage: .available(0.4),
            battery: .available(.init(charge: 0.8, state: .discharging, minutesRemaining: 90)),
            processes: [.init(pid: 1, name: "launchd")]
        )
        #expect(SystemMonitorProcessActivation.enrich(snapshot, sampledIdentities: [:]) == snapshot)
    }
}
