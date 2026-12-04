import Foundation
import ProcWatchCore

let appVersion = "0.1.0"

struct Options {
    var cpuThreshold: Double = 90
    var memoryThresholdKB: Int?
    var window: TimeInterval = 180
    var fraction: Double = 0.9
    var interval: TimeInterval = 1.0
    var json = false
    var once = false
}

func usage() -> Never {
    print("""
    procwatch — flag macOS processes that look misbehaving

    Usage:
      procwatch run [--cpu-threshold PCT] [--memory-threshold SIZE] [--window SEC]
                    [--fraction N] [--interval SEC] [--json] [--once]
      procwatch --version
      procwatch --help

    Options (for `run`):
      --cpu-threshold PCT    CPU % above which a process counts as busy (default 90)
      --memory-threshold SIZE  RSS at/above which a process counts as heavy
                              (e.g. 512MB, 2G); omitted = memory criterion disabled
      --window SEC           Seconds of samples checked per metric (default 180)
      --fraction N           Required over-threshold fraction of the window (default 0.9)
      --interval SEC         Sampling interval in seconds (default 1)
      --json                 Emit JSON instead of a table
      --once                 Collect one snapshot, then exit

    Exit codes:
      0   nothing misbehaving
      1   at least one misbehaving process
      2   usage or runtime error
    """)
    exit(2)
}

func parseDoubleOption(_ rest: [String], _ index: inout Int) -> Double? {
    index += 1
    guard index < rest.count, let value = Double(rest[index]) else { return nil }
    return value
}

func parseArgs(_ args: [String]) -> Options {
    var options = Options()
    var rest = Array(args.dropFirst())

    let command = rest.first ?? ""
    guard command == "run" else {
        if command == "--version" || command == "-v" || command == "version" {
            print("procwatch \(appVersion)")
            exit(0)
        }
        if command == "--help" || command == "-h" || command == "help" {
            usage()
        }
        print("Unknown command: \(command)")
        usage()
    }
    rest.removeFirst()

    var i = 0
    while i < rest.count {
        let arg = rest[i]
        switch arg {
        case "--cpu-threshold":
            guard let value = parseDoubleOption(rest, &i), value > 0, value <= 100 else { usage() }
            options.cpuThreshold = value
        case "--memory-threshold":
            i += 1
            guard i < rest.count, let value = MemoryParser.parse(rest[i]) else { usage() }
            options.memoryThresholdKB = value
        case "--window":
            guard let value = parseDoubleOption(rest, &i), value > 0 else { usage() }
            options.window = value
        case "--fraction":
            guard let value = parseDoubleOption(rest, &i), value > 0, value <= 1 else { usage() }
            options.fraction = value
        case "--interval":
            guard let value = parseDoubleOption(rest, &i), value > 0 else { usage() }
            options.interval = value
        case "--json":
            options.json = true
        case "--once":
            options.once = true
        default:
            print("Unknown option: \(arg)")
            usage()
        }
        i += 1
    }
    return options
}

let options = parseArgs(CommandLine.arguments)
let config = WindowTracker.Config(
    cpuThreshold: options.cpuThreshold,
    memoryThresholdKB: options.memoryThresholdKB,
    windowSeconds: options.window,
    fraction: options.fraction,
    interval: options.interval
)
let tracker = WindowTracker(config: config)
let collector = MetricsCollector()

func render(_ result: WindowTracker.UpdateResult) {
    if options.json {
        if let json = Reporter.renderJSON(
            misbehaving: result.misbehaving,
            tracked: result.tracked,
            config: config
        ) {
            print(json)
        }
    } else {
        print(Reporter.renderTable(tracked: result.tracked, misbehaving: result.misbehaving))
    }
}

func exitWithResults(_ result: WindowTracker.UpdateResult) -> Never {
    render(result)
    exit(result.misbehaving.isEmpty ? 0 : 1)
}

if options.once {
    do {
        let snapshot = try collector.collect()
        let result = tracker.update(snapshot: snapshot, interval: options.interval)
        exitWithResults(result)
    } catch {
        FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
        exit(2)
    }
}

print("Monitoring processes. Ctrl-C to quit.\n")
while true {
    do {
        let snapshot = try collector.collect()
        let result = tracker.update(snapshot: snapshot, interval: options.interval)
        if options.json {
            if let json = Reporter.renderJSON(
                misbehaving: result.misbehaving,
                tracked: result.tracked,
                config: config
            ) {
                print(json)
            }
        } else {
            // Clear screen and redraw so the table stays readable.
            print("\u{001B}[2J\u{001B}[H", terminator: "")
            print(Reporter.renderTable(tracked: result.tracked, misbehaving: result.misbehaving))
        }
        // Keep exit code semantics for scripts: 1 means misbehaving found at
        // this snapshot. In continuous mode we keep running; the exit code is
        // only meaningful for monitoring, not process termination.
    } catch {
        FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
        exit(2)
    }
    Thread.sleep(forTimeInterval: options.interval)
}
