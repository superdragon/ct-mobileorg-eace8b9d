//
//  EditsFileParserTests.swift
//  MobileOrgTests
//
//  Coverage for parsing the mobileorg.org edits file. -parse populates
//  editEntities synchronously (the completion selector is only a main-thread
//  ping afterward), so the parsed result can be inspected immediately.
//
//  This program is free software; you can redistribute it and/or
//  modify it under the terms of the GNU General Public License
//  as published by the Free Software Foundation; either version 2
//  of the License, or (at your option) any later version.
//

import XCTest
@testable import MobileOrg

class EditsFileParserTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // The fixture is plaintext; make sure no encryption password from a
        // previous test causes the reader to try (and fail) to decrypt it.
        Settings.instance().encryptionPassword = ""
    }

    func testParsesTodoEditEntity() {
        let bundle = Bundle(for: type(of: self))
        let url = bundle.url(forResource: "edits-sample", withExtension: "org")
        XCTAssertNotNil(url, "edits-sample.org fixture must be a member of the test bundle")

        let parser = EditsFileParser()
        parser.editsFilename = url?.relativePath
        parser.parse() // synchronous; delegate is nil so the completion ping is a no-op

        XCTAssertEqual(parser.editEntities.count, 1)

        let entity = parser.editEntities.firstObject as? EditEntity
        XCTAssertEqual(entity?.editAction, "edit:todo")
        XCTAssertEqual(entity?.oldValue, "TODO")
        XCTAssertEqual(entity?.updatedValue, "DONE")
    }
}
