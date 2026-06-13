//
//  SyncManagerConcurrencyTests.swift
//  MobileOrgTests
//
//  Regression coverage for the sync concurrency / stuck-state bugs:
//   - a second sync while one is in flight must NOT re-enter the state machine
//     (it is coalesced) -- otherwise overlapping syncs clobber the remote.
//   - a sync that ends (here via abort) must reset state so the app is never
//     stuck "syncing" and a later sync can run.
//
//  Driven entirely offline through MockTransferManager via the
//  -injectedTransferManager test seam, so no network or real backend is needed.
//
//  This program is free software; you can redistribute it and/or
//  modify it under the terms of the GNU General Public License
//  as published by the Free Software Foundation; either version 2
//  of the License, or (at your option) any later version.
//

import XCTest
import CoreData
@testable import MobileOrg

class SyncManagerConcurrencyTests: XCTestCase {

    var moc: NSManagedObjectContext?
    var mock: MockTransferManager?

    override func setUp() {
        super.setUp()

        let context = setUpInMemoryManagedObjectContext()
        moc = context
        PersistenceStack.shared.moc = context

        let settings = Settings.instance()
        settings.serverMode = ServerModeWebDav
        settings.username = "test"
        settings.password = "test"
        settings.indexUrl = URL(string: "https://example.com/org/index.org")
        settings.encryptionPassword = ""

        let m = MockTransferManager()
        mock = m
        SyncManager.instance().injectedTransferManager = m

        // Guarantee a clean, non-running state regardless of prior tests sharing
        // the SyncManager singleton.
        SyncManager.instance().abort()
        m.abort()
    }

    override func tearDown() {
        SyncManager.instance().abort()
        SyncManager.instance().injectedTransferManager = nil
        mock = nil
        moc = nil
        super.tearDown()
    }

    // Cause #1: reentrancy guard. With no local changes the first sync enqueues
    // exactly one transfer (the checksum download) and reports isSyncing. A
    // second sync issued while that one is still in flight must be coalesced --
    // it must NOT enqueue another transfer or start a second cascade.
    func testSecondSyncWhileRunningIsCoalesced() {
        let sm = SyncManager.instance()
        let m = mock!

        sm.sync()
        XCTAssertTrue(sm.isSyncing)
        XCTAssertEqual(m.enqueueCount, 1, "First sync should enqueue exactly one transfer")

        sm.sync() // in-flight -> must be ignored (remembered for later, not run now)
        XCTAssertTrue(sm.isSyncing)
        XCTAssertEqual(m.enqueueCount, 1, "A reentrant sync must not enqueue another transfer")
    }

    // Cause #2: terminal teardown resets state. After a sync is aborted the
    // running flag must clear so the UI is not stuck on "Syncing", and a brand
    // new sync must be allowed to start.
    func testAbortResetsSyncingStateAndAllowsResync() {
        let sm = SyncManager.instance()
        let m = mock!

        sm.sync()
        XCTAssertTrue(sm.isSyncing)
        XCTAssertEqual(m.enqueueCount, 1)

        sm.abort()
        XCTAssertFalse(sm.isSyncing, "abort must clear the running flag")

        m.abort() // reset the mock queue for an unambiguous count below
        sm.sync()
        XCTAssertTrue(sm.isSyncing, "a new sync must be allowed after a previous one aborted")
        XCTAssertEqual(m.enqueueCount, 1, "post-abort sync should start a fresh transfer")
    }

    func setUpInMemoryManagedObjectContext() -> NSManagedObjectContext {
        let path = Bundle.main.path(forResource: "MobileOrg2", ofType: "momd")
        let momURL = URL(fileURLWithPath: path!)
        let managedObjectModel = NSManagedObjectModel(contentsOf: momURL)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: managedObjectModel!)
        try! coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let ctx = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        ctx.persistentStoreCoordinator = coordinator
        return ctx
    }
}
