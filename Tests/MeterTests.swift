import Foundation

@main
struct MeterTests {
    @MainActor static func main() throws {
        signal(SIGPIPE, SIG_IGN)
        func decode(_ json: String) throws -> Quota {
            try JSONDecoder().decode(Quota.self, from: Data(json.utf8))
        }
        let now = Date(timeIntervalSince1970: 100)
        let original = try decode(#"{"rateLimits":{"primary":{"usedPercent":98,"windowDurationMins":300}},"rateLimitsByLimitId":{"codex":{"secondary":{"usedPercent":28,"windowDurationMins":300,"resetsAt":103},"primary":{"usedPercent":0,"windowDurationMins":10080}}}}"#)
        precondition(original.short?.remaining(at: now) == 72)
        precondition(original.short?.remaining(at: now.addingTimeInterval(3)) == nil)
        precondition(original.week?.remaining(at: now) == 100)
        let partial = try decode(#"{"rateLimits":{"primary":{"windowDurationMins":300,"usedPercent":null},"secondary":{"windowDurationMins":10080,"usedPercent":105}}}"#)
        precondition(partial.short?.remaining(at: now) == nil)
        precondition(partial.week?.remaining(at: now) == 0)
        let unrelated = try decode(#"{"rateLimits":{"limitId":"other","primary":{"usedPercent":5,"windowDurationMins":300}}}"#)
        precondition(!unrelated.hasUsage)
        let unknown = try decode(#"{"rateLimits":{"primary":{"usedPercent":23,"windowDurationMins":60}}}"#)
        precondition(!unknown.hasUsage)
        let missing = try decode(#"{"rateLimitsByLimitId":{"codex":{"primary":null,"secondary":{"usedPercent":19,"windowDurationMins":10080}}}}"#)
        precondition(missing.short == nil && missing.week?.remaining(at: now) == 81)
        precondition(LocalTime.countdown(to: now.addingTimeInterval(61), now: now) == "1 分 1 秒后")
        print("PASS  named and legacy buckets, reversed windows, missing data, reset, range, countdown")

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("QuotaBarTest-" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let sample = dir.appendingPathComponent("auth.json")
        let fake = dir.appendingPathComponent("mock")
        let pending = dir.appendingPathComponent("pending")
        // This child reads one letter in its isolated fixture. It takes a snapshot at launch.
        let script = #"""
        #!/bin/sh
        base=$(dirname "$0")
        acct=$(cat "$base/auth.json" 2>/dev/null)
        while IFS= read -r row; do
          case "$row" in
            *clientInfo*) echo '{"id":1,"result":{}}' ;;
            *initialized*) ;;
            *)
              id=$(echo "$row" | sed -E 's/.*"id":([0-9]+).*/\1/')
              case "$acct" in
                A) used=12; weekly=30 ;;
                B) used=83; weekly=60 ;;
                C) used=2; weekly=4 ;;
                *) echo '{"id":'"$id"',"error":{"message":"not logged in"}}'; continue ;;
              esac
              if test "$id" -ge 3 && test "$acct" = A; then
                touch "$base/pending"
                sleep 1
              fi
              echo '{"id":'"$id"',"result":{"rateLimits":{"limitId":"codex","primary":{"windowDurationMins":300,"usedPercent":'"$used"'},"secondary":{"windowDurationMins":10080,"usedPercent":'"$weekly"'}}}}'
              if test "$id" = 2; then
                echo '{"method":"account/updated","params":{"authMode":"chatgpt","reason":"workspaceRoutingReady"}}'
              fi
              ;;
          esac
        done
        """#
        try script.write(to: fake, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        try Data("A".utf8).write(to: sample)
        let meter = Meter(client: CodexClient(executable: fake), login: LoginMonitor(home: dir),
                          prefs: UserDefaults(suiteName: "test." + UUID().uuidString)!)
        defer { meter.stop() }
        func wait(_ condition: () -> Bool, timeout: Double = 4, line: UInt = #line) {
            let deadline = Date(timeIntervalSinceNow: timeout)
            while !condition() && Date() < deadline {
                _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.025))
            }
            precondition(condition(), "Transition timed out, line \(line)")
        }
        var observed: [Int] = []
        meter.didChange = {
            if let n = meter.quota.short?.remaining(at: Date()) { observed.append(n) }
        }
        meter.start()
        wait { meter.quota.short?.remaining(at: Date()) == 88 }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        precondition(!meter.switching && meter.quota.short?.remaining(at: Date()) == 88)
        print("PASS  routing startup event does not reset the account")
        meter.refresh()
        wait { fm.fileExists(atPath: pending.path) }
        try Data("B".utf8).write(to: sample, options: .atomic)
        wait { meter.switching && meter.updated == nil && !meter.quota.hasUsage }
        observed = []
        wait { meter.quota.short?.remaining(at: Date()) == 17 }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7))
        precondition(!observed.contains(88) && meter.quota.week?.remaining(at: Date()) == 40)
        print("PASS  atomic account switch during a pending old request, cleared stale data")
        try Data("C".utf8).write(to: sample)
        wait { meter.quota.short?.remaining(at: Date()) == 98 }
        try fm.removeItem(at: sample)
        wait { meter.problem == .signIn && meter.updated == nil && !meter.quota.hasUsage }
        try Data("B".utf8).write(to: sample)
        wait { meter.quota.short?.remaining(at: Date()) == 17 }
        meter.sleep()
        try Data("A".utf8).write(to: sample)
        meter.wake()
        wait { meter.quota.short?.remaining(at: Date()) == 88 }
        print("PASS  in-place change, sign-out, re-login, sleep and wake")
    }
}
