// Path 3: SecureFieldMask.verdict
// Category: Observed algorithm shape; Reconstructed engineering
// Source:   SecureFieldMask.swift:66-89 (a85dec9)
//
// Reconstructed additions (NOT observed in Freefall):
//   - NSLock-based State
//   - scanGeneration / claimScanIfDue / completeScan
//   - pageClean cache
//   - atomic claim
//
// Scope of atomicity: claimScanIfDue is atomic at DECISION level.
// verdict() is NOT transactional.

import CoreGraphics
import Foundation

public enum Path3_SecureFieldMask {

    public enum FocusedFieldState: Equatable {
        case none
        case secure(CGRect)
        case webArea(Int)
        case unknown
        case noBounds
        case noAccess
        case hiddenPage
    }

    public struct ScanResult: Equatable {
        public let rects: [CGRect]
        public let capped: Bool

        public init(rects: [CGRect], capped: Bool = false) {
            self.rects = rects
            self.capped = capped
        }
    }

    public enum Verdict: Equatable {
        case hold(String)
        case mask([CGRect])
    }

    public struct LastScan: Equatable {
        public let rects: [CGRect]
        public let capped: Bool
        public let at: TimeInterval

        public init(rects: [CGRect], capped: Bool, at: TimeInterval) {
            self.rects = rects
            self.capped = capped
            self.at = at
        }
    }

    public enum ScanClaim: Equatable {
        case launch(generation: UInt64)
        case noLaunch
    }

    public typealias ScanLauncher = (
        _ pid: Int32,
        _ completion: @escaping (ScanResult) -> Void
    ) -> Void

    public final class State {
        private let lock = NSLock()
        private var _last: [Int32: LastScan] = [:]
        private var _scanning: Set<Int32> = []
        private var _scanGeneration: [Int32: UInt64] = [:]
        private var _activePID: Int32? = nil
        private var _pageClean: [Int: Bool] = [:]
        private var _globalGen: UInt64 = 0

        public init() {}

        public func claimScanIfDue(
            pid: Int32,
            now: TimeInterval,
            ttl: TimeInterval
        ) -> ScanClaim {
            lock.lock(); defer { lock.unlock() }

            // nil activePID = first observation, not a pid switch;
            // a warm cache stays valid within TTL.
            let pidChanged = (_activePID != nil && _activePID != pid)
            _activePID = pid

            let ttlExpired: Bool
            if let entry = _last[pid] {
                ttlExpired = (now - entry.at) > ttl
            } else {
                ttlExpired = true
            }

            let due = pidChanged || ttlExpired
            if !due { return .noLaunch }
            if _scanning.contains(pid) { return .noLaunch }

            _globalGen += 1
            _scanGeneration[pid] = _globalGen
            _scanning.insert(pid)
            return .launch(generation: _globalGen)
        }

        public func completeScan(
            pid: Int32,
            gen: UInt64,
            result: ScanResult,
            at: TimeInterval
        ) {
            lock.lock(); defer { lock.unlock() }
            guard _scanGeneration[pid] == gen else { return }
            _last[pid] = LastScan(
                rects: result.rects,
                capped: result.capped,
                at: at
            )
            _scanning.remove(pid)
            _scanGeneration.removeValue(forKey: pid)
        }

        public func knownRects(pid: Int32) -> [CGRect] {
            lock.lock(); defer { lock.unlock() }
            return _last[pid]?.rects ?? []
        }

        public func getPageClean(_ page: Int) -> Bool? {
            lock.lock(); defer { lock.unlock() }
            return _pageClean[page]
        }

        public func setPageClean(_ page: Int, _ clean: Bool) {
            lock.lock(); defer { lock.unlock() }
            _pageClean[page] = clean
        }

        public var scanningPIDs: Set<Int32> {
            lock.lock(); defer { lock.unlock() }
            return _scanning
        }

        public func lastScan(pid: Int32) -> LastScan? {
            lock.lock(); defer { lock.unlock() }
            return _last[pid]
        }

        public func currentActivePID() -> Int32? {
            lock.lock(); defer { lock.unlock() }
            return _activePID
        }

        public func seedLastScan(
            pid: Int32,
            rects: [CGRect],
            capped: Bool = false,
            at: TimeInterval
        ) {
            lock.lock(); defer { lock.unlock() }
            _last[pid] = LastScan(rects: rects, capped: capped, at: at)
        }

        public func seedScanning(pid: Int32) {
            lock.lock(); defer { lock.unlock() }
            _scanning.insert(pid)
        }
    }

    public static func verdict(
        focused: FocusedFieldState,
        pid: Int32,
        state: State,
        clock: @escaping () -> TimeInterval,
        ttl: TimeInterval = 0.3,
        launchScan: ScanLauncher,
        webPageCheck: ((Int) -> Verdict?)? = nil,
        onLog: ((String) -> Void)? = nil
    ) -> Verdict {

        var out: [CGRect] = []
        var webPage: Int? = nil

        switch focused {
        case .none:            break
        case .webArea(let p):  webPage = p
        case .secure(let r):   out = [r]
        case .noBounds:        return .hold("noBounds")
        case .unknown:         return .hold("focusedUnknown")
        case .hiddenPage:      return .hold("webPageHidden")
        case .noAccess:        return .hold("noAccess")
        }

        // Trust check — ASSUMPTION: trusted

        if let page = webPage {
            if let cached = state.getPageClean(page) {
                if !cached { return .hold("webPageKnownBad") }
            } else if let check = webPageCheck {
                if let pageHold = check(page) {
                    return pageHold
                }
                state.setPageClean(page, true)
            }
        }

        out += state.knownRects(pid: pid)

        let now = clock()
        let claim = state.claimScanIfDue(pid: pid, now: now, ttl: ttl)

        if case .launch(let gen) = claim {
            launchScan(pid) { found in
                let completedAt = clock()
                state.completeScan(
                    pid: pid, gen: gen,
                    result: found, at: completedAt
                )
                if found.capped {
                    onLog?("password scan stopped at its limit " +
                           "(1500 elements or 0.3 s): " +
                           "password fields past it are not hidden")
                }
            }
        }

        return .mask(out)
    }
}
