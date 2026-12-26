import CoreGraphics
import Dispatch
import XCTest
@testable import AXFreefallA4

final class Path3Tests: XCTestCase {

    private func stubLauncher(
        captured: UnsafeMutablePointer<((Path3_SecureFieldMask.ScanResult) -> Void)?>
    ) -> Path3_SecureFieldMask.ScanLauncher {
        return { _, completion in captured.pointee = completion }
    }

    private func syncLauncher(
        result: Path3_SecureFieldMask.ScanResult
    ) -> Path3_SecureFieldMask.ScanLauncher {
        return { _, completion in completion(result) }
    }

    func test_focused_secure_field_is_masked() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 30)
        let state = Path3_SecureFieldMask.State()
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .secure(rect),
            pid: 42, state: state,
            clock: { 0 },
            launchScan: syncLauncher(result: .init(rects: []))
        )
        XCTAssertEqual(verdict, .mask([rect]))
    }

    func test_focused_unknown_fails_closed() {
        let state = Path3_SecureFieldMask.State()
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .unknown,
            pid: 42, state: state,
            clock: { 0 },
            launchScan: syncLauncher(result: .init(rects: []))
        )
        XCTAssertEqual(verdict, .hold("focusedUnknown"))
    }

    func test_focused_no_bounds_fails_closed() {
        let state = Path3_SecureFieldMask.State()
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .noBounds,
            pid: 42, state: state,
            clock: { 0 },
            launchScan: syncLauncher(result: .init(rects: []))
        )
        XCTAssertEqual(verdict, .hold("noBounds"))
    }

    func test_focused_no_access_fails_closed() {
        let state = Path3_SecureFieldMask.State()
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .noAccess,
            pid: 42, state: state,
            clock: { 0 },
            launchScan: syncLauncher(result: .init(rects: []))
        )
        XCTAssertEqual(verdict, .hold("noAccess"))
    }

    func test_no_cache_launches_scan_and_returns_empty_mask() {
        var captured: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()

        let verdict = Path3_SecureFieldMask.verdict(
            focused: .none,
            pid: 42, state: state,
            clock: { 0 },
            launchScan: stubLauncher(captured: &captured)
        )
        XCTAssertEqual(verdict, .mask([]))
        XCTAssertNotNil(captured)
        XCTAssertTrue(state.scanningPIDs.contains(42))
        XCTAssertNil(state.lastScan(pid: 42))
    }

    func test_verdict_during_scan_uses_known_only() {
        var captured: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()
        let known = CGRect(x: 50, y: 50, width: 100, height: 20)
        state.seedLastScan(pid: 42, rects: [known], at: 0)
        state.seedScanning(pid: 42)

        let verdict = Path3_SecureFieldMask.verdict(
            focused: .none,
            pid: 42, state: state,
            clock: { 0.05 }, ttl: 0.3,
            launchScan: stubLauncher(captured: &captured)
        )
        XCTAssertEqual(verdict, .mask([known]))
        XCTAssertNil(captured)
    }

    func test_scan_completion_populates_cache() {
        var captured: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()
        let rect = CGRect(x: 100, y: 100, width: 50, height: 20)

        _ = Path3_SecureFieldMask.verdict(
            focused: .none,
            pid: 42, state: state,
            clock: { 0 },
            launchScan: stubLauncher(captured: &captured)
        )
        captured?(.init(rects: [rect], capped: false))

        XCTAssertEqual(state.lastScan(pid: 42)?.rects, [rect])
        XCTAssertFalse(state.scanningPIDs.contains(42))
    }

    func test_scan_capped_logs_and_still_uses_result() {
        var captured: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        var logged: String?
        let state = Path3_SecureFieldMask.State()
        let found = CGRect(x: 100, y: 100, width: 50, height: 20)

        _ = Path3_SecureFieldMask.verdict(
            focused: .none,
            pid: 42, state: state,
            clock: { 0 },
            launchScan: stubLauncher(captured: &captured),
            onLog: { logged = $0 }
        )
        captured?(.init(rects: [found], capped: true))
        XCTAssertNotNil(logged)
        XCTAssertTrue(logged!.contains("stopped at its limit"))

        let verdict = Path3_SecureFieldMask.verdict(
            focused: .none,
            pid: 42, state: state,
            clock: { 0.1 }, ttl: 0.3,
            launchScan: { _, _ in XCTFail("must not relaunch within TTL") }
        )
        XCTAssertEqual(verdict, .mask([found]))
    }

    func test_scan_completion_time_is_from_clock_not_launch() {
        var captured: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()
        var now: TimeInterval = 0
        let clock: () -> TimeInterval = { now }

        _ = Path3_SecureFieldMask.verdict(
            focused: .none,
            pid: 42, state: state,
            clock: clock,
            launchScan: { _, completion in captured = completion }
        )

        now = 0.5
        captured?(.init(rects: [], capped: false))

        XCTAssertEqual(state.lastScan(pid: 42)?.at, 0.5)
    }

    func test_pid_change_42_to_99_to_42_triggers_rescan() {
        let state = Path3_SecureFieldMask.State()
        let clock: () -> TimeInterval = { 0 }

        var launchCount = 0
        let launcher: Path3_SecureFieldMask.ScanLauncher = { _, completion in
            launchCount += 1
            completion(.init(rects: [], capped: false))
        }

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock, ttl: 10.0,
            launchScan: launcher
        )
        XCTAssertEqual(launchCount, 1)

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 99, state: state,
            clock: clock, ttl: 10.0,
            launchScan: launcher
        )
        XCTAssertEqual(launchCount, 2)

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock, ttl: 10.0,
            launchScan: launcher
        )
        XCTAssertEqual(launchCount, 3)
    }

    func test_two_verdicts_while_scanning_no_relaunch() {
        var captured: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()
        let clock: () -> TimeInterval = { 0 }

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock,
            launchScan: { _, completion in captured = completion }
        )
        XCTAssertTrue(state.scanningPIDs.contains(42))

        var secondLaunched = false
        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock,
            launchScan: { _, _ in secondLaunched = true }
        )
        XCTAssertFalse(secondLaunched)
        XCTAssertTrue(state.scanningPIDs.contains(42))

        captured?(.init(rects: [], capped: false))
        XCTAssertFalse(state.scanningPIDs.contains(42))
    }

    func test_completion_for_old_pid_does_not_affect_new_pid() {
        var captured42: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()
        let clock: () -> TimeInterval = { 0 }

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock,
            launchScan: { _, completion in captured42 = completion }
        )

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 99, state: state,
            clock: clock,
            launchScan: { _, completion in
                completion(.init(
                    rects: [CGRect(x: 1, y: 1, width: 1, height: 1)],
                    capped: false
                ))
            }
        )
        let state99Before = state.lastScan(pid: 99)
        XCTAssertNotNil(state99Before)

        captured42?(.init(
            rects: [CGRect(x: 2, y: 2, width: 2, height: 2)],
            capped: false
        ))

        XCTAssertEqual(state.lastScan(pid: 99)?.rects, state99Before?.rects)
        XCTAssertEqual(
            state.lastScan(pid: 42)?.rects,
            [CGRect(x: 2, y: 2, width: 2, height: 2)]
        )
    }

    func test_web_page_hold_does_not_launch_scan() {
        let state = Path3_SecureFieldMask.State()
        let clock: () -> TimeInterval = { 0 }

        var scanLaunched = false
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .webArea(7),
            pid: 42, state: state,
            clock: clock,
            launchScan: { _, _ in scanLaunched = true },
            webPageCheck: { _ in .hold("webPageTooLarge") }
        )
        XCTAssertEqual(verdict, .hold("webPageTooLarge"))
        XCTAssertFalse(scanLaunched)
        XCTAssertEqual(state.scanningPIDs, [])
    }

    // Renamed from test_stale_completion_does_not_overwrite_newer.
    // Verifies consumed-generation rejection, NOT true stale completion.
    func test_consumed_generation_callback_is_dropped() {
        let state = Path3_SecureFieldMask.State()

        guard case .launch(let gen1) = state.claimScanIfDue(
            pid: 42, now: 0, ttl: 0.1
        ) else { XCTFail("expected first launch"); return }
        state.completeScan(
            pid: 42, gen: gen1,
            result: .init(rects: [CGRect(x: 1, y: 1, width: 1, height: 1)]),
            at: 0
        )
        XCTAssertEqual(
            state.lastScan(pid: 42)?.rects,
            [CGRect(x: 1, y: 1, width: 1, height: 1)]
        )

        guard case .launch(let gen2) = state.claimScanIfDue(
            pid: 42, now: 1.0, ttl: 0.1
        ) else { XCTFail("expected second launch after TTL"); return }
        state.completeScan(
            pid: 42, gen: gen2,
            result: .init(rects: [CGRect(x: 2, y: 2, width: 2, height: 2)]),
            at: 1.0
        )
        XCTAssertEqual(
            state.lastScan(pid: 42)?.rects,
            [CGRect(x: 2, y: 2, width: 2, height: 2)]
        )

        state.completeScan(
            pid: 42, gen: gen1,
            result: .init(rects: [CGRect(x: 99, y: 99, width: 99, height: 99)]),
            at: 0.5
        )
        XCTAssertEqual(
            state.lastScan(pid: 42)?.rects,
            [CGRect(x: 2, y: 2, width: 2, height: 2)]
        )
    }

    func test_pid_switch_with_inflight_scan_does_not_double_launch() {
        var captured42: ((Path3_SecureFieldMask.ScanResult) -> Void)?
        let state = Path3_SecureFieldMask.State()
        let clock: () -> TimeInterval = { 0 }

        var launchCount42 = 0
        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock,
            launchScan: { pid, completion in
                if pid == 42 {
                    launchCount42 += 1
                    captured42 = completion
                } else {
                    completion(.init(rects: [], capped: false))
                }
            }
        )
        XCTAssertEqual(launchCount42, 1)
        XCTAssertTrue(state.scanningPIDs.contains(42))

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 99, state: state,
            clock: clock,
            launchScan: { _, completion in
                completion(.init(rects: [], capped: false))
            }
        )

        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock,
            launchScan: { _, _ in
                XCTFail("must not launch a second concurrent scan "
                    + "for pid 42 while first is still in-flight")
            }
        )
        XCTAssertEqual(launchCount42, 1)

        captured42?(.init(rects: [], capped: false))
        XCTAssertFalse(state.scanningPIDs.contains(42))

        var relaunch42 = false
        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: clock, ttl: 10.0,
            launchScan: { _, _ in relaunch42 = true }
        )
        XCTAssertFalse(relaunch42)
    }

    func test_concurrent_verdicts_different_pids_atomic() {
        let state = Path3_SecureFieldMask.State()
        let pids: [Int32] = [1, 2, 3, 4, 5, 6, 7, 8]
        let lock = NSLock()
        var generationsByPID: [Int32: UInt64] = [:]
        let iters = 100

        DispatchQueue.concurrentPerform(iterations: iters) { i in
            let pid = pids[i % pids.count]
            let claim = state.claimScanIfDue(
                pid: pid, now: 0, ttl: 10.0
            )
            if case .launch(let gen) = claim {
                lock.lock()
                if let existing = generationsByPID[pid] {
                    XCTFail("pid \(pid) got second generation "
                        + "\(gen) while \(existing) still active")
                }
                generationsByPID[pid] = gen
                lock.unlock()

                let rect = CGRect(x: Double(pid), y: 0, width: 1, height: 1)

                lock.lock()
                generationsByPID.removeValue(forKey: pid)
                lock.unlock()

                state.completeScan(
                    pid: pid,
                    gen: gen,
                    result: .init(rects: [rect], capped: false),
                    at: 0
                )
            }
        }

        for pid in pids {
            XCTAssertNotNil(state.lastScan(pid: pid))
            XCTAssertEqual(state.lastScan(pid: pid)?.rects.count, 1)
        }
        XCTAssertEqual(state.scanningPIDs, [])
        XCTAssertEqual(generationsByPID.count, 0)
    }

    func test_second_callback_same_generation_is_dropped() {
        let state = Path3_SecureFieldMask.State()
        guard case .launch(let gen) = state.claimScanIfDue(
            pid: 42, now: 0, ttl: 10.0
        ) else { XCTFail("expected launch"); return }

        let rect1 = CGRect(x: 1, y: 1, width: 1, height: 1)
        let rect2 = CGRect(x: 2, y: 2, width: 2, height: 2)

        state.completeScan(
            pid: 42, gen: gen,
            result: .init(rects: [rect1], capped: false),
            at: 0
        )
        XCTAssertEqual(state.lastScan(pid: 42)?.rects, [rect1])

        state.completeScan(
            pid: 42, gen: gen,
            result: .init(rects: [rect2], capped: false),
            at: 1
        )
        XCTAssertEqual(state.lastScan(pid: 42)?.rects, [rect1])
        XCTAssertFalse(state.scanningPIDs.contains(42))
    }

    func test_cache_hit_within_ttl_no_scan() {
        let state = Path3_SecureFieldMask.State()
        let known = CGRect(x: 50, y: 50, width: 100, height: 20)
        state.seedLastScan(pid: 42, rects: [known], at: 0)

        var launched = false
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: { 0.1 }, ttl: 0.3,
            launchScan: { _, _ in launched = true }
        )
        XCTAssertFalse(launched)
        XCTAssertEqual(verdict, .mask([known]))
    }

    func test_cache_expired_triggers_new_scan() {
        let state = Path3_SecureFieldMask.State()
        state.seedLastScan(pid: 42, rects: [], at: 0)

        var launched = false
        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 42, state: state,
            clock: { 1.0 }, ttl: 0.3,
            launchScan: { _, _ in launched = true }
        )
        XCTAssertTrue(launched)
    }

    func test_pid_change_triggers_new_scan() {
        let state = Path3_SecureFieldMask.State()
        state.seedLastScan(pid: 42, rects: [], at: 0)

        var launchedPid: Int32?
        _ = Path3_SecureFieldMask.verdict(
            focused: .none, pid: 99, state: state,
            clock: { 0.05 }, ttl: 0.3,
            launchScan: { pid, _ in launchedPid = pid }
        )
        XCTAssertEqual(launchedPid, 99)
    }

    func test_web_area_hold_short_circuits() {
        let state = Path3_SecureFieldMask.State()
        let verdict = Path3_SecureFieldMask.verdict(
            focused: .webArea(7), pid: 42, state: state,
            clock: { 0 },
            launchScan: syncLauncher(result: .init(rects: [])),
            webPageCheck: { _ in .hold("webPageTooLarge") }
        )
        XCTAssertEqual(verdict, .hold("webPageTooLarge"))
    }
}
