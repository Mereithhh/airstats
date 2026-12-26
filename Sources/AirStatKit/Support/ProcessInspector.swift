import Darwin
import Foundation

/// Aggregated view of all processes belonging to the same macOS app bundle or
/// executable family (e.g. `Google Chrome` + all `Google Chrome Helper` workers).
public struct ProcessAppGroup: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let bundlePath: String?
    public let executablePath: String?
    public let processes: [ProcessRow]

    public var totalCPUPercent: Double {
        processes.reduce(0) { $0 + $1.cpuPercent }
    }

    public var totalMemoryBytes: UInt64 {
        processes.reduce(0) { $0 &+ $1.memoryBytes }
    }

    public var totalGPUPercent: Double {
        processes.reduce(0) { $0 + ($1.gpuPercent ?? 0) }
    }

    public var totalDiskReadBytesPerSecond: Double {
        processes.reduce(0) { $0 + ($1.diskReadBytesPerSecond ?? 0) }
    }

    public var totalDiskWriteBytesPerSecond: Double {
        processes.reduce(0) { $0 + ($1.diskWriteBytesPerSecond ?? 0) }
    }

    public var totalDiskBytesPerSecond: Double {
        totalDiskReadBytesPerSecond + totalDiskWriteBytesPerSecond
    }

    public var totalPowerWatts: Double {
        processes.reduce(0) { $0 + ($1.powerWatts ?? 0) }
    }

    public var totalThreads: Int {
        processes.reduce(0) { $0 + $1.threadCount }
    }

    public var isAppleSignedSystem: Bool {
        !processes.isEmpty && processes.allSatisfy(\.isAppleSignedSystem)
    }

    public var hasGPUContext: Bool {
        processes.contains(where: \.hasGPUContext)
    }

    /// Representative row used for bundle icon lookup and fallback metadata.
    public var representative: ProcessRow {
        processes.first(where: { $0.executablePath == executablePath })
            ?? processes.max(by: { $0.memoryBytes < $1.memoryBytes })
            ?? processes[0]
    }

    public func sortedChildren(by sortKey: ProcessSortKey) -> [ProcessRow] {
        processes.sorted { a, b in
            switch sortKey {
            case .cpu: return a.cpuPercent > b.cpuPercent
            case .memory: return a.memoryBytes > b.memoryBytes
            case .gpu: return (a.gpuPercent ?? 0) > (b.gpuPercent ?? 0)
            case .diskIO:
                let da = (a.diskReadBytesPerSecond ?? 0) + (a.diskWriteBytesPerSecond ?? 0)
                let db = (b.diskReadBytesPerSecond ?? 0) + (b.diskWriteBytesPerSecond ?? 0)
                return da > db
            case .energy: return (a.powerWatts ?? 0) > (b.powerWatts ?? 0)
            case .networkIO, .name:
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .pid: return a.pid < b.pid
            }
        }
    }
}

/// On-demand process inspection, app-family grouping, and safe signaling helpers.
///
/// Everything here runs only when the user hovers, clicks, or toggles grouping in the
/// open panel — zero work happens in the background sampling loop.
/// Lightweight summary of a running local LLM / MLX inference runtime detected from the
/// already-sampled process table (zero extra syscalls, zero background overhead).
public struct LocalLLMInference: Sendable, Equatable {
    public let name: String
    public let memoryBytes: UInt64
    public let gpuPercent: Double
    public let processCount: Int
}

public enum ProcessInspector {

    private static let localLLMSignatures: [(needle: String, displayName: String)] = [
        ("omlx", "oMLX"),
        ("ollama", "Ollama"),
        ("llama-server", "llama.cpp"),
        ("llama-cli", "llama.cpp"),
        ("mlx_lm", "MLX"),
        ("mlx-lm", "MLX"),
        ("mlx_vlm", "MLX"),
        ("lm studio", "LM Studio"),
        ("lmstudio", "LM Studio"),
        ("vllm", "vLLM"),
    ]

    /// Detects the largest active local LLM inference runtime in the sampled process snapshot.
    /// Returns `nil` when no local inference server holds ≥ 256 MB or a GPU context,
    /// keeping the UI completely quiet when idle.
    public static func detectLocalLLM(in processes: [ProcessRow]) -> LocalLLMInference? {
        var buckets: [String: (bytes: UInt64, gpu: Double, count: Int, hasGPU: Bool)] = [:]
        for p in processes {
            let nameLower = p.name.lowercased()
            let pathLower = p.executablePath?.lowercased() ?? ""
            guard let match = localLLMSignatures.first(where: { sig in
                nameLower.contains(sig.needle) || pathLower.contains(sig.needle)
            }) else { continue }
            var cur = buckets[match.displayName] ?? (0, 0, 0, false)
            cur.bytes &+= p.memoryBytes
            cur.gpu += p.gpuPercent ?? 0
            cur.count += 1
            cur.hasGPU = cur.hasGPU || p.hasGPUContext
            buckets[match.displayName] = cur
        }
        guard let top = buckets
            .filter({ $0.value.bytes >= 256 * 1024 * 1024 || ($0.value.hasGPU && $0.value.bytes >= 64 * 1024 * 1024) })
            .max(by: { $0.value.bytes < $1.value.bytes }) else {
            return nil
        }
        return LocalLLMInference(
            name: top.key,
            memoryBytes: top.value.bytes,
            gpuPercent: top.value.gpu,
            processCount: top.value.count
        )
    }

    /// Finds the outermost `.app` bundle path containing `executablePath`.
    ///
    /// Nested Electron/Chromium helpers live inside
    /// `/Applications/Google Chrome.app/Contents/Frameworks/.../Google Chrome Helper.app/...`;
    /// taking the outermost `.app` maps every helper back to `Google Chrome.app`.
    public static func appBundlePath(for executablePath: String?) -> String? {
        guard let executablePath, !executablePath.isEmpty else { return nil }
        let components = (executablePath as NSString).pathComponents
        for index in components.indices {
            if components[index].hasSuffix(".app") {
                return NSString.path(withComponents: Array(components[...index]))
            }
        }
        return nil
    }

    /// Human-readable family name for a process (app name if bundled, otherwise cleaned
    /// process name stripping common Helper suffixes).
    public static func appGroupName(for process: ProcessRow) -> String {
        if let bundle = appBundlePath(for: process.executablePath) {
            let base = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
            if !base.isEmpty { return base }
        }
        let name = process.name
        if let range = name.range(of: " Helper") {
            let prefix = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            if !prefix.isEmpty { return prefix }
        }
        return name
    }

    /// Stable grouping identifier shared by a parent app and all of its helper workers.
    public static func appGroupKey(for process: ProcessRow) -> String {
        if let bundle = appBundlePath(for: process.executablePath) {
            return "app:\(bundle.lowercased())"
        }
        return "proc:\(appGroupName(for: process).lowercased())"
    }

    /// Aggregates processes by app bundle / executable family.
    public static func group(_ processes: [ProcessRow]) -> [ProcessAppGroup] {
        var buckets: [String: [ProcessRow]] = [:]
        var order: [String] = []
        for process in processes {
            let key = appGroupKey(for: process)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(process)
        }
        return order.compactMap { key -> ProcessAppGroup? in
            guard let rows = buckets[key], !rows.isEmpty else { return nil }
            let bundlePath = rows.compactMap { appBundlePath(for: $0.executablePath) }.first
            let displayName = bundlePath.map {
                (($0 as NSString).lastPathComponent as NSString).deletingPathExtension
            } ?? appGroupName(for: rows[0])
            // Prefer a row whose executable sits directly in the top-level bundle for icon accuracy.
            let execPath = rows.first(where: { row in
                guard let bundlePath, let path = row.executablePath else { return false }
                return path.hasPrefix(bundlePath + "/Contents/MacOS/")
            })?.executablePath ?? rows.compactMap(\.executablePath).first
            return ProcessAppGroup(
                id: key,
                name: displayName,
                bundlePath: bundlePath,
                executablePath: execPath,
                processes: rows
            )
        }
    }

    /// Reads the live command line (`argv`) for `pid` using `KERN_PROCARGS2`.
    ///
    /// Called only when a user clicks a specific process row. Returns `nil` for
    /// processes owned by other users when unprivileged, or if the process exited.
    public static func commandLine(pid: Int32, maxLength: Int = 512) -> String? {
        guard pid > 0 else { return nil }

        var argmax: Int32 = 0
        var argmaxSize = MemoryLayout<Int32>.size
        var maxMIB: [Int32] = [CTL_KERN, KERN_ARGMAX]
        guard sysctl(&maxMIB, 2, &argmax, &argmaxSize, nil, 0) == 0, argmax > 0 else {
            return nil
        }

        // Cap allocation to 256 KB so pathological environments never spike heap.
        var size = min(Int(argmax), 256 * 1024)
        var buffer = [UInt8](repeating: 0, count: size)
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        let ok = buffer.withUnsafeMutableBytes { raw in
            sysctl(&mib, 3, raw.baseAddress, &size, nil, 0) == 0
        }
        guard ok, size > MemoryLayout<Int32>.size else { return nil }

        let argc: Int32 = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        guard argc > 0, argc < 4096 else { return nil }

        var cursor = MemoryLayout<Int32>.size
        // 1. Skip the null-terminated exec_path string.
        while cursor < size && buffer[cursor] != 0 { cursor += 1 }
        // 2. Skip padding null bytes between exec_path and argv[0].
        while cursor < size && buffer[cursor] == 0 { cursor += 1 }

        var args: [String] = []
        args.reserveCapacity(Int(min(argc, 32)))
        var remaining = Int(argc)
        var totalChars = 0

        while remaining > 0 && cursor < size {
            let start = cursor
            while cursor < size && buffer[cursor] != 0 { cursor += 1 }
            if cursor > start {
                let piece = String(decoding: buffer[start..<cursor], as: UTF8.self)
                if !piece.isEmpty {
                    args.append(piece)
                    totalChars += piece.count + 1
                    if totalChars >= maxLength { break }
                }
            }
            cursor += 1
            remaining -= 1
        }

        guard !args.isEmpty else { return nil }
        let joined = args.joined(separator: " ")
        if joined.count > maxLength {
            return String(joined.prefix(maxLength - 1)) + "…"
        }
        return joined
    }

    /// True if this process may safely be signaled by the user from the panel.
    ///
    /// System binaries, PID 0/1, AirStats itself, and root/system daemons are protected
    /// against accidental termination.
    public static func canTerminate(_ process: ProcessRow) -> Bool {
        guard process.pid > 1, process.pid != getpid() else { return false }
        if process.isAppleSignedSystem { return false }
        if let user = process.userName, user == "root" || user.hasPrefix("_") {
            return false
        }
        return true
    }

    /// Sends `SIGTERM` (or `SIGKILL` when `force` is true) to `pid`.
    @discardableResult
    public static func terminate(pid: Int32, force: Bool = false) -> Bool {
        guard pid > 1, pid != getpid() else { return false }
        return Darwin.kill(pid, force ? SIGKILL : SIGTERM) == 0
    }
}
