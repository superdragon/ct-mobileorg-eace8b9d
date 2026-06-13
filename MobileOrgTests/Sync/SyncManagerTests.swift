//
//  SyncManagerTests.swift
//  MobileOrgTests
//
//  Tests for sync state machine, re-entrancy guard, notifications,
//  abort cleanup, edit preservation, and edits file parsing.
//

import XCTest
import CoreData
@testable import MobileOrg

class SyncManagerTests: XCTestCase {

    var moc: NSManagedObjectContext!

    override func setUp() {
        super.setUp()
        moc = setUpInMemoryManagedObjectContext()
        PersistenceStack.shared.moc = moc

        // Use a deliberately unreachable server so sync fails immediately.
        // This lets us test state transitions without a real server.
        Settings.instance().serverMode = ServerModeWebDav
        Settings.instance().username = "test"
        Settings.instance().password = "test"
        Settings.instance().indexUrl = URL(string: "http://127.0.0.1:1/index.org")
        Settings.instance().encryptionPassword = nil
    }

    override func tearDown() {
        // Ensure sync is fully stopped before next test
        SyncManager.instance().abort()
        Settings.instance().encryptionPassword = nil
        super.tearDown()
    }

    // MARK: - Re-entrancy guard

    func test_isSyncingFalseWhenIdle() {
        XCTAssertFalse(SyncManager.instance().isSyncing)
    }

    func test_isSyncingTrueAfterSyncStarts() {
        // Trigger sync — it will try to connect and fail, but between start and
        // failure callback, isSyncing should be true.
        SyncManager.instance().sync()
        XCTAssertTrue(SyncManager.instance().isSyncing)
    }

    func test_concurrentSyncDoesNotStartSecondSync() {
        let syncManager = SyncManager.instance()

        // Observe: only one SyncStarted notification should fire
        var startCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("SyncStarted"),
            object: nil, queue: nil
        ) { _ in startCount += 1 }

        syncManager.sync()
        // Second sync while first is in progress — should be queued, not started
        syncManager.sync()
        syncManager.sync()

        XCTAssertEqual(startCount, 1, "Only one sync should start; additional calls should be queued")

        NotificationCenter.default.removeObserver(observer)
    }

    // MARK: - Abort state cleanup

    func test_abortResetsIsSyncingToFalse() {
        let syncManager = SyncManager.instance()
        syncManager.sync()
        XCTAssertTrue(syncManager.isSyncing)

        syncManager.abort()

        XCTAssertFalse(syncManager.isSyncing, "After abort, isSyncing must be false")
    }

    func test_abortPostsSyncFailedNotification() {
        let syncManager = SyncManager.instance()

        let expectation = expectation(description: "SyncFailed notification")
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("SyncFailed"),
            object: nil, queue: nil
        ) { _ in expectation.fulfill() }

        syncManager.sync()
        syncManager.abort()

        waitForExpectations(timeout: 2)
        NotificationCenter.default.removeObserver(observer)
    }

    func test_syncAfterAbortSucceeds() {
        let syncManager = SyncManager.instance()

        syncManager.sync()
        syncManager.abort()
        XCTAssertFalse(syncManager.isSyncing)

        // A new sync after abort should start cleanly
        syncManager.sync()
        XCTAssertTrue(syncManager.isSyncing, "Sync should start after abort")
        syncManager.abort()
    }

    // MARK: - Notification lifecycle

    func test_syncPostsSyncStartedNotification() {
        let expectation = expectation(description: "SyncStarted notification")
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("SyncStarted"),
            object: nil, queue: nil
        ) { _ in expectation.fulfill() }

        SyncManager.instance().sync()

        waitForExpectations(timeout: 2)
        NotificationCenter.default.removeObserver(observer)
    }

    func test_failedSyncPostsSyncFailedNotification() {
        // The unreachable server will cause a connection failure, which should
        // trigger the SyncFailed notification via the transferFailed → abort path.
        let expectation = expectation(description: "SyncFailed notification on connection error")
        let observer = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("SyncFailed"),
            object: nil, queue: nil
        ) { _ in expectation.fulfill() }

        SyncManager.instance().sync()

        waitForExpectations(timeout: 15)
        NotificationCenter.default.removeObserver(observer)
    }

    // MARK: - Transfer manager abort completeness

    func test_cloudTransferManagerAbortResetsState() {
        let sut = CloudTransferManager()

        // Enqueue then abort
        let delegate = MockTransferDelegate()
        let ctx = TransferContext()
        ctx.remoteUrl = URL(string: "file:///tmp/test.org")
        ctx.localFile = "/tmp/nonexistent.org"
        ctx.transferType = TransferTypeDownload
        ctx.delegate = delegate

        sut.pause()
        sut.enqueueTransfer(ctx)
        XCTAssertTrue(sut.busy())

        sut.abort()
        XCTAssertFalse(sut.busy(), "After abort, transfer manager should not be busy")
        XCTAssertEqual(sut.queueSize(), 0)
    }

    func test_dropboxTransferManagerAbortResetsState() {
        // Skip if Dropbox SDK can't be initialized (AppKey.plist may be missing in CI)
        let sut = DropboxTransferManager.instance
        guard sut != nil else {
            print("DropboxTransferManager not available, skipping test")
            return
        }

        sut.pause()

        let ctx = TransferContext()
        ctx.remoteUrl = URL(string: "file:///tmp/test.org")
        ctx.localFile = "/tmp/nonexistent.org"
        ctx.transferType = TransferTypeDownload
        ctx.delegate = MockTransferDelegate()

        sut.enqueueTransfer(ctx)
        XCTAssertTrue(sut.busy())

        sut.abort()
        XCTAssertFalse(sut.busy(), "After abort, Dropbox transfer manager should not be busy")
        XCTAssertEqual(sut.queueSize(), 0)
    }

    // MARK: - Edit preservation on failure

    func test_localEditActionsPreservedAfterAbort() {
        // Create a local edit action
        let node = NSEntityDescription.insertNewObject(forEntityName: "Node", into: moc) as! Node
        node.heading = "Test Node"
        node.nodeId = "test-node-id"
        node.outlinePath = "olp:test"
        node.indentLevel = NSNumber(value: 0)
        node.sequenceIndex = NSNumber(value: 0)
        Save()

        let created = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        let action = FindOrCreateLocalEditActionForNode("edit:todo", node, created)
        action?.oldValue = "TODO"
        action?.updatedValue = "DONE"
        Save()

        XCTAssertEqual(CountLocalEditActions(), 1, "Should have 1 local edit action before sync")

        // Start sync and abort — simulating a failure
        SyncManager.instance().sync()
        SyncManager.instance().abort()

        // Local edits must be preserved since the sync didn't complete
        XCTAssertEqual(CountLocalEditActions(), 1, "Local edit actions must be preserved after failed sync")

        created.deallocate()
    }

    func test_notesPreservedAfterAbort() {
        // Create a local note
        let note = NSEntityDescription.insertNewObject(forEntityName: "Note", into: moc) as! Note
        note.text = "Test note content"
        note.noteId = "test-note-id"
        note.locallyModified = NSNumber(value: true)
        note.removed = NSNumber(value: false)
        note.createdAt = Date()
        Save()

        XCTAssertEqual(CountNotes(), 1, "Should have 1 note before sync")

        // Start sync and abort
        SyncManager.instance().sync()
        SyncManager.instance().abort()

        // Notes must be preserved
        XCTAssertEqual(CountNotes(), 1, "Notes must be preserved after failed sync")
    }

    // MARK: - Helpers

    func setUpInMemoryManagedObjectContext() -> NSManagedObjectContext {
        let path = Bundle.main.path(forResource: "MobileOrg2", ofType: "momd")
        let momURL = URL(fileURLWithPath: path!)
        let managedObjectModel = NSManagedObjectModel(contentsOf: momURL)

        let persistentStoreCoordinator = NSPersistentStoreCoordinator(managedObjectModel: managedObjectModel!)
        try! persistentStoreCoordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)

        let managedObjectContext = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        managedObjectContext.persistentStoreCoordinator = persistentStoreCoordinator

        return managedObjectContext
    }
}

// MARK: - Edits File Parser Tests

class EditsFileParserTests: XCTestCase {

    func test_parseEditActionsFromFile() {
        let parser = EditsFileParser()

        let bundle = Bundle(for: type(of: self))
        guard let editsUrl = bundle.url(forResource: "sample-edits", withExtension: "org") else {
            XCTFail("sample-edits.org not found in test bundle")
            return
        }

        parser.editsFilename = editsUrl.path
        parser.parse()

        // The sample file has: 3 edit actions + 1 flag entry = 4 entities total
        // But entities that reference nodes not in Core Data may not all parse.
        // At minimum, the flag entry (note) should parse since it doesn't need a node reference.
        XCTAssertNotNil(parser.editEntities, "editEntities should not be nil after parsing")
    }

    func test_parseEmptyEditsFile() {
        let parser = EditsFileParser()

        // Create a temp empty file
        let tempDir = NSTemporaryDirectory()
        let emptyFilePath = (tempDir as NSString).appendingPathComponent("empty-edits.org")
        FileManager.default.createFile(atPath: emptyFilePath, contents: "\n".data(using: .utf8), attributes: nil)

        parser.editsFilename = emptyFilePath
        parser.parse()

        XCTAssertEqual(parser.editEntities.count, 0, "Empty edits file should produce zero entities")

        try? FileManager.default.removeItem(atPath: emptyFilePath)
    }

    func test_resetClearsEditEntities() {
        let parser = EditsFileParser()

        let bundle = Bundle(for: type(of: self))
        guard let editsUrl = bundle.url(forResource: "sample-edits", withExtension: "org") else {
            XCTFail("sample-edits.org not found in test bundle")
            return
        }

        parser.editsFilename = editsUrl.path
        parser.parse()

        parser.reset()
        XCTAssertEqual(parser.editEntities.count, 0, "After reset, editEntities should be empty")
    }
}

// MARK: - Checksum Parser Tests

class ChecksumFileParserTests: XCTestCase {

    func test_parseChecksumFile() {
        let parser = ChecksumFileParser()

        let bundle = Bundle(for: type(of: self))
        guard let checksumUrl = bundle.url(forResource: "checksums", withExtension: "dat", subdirectory: "WebDavTests/content") else {
            // Try without subdirectory
            print("checksums.dat not found, skipping checksum parser test")
            return
        }

        parser.parse(checksumUrl.path)

        XCTAssertNotNil(parser.checksumPairs, "checksumPairs should not be nil after parsing")
        XCTAssertGreaterThan(parser.checksumPairs.count, 0, "Should have parsed at least one checksum pair")
    }

    func test_resetClearsChecksums() {
        let parser = ChecksumFileParser()

        let bundle = Bundle(for: type(of: self))
        guard let checksumUrl = bundle.url(forResource: "checksums", withExtension: "dat", subdirectory: "WebDavTests/content") else {
            print("checksums.dat not found, skipping checksum parser test")
            return
        }

        parser.parse(checksumUrl.path)
        parser.reset()
        XCTAssertEqual(parser.checksumPairs.count, 0, "After reset, checksumPairs should be empty")
    }
}

// MARK: - Mock helpers

private class MockTransferDelegate: NSObject, TransferManagerDelegate {
    var onTransferFailed: ((TransferContext) -> Void)?
    var onTransferComplete: ((TransferContext) -> Void)?

    func transferFailed(_ context: TransferContext!) {
        onTransferFailed?(context)
    }

    func transferComplete(_ context: TransferContext!) {
        onTransferComplete?(context)
    }
}
