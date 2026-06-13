//
//  MockTransferManager.swift
//  MobileOrgTests
//
//  A test double for TransferManager that records enqueued transfers instead of
//  performing real network/file I/O. It lets tests drive the SyncManager state
//  machine deterministically and offline: assert what got enqueued, then report
//  individual transfers complete or failed on demand.
//
//  This program is free software; you can redistribute it and/or
//  modify it under the terms of the GNU General Public License
//  as published by the Free Software Foundation; either version 2
//  of the License, or (at your option) any later version.
//

import Foundation
@testable import MobileOrg

final class MockTransferManager: TransferManager {

    /// Transfers handed to -enqueueTransfer:, oldest first.
    private(set) var enqueued: [TransferContext] = []

    /// Total number of transfers currently waiting in the mock queue.
    var enqueueCount: Int { return enqueued.count }

    override func enqueueTransfer(_ transfer: TransferContext!) {
        guard let transfer = transfer else { return }
        enqueued.append(transfer)
    }

    override func queueSize() -> Int32 {
        return Int32(enqueued.count)
    }

    override func busy() -> Bool {
        return !enqueued.isEmpty
    }

    override func pause() { /* no-op for tests */ }
    override func resume() { /* no-op for tests */ }

    override func abort() {
        enqueued.removeAll()
    }

    /// Pop the oldest enqueued transfer and report it complete to its delegate.
    /// For downloads, optionally writes `fixture` to the context's localFile so
    /// SyncManager's parsers have a file to read.
    @discardableResult
    func completeNext(writing fixture: String? = nil) -> Bool {
        guard !enqueued.isEmpty else { return false }
        let context = enqueued.removeFirst()
        if let fixture = fixture, let path = context.localFile {
            FileManager.default.createFile(atPath: path, contents: fixture.data(using: .utf8), attributes: nil)
        }
        context.success = true
        context.delegate?.transferComplete?(context)
        return true
    }

    /// Pop the oldest enqueued transfer and report it failed with `statusCode`.
    @discardableResult
    func failNext(statusCode: Int32 = 500, errorText: String = "mock failure") -> Bool {
        guard !enqueued.isEmpty else { return false }
        let context = enqueued.removeFirst()
        context.success = false
        context.statusCode = statusCode
        context.errorText = errorText
        context.delegate?.transferFailed?(context)
        return true
    }
}
