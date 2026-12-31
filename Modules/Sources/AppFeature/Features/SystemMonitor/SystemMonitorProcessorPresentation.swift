import SystemMonitor

/// What a tile header shows and speaks about a CPU or GPU.
struct SystemMonitorProcessorPresentation {
    let model: String
    let counts: String
    /// Header text candidates, longest first.
    let subtitles: [String]

    init(_ processor: SystemMonitorProcessor, metricName: String) {
        let model = processor.model.value ?? "%@ model unavailable".localizedFormat(metricName)
        let counts: String
        if processor.physicalCoreCount.value == nil, processor.logicalCoreCount.value == nil {
            counts = "%@ core count unavailable".localizedFormat(metricName)
        } else {
            counts = [
                processor.physicalCoreCount.value.map { "%d physical cores".localizedFormat($0) }
                    ?? "Physical cores unavailable".localized(),
                processor.logicalCoreCount.value.map { "%d logical cores".localizedFormat($0) }
                    ?? "Logical cores unavailable".localized()
            ].joined(separator: " · ")
        }
        self.model = model
        self.counts = counts
        subtitles = processor.model.value.map { ["\($0) · \(counts)", $0] } ?? [model]
    }

    /// Tooltip text. The header leaves a missing temperature out, so it is explained here.
    func details(temperature: MetricAvailability<Double>) -> String {
        [model, counts, SystemMonitorTemperaturePresentation.description(temperature)].joined(separator: "\n")
    }

    func accessibilityValue(usage: Double?, temperature: MetricAvailability<Double>) -> String {
        [
            usage.map(SystemMonitorFormatter.percentage),
            SystemMonitorTemperaturePresentation.description(temperature),
            model,
            counts
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}
