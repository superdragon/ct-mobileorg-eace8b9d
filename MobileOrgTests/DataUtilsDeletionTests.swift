//
//  DataUtilsDeletionTests.swift
//  MobileOrgTests
//
//  Regression coverage for the "edits/notes eaten during sync" data-loss bug.
//  The fix deletes only what was actually pushed in a sync (targeted deletion)
//  and, when re-applying server edits, removes only server-originated notes --
//  so anything created locally (including mid-sync) survives. These tests pin
//  down those deletion primitives directly against an in-memory store.
//
//  This program is free software; you can redistribute it and/or
//  modify it under the terms of the GNU General Public License
//  as published by the Free Software Foundation; either version 2
//  of the License, or (at your option) any later version.
//

import XCTest
import CoreData
@testable import MobileOrg

class DataUtilsDeletionTests: XCTestCase {

    var moc: NSManagedObjectContext?

    override func setUp() {
        super.setUp()
        let context = setUpInMemoryManagedObjectContext()
        moc = context
        PersistenceStack.shared.moc = context
    }

    override func tearDown() {
        moc = nil
        super.tearDown()
    }

    // MARK: Helpers

    @discardableResult
    private func insertNote(noteId: String, locallyModified: Bool) -> Note {
        let note = NSEntityDescription.insertNewObject(forEntityName: "Note", into: moc!) as! Note
        note.noteId = noteId
        note.text = "* \(noteId)"
        note.createdAt = Date()
        note.locallyModified = NSNumber(value: locallyModified)
        note.removed = NSNumber(value: false)
        return note
    }

    @discardableResult
    private func insertEditAction(nodeId: String) -> LocalEditAction {
        let action = NSEntityDescription.insertNewObject(forEntityName: "LocalEditAction", into: moc!) as! LocalEditAction
        action.nodeId = nodeId
        action.actionType = "edit:todo"
        action.oldValue = "TODO"
        action.updatedValue = "DONE"
        action.createdAt = Date()
        return action
    }

    private func allNotes() -> [Note] {
        return (try? moc!.fetch(NSFetchRequest<Note>(entityName: "Note"))) ?? []
    }

    private func allEditActions() -> [LocalEditAction] {
        return (try? moc!.fetch(NSFetchRequest<LocalEditAction>(entityName: "LocalEditAction"))) ?? []
    }

    // MARK: Tests

    // Re-applying parsed server edits must wipe only server-originated notes;
    // locally-modified notes (which may have been created mid-sync) must remain.
    func testDeleteServerNotesPreservesLocalNotes() {
        insertNote(noteId: "server", locallyModified: false)
        insertNote(noteId: "local", locallyModified: true)
        Save()
        XCTAssertEqual(Int(CountNotes()), 2)

        DeleteServerNotes()
        Save()

        let remaining = allNotes()
        XCTAssertEqual(remaining.count, 1, "only the server note should be deleted")
        XCTAssertEqual(remaining.first?.noteId, "local", "the locally-modified note must survive")
    }

    // Targeted single-note deletion: after a successful upload only the notes
    // actually pushed are removed -- not every note in the store.
    func testDeleteNoteRemovesOnlyTarget() {
        insertNote(noteId: "keep", locallyModified: true)
        let drop = insertNote(noteId: "drop", locallyModified: true)
        Save()
        XCTAssertEqual(Int(CountNotes()), 2)

        DeleteNote(drop)
        Save()

        let remaining = allNotes()
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.noteId, "keep")
    }

    // Targeted single-edit-action deletion: an edit created after the upload
    // snapshot (simulated here by deleting only one of two) must survive.
    func testDeleteLocalEditActionRemovesOnlyTarget() {
        insertEditAction(nodeId: "keep")
        let drop = insertEditAction(nodeId: "drop")
        Save()
        XCTAssertEqual(Int(CountLocalEditActions()), 2)

        DeleteLocalEditAction(drop)
        Save()

        let remaining = allEditActions()
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.nodeId, "keep")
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
