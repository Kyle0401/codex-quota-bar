import Foundation

// Run a full automatic timer cycle with the real local account, without UI.
@main
struct LiveCheck {
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        let meter = Meter(client: CodexClient(), login: LoginMonitor(),
                          prefs: UserDefaults(suiteName: "test." + UUID().uuidString)!)
        var last: Date?
        meter.didChange = {
            if let problem = meter.problem {
                print("Read failed",problem.label)
                meter.stop(); exit(1)
            }
            if meter.switching {
                print("Unexpected login change during check")
                meter.stop(); exit(1)
            }
            guard let date = meter.updated, date != last else { return }
            print(LocalTime.clock(date,seconds:true), "5h", meter.quota.short?.percentage(at:date) ?? "—",
                  "week", meter.quota.week?.percentage(at:date) ?? "—")
            if let last {
                print("Time between readings",date.timeIntervalSince(last))
                meter.stop(); exit(0)
            }
            last = date
        }
        meter.start()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 73))
        meter.stop()
        exit(2)
    }
}
