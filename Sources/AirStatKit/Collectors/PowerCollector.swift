import Foundation
import IOKit
import IOKit.ps

/// Battery charge, health, adapter and system power draw.
///
/// Concurrency: every method runs on `SamplingCore`'s serial queue. See
/// `MetricSource` for the full contract, including the rule that a failed syscall
/// must surface as `.failure`, never as a zeroed value.
///
/// Two sources are combined. `IOPowerSources` is authoritative for everything the
/// rest of the system already agrees on — charge percentage, charging state, time
/// remaining — because it is the layer `pmset` and the menu bar battery glyph read,
/// so using it keeps AirStat from disagreeing with the OS by a percent. The
/// `AppleSmartBattery` IORegistry node then supplies what IOPowerSources does not
/// publish: raw mAh capacities, cycle count, voltage, signed amperage, pack
/// temperature and the power-telemetry block.
///
/// Nothing here is a cumulative counter — every field is an instantaneous level — so
/// `context.elapsed`, `isFirstSample` and `didWakeFromSleep` need no handling: there
/// is no baseline that a wake could invalidate.
public final class PowerCollector: MetricSource {
    public typealias Output = PowerSnapshot

    public let identifier: CollectorID = .power
    public let preferredInterval: TimeInterval = 5.0

    /// The `AppleSmartBattery` node, held for the life of the collector so a sample is
    /// a handful of property reads rather than a registry match. `IO_OBJECT_NULL` on
    /// desktops, which is a supported configuration rather than an error.
    private var battery: io_service_t = IO_OBJECT_NULL
    /// Its `AppleSmartBatteryPack` child, which is where macOS 27 moved the pack
    /// temperature and failure status. `IO_OBJECT_NULL` on releases that never split
    /// it out.
    private var pack: io_service_t = IO_OBJECT_NULL
    /// A Mac does not grow a battery mid-session, so a miss is remembered rather than
    /// re-matched every five seconds for the life of the process.
    private var didLookUpBattery = false
    /// Fixed for the life of the pack, so it is read once instead of every sample.
    private var designCapacity: Int?
    /// Accessory batteries and when they were last read. Earbuds report their charge
    /// to macOS on their own schedule, minutes apart, so reading the list every
    /// five seconds would return the same figures and cost a copy of the list.
    private var accessories: [AccessoryBattery] = []
    private var accessoriesReadAt: ContinuousClock.Instant?
    static let accessoryInterval: Duration = .seconds(60)
    /// Direct AppleSMC system-power reader for desktop Macs (e.g. Mac Studio `PD0R`)
    /// and fallback when `AppleSmartBattery` telemetry is absent.
    private var smcPower = SMCPowerReader()

    public init() {}

    public func start() {
        openBattery()
        smcPower.open()
    }

    public func stop() {
        if battery != IO_OBJECT_NULL {
            IOObjectRelease(battery)
            battery = IO_OBJECT_NULL
        }
        if pack != IO_OBJECT_NULL {
            IOObjectRelease(pack)
            pack = IO_OBJECT_NULL
        }
        smcPower.close()
        didLookUpBattery = false
        designCapacity = nil
        accessories = []
        accessoriesReadAt = nil
    }

    public func collect(context: SampleContext) -> MetricState<PowerSnapshot> {
        // Tolerates start() having been skipped; on the normal path this is a no-op.
        if !didLookUpBattery { openBattery() }

        // IOPSCopyPowerSourcesInfo is the only call here that can fail outright. It
        // returning NULL means powerd is not answering, which is transient.
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return .failure(.failed("IOPSCopyPowerSourcesInfo returned no snapshot"))
        }
        guard let handles = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue()
            as? [CFTypeRef] else {
            return .failure(.failed("IOPSCopyPowerSourcesList returned no list"))
        }

        // Deliberately matches only the internal battery: an attached UPS also appears
        // in this list, and reporting its charge as the Mac's would be wrong.
        let source = handles.lazy
            .compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }

        var snapshot = PowerSnapshot()
        snapshot.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        snapshot.hasBattery = source != nil || boolean("BatteryInstalled") == true

        // Only the panel names the adapter or shows the battery's health, and they are
        // the dear reads here: the adapter opens a fresh XPC connection to powerd every
        // time, and on macOS 27 health copies the whole BatteryData dictionary twice.
        let forPanel = context.activity >= .panel
        if forPanel { applyAdapter(to: &snapshot) }
        snapshot.accessories = currentAccessories()

        guard snapshot.hasBattery else {
            // A Mac with no battery is running off the wall by definition. Battery fields
            // remain nil, while total system draw is read directly from AppleSMC (`PD0R`
            // on Mac Studio / Mac mini, `PSTR` / `PDTR` on other desktops).
            snapshot.isPluggedIn = true
            snapshot.systemWatts = smcPower.readSystemWatts()
            return .value(snapshot)
        }

        applyCharge(to: &snapshot, source: source)
        applyElectrical(to: &snapshot)
        if snapshot.systemWatts == nil {
            snapshot.systemWatts = smcPower.readSystemWatts()
        }
        if forPanel { applyHealth(to: &snapshot, source: source) }
        return .value(snapshot)
    }

    // MARK: Accessories

    /// The accessory list, re-read once a minute.
    ///
    /// The same power source machinery the internal battery comes from, asked for
    /// its accessory sources: this is what `pmset -g accps` and the Bluetooth menu
    /// read. The call is exported by IOKit but not declared in its public headers,
    /// so it is declared here; if a macOS release stops answering, the list is
    /// empty and the panel shows no accessory rows, which is the state it starts in.
    private func currentAccessories() -> [AccessoryBattery] {
        let now = ContinuousClock.now
        if let readAt = accessoriesReadAt, now - readAt < Self.accessoryInterval {
            return accessories
        }
        accessoriesReadAt = now
        accessories = Self.readAccessories()
        return accessories
    }

    static func readAccessories() -> [AccessoryBattery] {
        guard let blob = IOPSCopyPowerSourcesByType(Self.accessorySourceType)?.takeRetainedValue(),
              let handles = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }
        let sources = handles.compactMap {
            IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any]
        }
        return accessories(from: sources)
    }

    /// `kIOPSSourceForAccessories` in IOKit's private key header.
    private static let accessorySourceType: Int32 = 3

    /// Folds the accessory sources into one accessory per device.
    ///
    /// A source with a group identifier is one part of a device that reports
    /// several: the parts are gathered under the group, the combined part names the
    /// device and gives its headline charge, and the rest are listed by their part
    /// name. A source without a group is a device by itself. Anything without a
    /// name and a charge is skipped rather than shown as a nameless row.
    static func accessories(from sources: [[String: Any]]) -> [AccessoryBattery] {
        struct Entry {
            let name: String
            let percent: Double
            let isCharging: Bool
            let identifier: String
            let part: String?
            let group: String?
            let category: String?
        }
        let entries: [Entry] = sources.compactMap { source in
            // The list can carry the Mac's own battery and a UPS alongside the
            // accessories; both are typed, and neither is a thing on the desk.
            if let type = source[kIOPSTypeKey] as? String,
               type == kIOPSInternalBatteryType || type == kIOPSUPSType { return nil }
            guard let name = source["Name"] as? String, !name.isEmpty,
                  !name.hasPrefix("InternalBattery"),

                  let capacity = (source["Current Capacity"] as? NSNumber)?.doubleValue else { return nil }
            let maximum = (source["Max Capacity"] as? NSNumber)?.doubleValue ?? 100
            let percent = maximum > 0 ? min(100, max(0, capacity / maximum * 100)) : capacity
            let charging = source["Is Charging"] as? Bool
                ?? ((source["Power Source State"] as? String) == "AC Power")
            let identifier = source["Accessory Identifier"] as? String
                ?? source["Hardware Serial Number"] as? String ?? name
            return Entry(name: name, percent: percent, isCharging: charging,
                         identifier: identifier, part: source["Part Identifier"] as? String,
                         group: source["Group Identifier"] as? String,
                         category: source["Accessory Category"] as? String)
        }

        var order: [String] = []
        var grouped: [String: [Entry]] = [:]
        for entry in entries {
            let key = entry.group ?? "\(entry.identifier)|\(entry.name)"
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(entry)
        }

        return order.compactMap { key in
            guard let members = grouped[key] else { return nil }
            if members.count == 1, members[0].group == nil {
                let one = members[0]
                return AccessoryBattery(id: one.identifier, name: one.name, category: one.category,
                                        percent: one.percent, isCharging: one.isCharging)
            }
            let combined = members.first { $0.part == "Combined" }
            let parts = members.filter { $0.part != "Combined" }.map {
                AccessoryBattery.Part(name: $0.part ?? $0.name, percent: $0.percent,
                                      isCharging: $0.isCharging)
            }
            let named = combined ?? members.first { !($0.category ?? "").localizedCaseInsensitiveContains("case") }
                ?? members[0]
            let buds = parts.filter { $0.name.caseInsensitiveCompare("Case") != .orderedSame }
            let headline = combined?.percent ?? (buds.isEmpty ? parts : buds).map(\.percent).min() ?? named.percent
            return AccessoryBattery(id: named.identifier, name: named.name, category: named.category,
                                    percent: headline,
                                    isCharging: combined?.isCharging ?? parts.contains { $0.isCharging },
                                    parts: parts)
        }
    }

    // MARK: Assembly

    private func applyCharge(to snapshot: inout PowerSnapshot, source: [String: Any]?) {

        // Taken as a ratio on purpose. IOPowerSources documents no unit for these two
        // keys and is free to report either mAh or a percentage — on Apple Silicon it
        // reports a percentage, so both are 100 at full charge — and dividing one by
        // the other is correct under either convention.
        if let current = (source?[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue,
           let full = (source?[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue, full > 0 {
            snapshot.percentage = min(100, max(0, current / full * 100))
        } else if let current = number("AppleRawCurrentCapacity")?.doubleValue,
                  let full = number("AppleRawMaxCapacity")?.doubleValue, full > 0 {
            snapshot.percentage = min(100, max(0, current / full * 100))
        }

        snapshot.isCharging = source?[kIOPSIsChargingKey] as? Bool
            ?? boolean("IsCharging") ?? false
        snapshot.isPluggedIn = (source?[kIOPSPowerSourceStateKey] as? String).map { $0 == kIOPSACPowerValue }
            ?? boolean("ExternalConnected") ?? false
        // "Is Charged" is documented as published by Apple batteries but is absent from
        // the dictionary on this machine, so AppleSmartBattery is the working source.
        snapshot.isFullyCharged = source?[kIOPSIsChargedKey] as? Bool
            ?? boolean("FullyCharged") ?? false

        // Both IOPowerSources keys are in minutes; the snapshot is in seconds. A
        // negative value is powerd's "still estimating" sentinel and zero means the
        // direction does not apply, so neither becomes a displayed duration.
        if let minutes = (source?[kIOPSTimeToEmptyKey] as? NSNumber)?.doubleValue, minutes > 0 {
            snapshot.timeToEmpty = minutes * 60
        }
        if let minutes = (source?[kIOPSTimeToFullChargeKey] as? NSNumber)?.doubleValue,
           minutes > 0, snapshot.isCharging {
            snapshot.timeToFull = minutes * 60
        }

        // Charging held while connected and short of full: macOS's optimized-charging
        // hold looks exactly like this. So does a thermal or low-adapter-power hold,
        // which is why this is derived from observable state rather than claimed from a
        // specific hardware bit — AppleSmartBattery's NotChargingReason bitfield is
        // undocumented and its meanings are not verifiable from a single power state.
        snapshot.isOptimizedChargingPaused =
            snapshot.isPluggedIn && !snapshot.isCharging && !snapshot.isFullyCharged
    }

    private func applyElectrical(to snapshot: inout PowerSnapshot) {
        // Millivolts and signed milliamps; the sign convention is already the one the
        // snapshot documents, negative while discharging.
        let millivolts = number("Voltage")?.doubleValue
        let milliamps = number("Amperage").map { Double($0.int64Value) }
        if let millivolts, millivolts > 0 { snapshot.voltage = millivolts / 1000 }
        snapshot.amperage = milliamps
        if let volts = snapshot.voltage, let milliamps {
            snapshot.batteryWatts = volts * milliamps / 1000
        }

        // Centi-Celsius. Anything outside a range a lithium pack can physically be in
        // means the key is not what it is assumed to be on this hardware, so it is
        // dropped rather than displayed.
        if let raw = number("Temperature")?.doubleValue ?? packNumber("Temperature")?.doubleValue {
            let celsius = raw / 100
            if celsius > -40, celsius < 100 { snapshot.temperatureCelsius = celsius }
        }

        snapshot.systemWatts = Self.systemWatts(
            pluggedIn: snapshot.isPluggedIn,
            batteryWatts: snapshot.batteryWatts,
            telemetry: snapshot.isPluggedIn ? dictionary("PowerTelemetryData") : nil)
    }

    /// On battery the pack is the only supply, so the system draw is the measured
    /// battery output. PowerTelemetryData's SystemLoad is not used there: it is a
    /// smoothed estimate that disagreed with |Voltage x Amperage| by up to 45%.
    /// On the charger SystemLoad is SystemPowerIn minus BatteryPower, both measured:
    /// SystemPowerIn matches SystemVoltageIn x SystemCurrentIn and BatteryPower matches
    /// Voltage x Amperage, so the identity is computed here from one telemetry frame.
    static func systemWatts(pluggedIn: Bool, batteryWatts: Double?, telemetry: [String: Any]?) -> Double? {
        guard pluggedIn else {
            guard let batteryWatts, batteryWatts < 0 else { return nil }
            return -batteryWatts
        }
        guard let telemetry,
              let input = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, input > 0
        else { return nil }
        let intoBattery = (telemetry["BatteryPower"] as? NSNumber).map { Double($0.int64Value) } ?? 0
        let load = input - intoBattery
        guard load > 0 else { return nil }
        return load / 1000
    }

    private func applyHealth(to snapshot: inout PowerSnapshot, source: [String: Any]?) {
        // macOS 27 dropped the three capacity keys from the node's top level. The same
        // figures live on in its BatteryData dictionary under new names: FullChargeCapacity
        // is AppleRawMaxCapacity (it still adds PackReserve up to NominalChargeCapacity)
        // and RemainingCapacity is AppleRawCurrentCapacity. Read only when a top-level key
        // is missing, so older releases pay nothing for the copy.
        lazy var gauge = dictionary("BatteryData")
        func gaugeNumber(_ key: String) -> Int? { (gauge?[key] as? NSNumber)?.intValue }

        if designCapacity == nil {
            designCapacity = number("DesignCapacity")?.intValue ?? gaugeNumber("DesignCapacity")
        }
        snapshot.designCapacitymAh = designCapacity.flatMap { $0 > 0 ? $0 : nil }
        snapshot.maxCapacitymAh = number("AppleRawMaxCapacity")?.intValue
            ?? gaugeNumber("FullChargeCapacity")
        snapshot.currentCapacitymAh = number("AppleRawCurrentCapacity")?.intValue
            ?? gaugeNumber("RemainingCapacity")
        snapshot.cycleCount = number("CycleCount")?.intValue

        // Derived from the two fields published above rather than from a separately
        // chosen key, so healthPercent cannot drift out of step with the capacities
        // shown next to it. All three come from one scale: AppleRawCurrentCapacity,
        // AppleRawMaxCapacity and DesignCapacity, or their BatteryData equivalents.
        //
        // This reads about 3 points below the "Maximum Capacity" System Information
        // shows, and the gap is understood rather than unexplained. Apple's figure is
        // built on NominalChargeCapacity, which on this pack is exactly
        // AppleRawMaxCapacity + PackReserve — reserve capacity the gauge holds back and
        // never hands to the user — and Apple then smooths the result over days. Raw
        // full-charge capacity is also load-dependent, observed swinging 1.5% between
        // idle and an all-core spin, so no instantaneous reading reproduces Apple's
        // number exactly. Reporting the usable-capacity ratio and keeping the arithmetic
        // checkable beats matching a smoothed figure that cannot be recomputed.
        if let design = snapshot.designCapacitymAh, let full = snapshot.maxCapacitymAh,
           design > 0, full > 0 {
            snapshot.healthPercent = Double(full) / Double(design) * 100
        }

        snapshot.condition = condition(source: source)
    }

    /// Mirrors the wording System Information's "Condition" row uses.
    private func condition(source: [String: Any]?) -> String? {
        // A non-empty health condition is already a user-facing string
        // ("Check Battery", "Permanent Battery Failure") and outranks everything else.
        if let condition = source?[kIOPSBatteryHealthConditionKey] as? String, !condition.isEmpty {
            return condition
        }
        if let failure = (number("PermanentFailureStatus") ?? packNumber("PermanentFailureStatus"))?.intValue,
           failure != 0 {
            return kIOPSPermanentFailureValue
        }
        switch source?[kIOPSBatteryHealthKey] as? String {
        case kIOPSGoodValue: return "Normal"
        case kIOPSFairValue, kIOPSPoorValue: return "Service Recommended"
        default: return nil
        }
    }

    /// Reasoned through but never exercised: no charger was ever connected while this
    /// was written, so `IOPSCopyExternalPowerAdapterDetails` only ever returned NULL
    /// here and the key names below come from the IOPSKeys.h documentation rather than
    /// from an observed dictionary. Same caveat applies to every charging-side field in
    /// `applyCharge` — the positive-amperage, `timeToFull` and `isCharging` paths have
    /// not been seen to fire. Verify against `pmset -g ac` on a plugged-in Mac.
    private func applyAdapter(to snapshot: inout PowerSnapshot) {
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue()
            as? [String: Any] else { return }
        if let watts = (details[kIOPSPowerAdapterWattsKey] as? NSNumber)?.intValue, watts > 0 {
            snapshot.adapterWatts = watts
        }
        // Apple adapters publish a marketing name; third-party USB-C supplies often
        // publish only one of the other two, and some publish none at all.
        for key in ["Name", "Description", "Manufacturer"] {
            if let name = details[key] as? String, !name.isEmpty {
                snapshot.adapterName = name
                break
            }
        }
    }

    // MARK: IORegistry

    private func openBattery() {
        // Releasing first keeps a second start() without an intervening stop() from
        // stranding the previous handle.
        if battery != IO_OBJECT_NULL { IOObjectRelease(battery) }
        didLookUpBattery = true
        battery = IOServiceGetMatchingService(kIOMainPortDefault,
                                              IOServiceMatching("AppleSmartBattery"))
        if pack != IO_OBJECT_NULL { IOObjectRelease(pack) }
        pack = IOServiceGetMatchingService(kIOMainPortDefault,
                                           IOServiceMatching("AppleSmartBatteryPack"))
        designCapacity = number("DesignCapacity")?.intValue
    }

    /// A key from the pack's BatteryData dictionary, the only place macOS 27 still
    /// publishes the pack temperature and permanent failure status.
    private func packNumber(_ key: String) -> NSNumber? {
        guard pack != IO_OBJECT_NULL,
              let data = IORegistryEntryCreateCFProperty(pack, "BatteryData" as CFString,
                                                         kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any]
        else { return nil }
        return data[key] as? NSNumber
    }

    /// Individual property reads rather than `IORegistryEntryCreateCFProperties`: the
    /// full node also carries BatteryData, LifetimeData and a four-element
    /// PortControllerInfo array, and copying all of that measured 0.53 ms against
    /// 0.15 ms for reading the handful of keys this collector actually wants.
    private func property(_ key: String) -> Any? {
        guard battery != IO_OBJECT_NULL else { return nil }
        return IORegistryEntryCreateCFProperty(battery, key as CFString,
                                               kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private func number(_ key: String) -> NSNumber? { property(key) as? NSNumber }

    private func boolean(_ key: String) -> Bool? { property(key) as? Bool }

    private func dictionary(_ key: String) -> [String: Any]? { property(key) as? [String: Any] }
}

/// Exported by IOKit and used by `pmset`, but absent from the public headers. The
/// argument selects the source type; see `PowerCollector.accessorySourceType`.
@_silgen_name("IOPSCopyPowerSourcesByType")
private func IOPSCopyPowerSourcesByType(_ type: Int32) -> Unmanaged<CFTypeRef>?

/// Lightweight AppleSMC power-rail reader for total system power (`Watts`).
///
/// Mirrors `ThermalCollector`'s 80-byte raw-offset transport so it works without root
/// on desktop Apple Silicon Macs (`PD0R` on Mac Studio M5 Ultra, `PSTR`/`PDTR` on
/// MacBooks and other Apple Silicon systems). Zero allocations on the sampling path.
private final class SMCPowerReader {
    private struct KeyDescriptor {
        let key: UInt32
        let size: UInt32
        let type: UInt32
    }

    private enum Layout {
        static let size = 80
        static let key = 0
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let payload = 48
        static let payloadCapacity = 32
    }

    private enum Command {
        static let read: UInt8 = 5
        static let keyInfo: UInt8 = 9
    }

    /// Priority order: `PSTR` (Apple Silicon System Total on laptops/mini), `PD0R`
    /// (Main DC-In total system power on Mac Studio where `PSTR` reads 0.00 W), `PDTR`
    /// (legacy DC-In total rail).
    private static let candidateKeys = ["PSTR", "PD0R", "PDTR"]

    private var connection: io_connect_t = 0
    private var didAttemptOpen = false
    private var keys: [KeyDescriptor] = []
    private var request: UnsafeMutableRawPointer?
    private var reply: UnsafeMutableRawPointer?

    func open() {
        close()
        didAttemptOpen = true
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        let opened = IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
        guard opened == kIOReturnSuccess else {
            connection = 0
            return
        }
        request = .allocate(byteCount: Layout.size, alignment: 16)
        reply = .allocate(byteCount: Layout.size, alignment: 16)

        for name in Self.candidateKeys {
            guard let code = Self.fourCharCode(name),
                  let info = keyInfo(for: code) else { continue }
            keys.append(KeyDescriptor(key: code, size: info.size, type: info.type))
        }
    }

    func close() {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
        request?.deallocate()
        reply?.deallocate()
        request = nil
        reply = nil
        keys = []
        didAttemptOpen = false
    }

    deinit { close() }

    func readSystemWatts() -> Double? {
        if !didAttemptOpen { open() }
        guard connection != 0, !keys.isEmpty else { return nil }
        for desc in keys {
            if let watts = read(desc), watts >= 0.5, watts < 1500 {
                return watts
            }
        }
        return nil
    }

    @discardableResult
    private func transact(key: UInt32, command: UInt8,
                          dataSize: UInt32 = 0, dataType: UInt32 = 0) -> Bool {
        guard let request, let reply, connection != 0 else { return false }
        memset(request, 0, Layout.size)
        request.storeBytes(of: key, toByteOffset: Layout.key, as: UInt32.self)
        request.storeBytes(of: dataSize, toByteOffset: Layout.dataSize, as: UInt32.self)
        request.storeBytes(of: dataType, toByteOffset: Layout.dataType, as: UInt32.self)
        request.storeBytes(of: command, toByteOffset: Layout.command, as: UInt8.self)
        var replySize = Layout.size
        let kr = IOConnectCallStructMethod(connection, 2, request, Layout.size, reply, &replySize)
        guard kr == kIOReturnSuccess, replySize == Layout.size else { return false }
        return reply.loadUnaligned(fromByteOffset: Layout.result, as: UInt8.self) == 0
    }

    private func keyInfo(for key: UInt32) -> (size: UInt32, type: UInt32)? {
        guard transact(key: key, command: Command.keyInfo), let reply else { return nil }
        let size = reply.loadUnaligned(fromByteOffset: Layout.dataSize, as: UInt32.self)
        let type = reply.loadUnaligned(fromByteOffset: Layout.dataType, as: UInt32.self)
        guard size > 0, size <= UInt32(Layout.payloadCapacity) else { return nil }
        return (size, type)
    }

    private func read(_ desc: KeyDescriptor) -> Double? {
        guard transact(key: desc.key, command: Command.read,
                       dataSize: desc.size, dataType: desc.type),
              let reply else { return nil }
        let payload = reply.advanced(by: Layout.payload)
        switch Self.string(from: desc.type) {
        case "flt ":
            guard desc.size == 4 else { return nil }
            let val = Double(Float(bitPattern: UInt32(littleEndian:
                payload.loadUnaligned(as: UInt32.self))))
            return val.isFinite ? val : nil
        case "sp78":
            guard desc.size == 2 else { return nil }
            return Double(Int16(bigEndian: payload.loadUnaligned(as: Int16.self))) / 256.0
        default:
            return nil
        }
    }

    private static func fourCharCode(_ name: String) -> UInt32? {
        let bytes = Array(name.utf8)
        guard bytes.count == 4 else { return nil }
        return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    private static func string(from code: UInt32) -> String {
        let bytes = [UInt8(truncatingIfNeeded: code >> 24), UInt8(truncatingIfNeeded: code >> 16),
                     UInt8(truncatingIfNeeded: code >> 8), UInt8(truncatingIfNeeded: code)]
        guard bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7f }) else { return "" }
        return String(decoding: bytes, as: UTF8.self)
    }
}
