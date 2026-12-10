// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import dnssd

/// A thread-safe one-shot gate for callbacks which may race with a timeout or cancellation.
final class CompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: ((Result<[SRVRecord], Error>) -> Void)?
    private var result: Result<[SRVRecord], Error>?

    func install(_ completion: @escaping (Result<[SRVRecord], Error>) -> Void) {
        lock.lock()
        let result = self.result
        if case nil = result {
            self.completion = completion
        }
        lock.unlock()
        if let result {
            completion(result)
        }
    }

    func resolve(_ result: Result<[SRVRecord], Error>) {
        lock.lock()
        guard case nil = self.result else {
            lock.unlock()
            return
        }
        self.result = result
        let completion = self.completion
        self.completion = nil
        lock.unlock()
        completion?(result)
    }

    var isResolved: Bool {
        lock.lock()
        defer { lock.unlock() }
        if case .some = result { return true }
        return false
    }
}

/// Uses Apple `dnssd` to resolve DNS service (SRV) records.
///
/// Adapted from https://github.com/jamf/NoMAD-2/blob/main/NoMAD/SRVLookups/SRVResolver.swift
///
/// Single-use: create one resolver per query. Resolves with `URLError(.cannotFindHost)` on error or timeout.
class SRVResolver: @unchecked Sendable {
    /// Seconds to wait for an answer before failing.
    let timeoutInterval: TimeInterval

    /// Query SRV records for a fully qualified name such as `_imaps._tcp.example.com`.
    ///
    /// - Parameter query: The fully qualified SRV query name.
    /// - Returns: The records found, in the order DNS returned them; empty if the name has no SRV records.
    /// - Throws: `URLError(.cannotFindHost)` on error or timeout.
    func query(_ query: String) async throws -> [SRVRecord] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.completionGate.install { result in
                    switch result {
                    case .success(let records):
                        continuation.resume(returning: records)
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
                guard !self.completionGate.isResolved else { return }
                self.query(query)
            }
        } onCancel: {
            self.completionGate.resolve(.failure(CancellationError()))
            self.queue.async { self.cancel() }
        }
    }

    /// Create a resolver for a single query.
    ///
    /// - Parameter timeoutInterval: Seconds to wait for an answer before failing.
    init(timeoutInterval: TimeInterval = 1.0) {
        self.timeoutInterval = timeoutInterval
    }

    private let completionGate = CompletionGate()
    private var records: [SRVRecord] = []
    private var dispatchSourceRead: DispatchSourceRead?
    private var timeoutTimer: DispatchSourceTimer?
    private var serviceRef: DNSServiceRef?
    private var socket: dnssd_sock_t = -1

    private let queue: DispatchQueue = DispatchQueue(label: "SRV")
    private let callback: DNSServiceQueryRecordReply = { _, flags, _, _, _, _, _, rdlen, rdata, _, context in
        guard let context else { return }
        let resolver: SRVResolver = Unmanaged.fromOpaque(context).takeUnretainedValue()
        if let bytes = rdata?.assumingMemoryBound(to: UInt8.self),
            let record: SRVRecord = try? SRVRecord(Data(bytes: bytes, count: Int(rdlen)))
        {
            resolver.records.append(record)
        }
        if (flags & kDNSServiceFlagsMoreComing) == 0 {
            resolver.finish(.success(resolver.records))
        }
    }

    private func query(_ query: String) {
        queue.async { [weak self] in
            guard let self, !self.completionGate.isResolved else { return }
            self.beginQuery(query)
        }
    }

    private func beginQuery(_ query: String) {
        let error: DNSServiceErrorType = DNSServiceQueryRecord(
            &serviceRef,
            kDNSServiceFlagsReturnIntermediates,
            UInt32(0),
            query.cString(using: .utf8),
            UInt16(kDNSServiceType_SRV),
            UInt16(kDNSServiceClass_IN),
            callback,
            Unmanaged.passUnretained(self).toOpaque()
        )
        switch error {
        case DNSServiceErrorType(kDNSServiceErr_NoError):
            guard let serviceRef else {
                fail()
                return
            }
            socket = DNSServiceRefSockFD(serviceRef)
            guard socket != -1 else {
                fail()
                return
            }
            dispatchSourceRead = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
            dispatchSourceRead?.setEventHandler {
                guard DNSServiceProcessResult(serviceRef) != kDNSServiceErr_NoError else { return }
                self.fail()
            }
            dispatchSourceRead?.setCancelHandler {
                DNSServiceRefDeallocate(serviceRef)
            }
            dispatchSourceRead?.resume()
            timeoutTimer = DispatchSource.makeTimerSource(flags: [], queue: queue)
            timeoutTimer?.setEventHandler {
                self.fail()
            }
            timeoutTimer?.schedule(deadline: .now() + timeoutInterval, repeating: .infinity, leeway: .never)
            timeoutTimer?.resume()
        default:
            fail()
        }
    }

    private func fail() {
        finish(.failure(URLError(.cannotFindHost)))
    }

    /// Resolve the query at most once when a DNS reply, an error, or the timeout wins the race.
    private func finish(_ result: Result<[SRVRecord], Error>) {
        cancel()
        completionGate.resolve(result)
    }

    private func cancel() {
        dispatchSourceRead?.cancel()
        timeoutTimer?.cancel()
    }
}
