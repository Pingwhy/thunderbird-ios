// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import Testing
import Foundation

struct FileManagerTests {
    @Test func writeAccounts() throws {
        let url: URL = .temporaryDirectory.appending(path: "Accounts-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let accounts: [Account] = [
            Account(name: "Test 1"),
            Account(name: "Test 2"),
            Account(name: "Test 3")
        ]
        try FileManager.default.write(accounts, to: url)
        #expect(try FileManager.default.readAccounts(from: url).count == 3)
        #expect(try FileManager.default.readAccounts(from: url)[0].id == accounts[0].id)
        #expect(try FileManager.default.readAccounts(from: url)[1].id == accounts[1].id)
        #expect(try FileManager.default.readAccounts(from: url)[2].id == accounts[2].id)
        try FileManager.default.write(
            [
                accounts[2],
                accounts[1]
            ], to: url)
        #expect(try FileManager.default.readAccounts(from: url).count == 2)
        #expect(try FileManager.default.readAccounts(from: url)[0].id == accounts[2].id)
        #expect(try FileManager.default.readAccounts(from: url)[1].id == accounts[1].id)
        try FileManager.default.write([], to: url)
        #expect(throws: URLError(.fileDoesNotExist)) {
            try FileManager.default.readAccounts(from: url)
        }
        #expect(try FileManager.default.fileExists(at: url) == false)
    }

    @Test func fileExists() throws {
        let url: URL = .temporaryDirectory.appending(path: "File-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let data: Data = "Test".data(using: .utf8)!
        try data.write(to: url)
        #expect(try FileManager.default.fileExists(at: url) == true)
        #expect(String(data: try Data(contentsOf: url), encoding: .utf8) == "Test")
        try FileManager.default.removeItem(at: url)
        #expect(try FileManager.default.fileExists(at: url) == false)
    }
}

struct URLTests {
    @Test func documents() {
        let base: URL = ProcessInfo.processInfo.isTestEnvironment ? .temporaryDirectory : .documentsDirectory
        #expect(URL.documents("Test.json") == base.appending(path: "Test.json"))
        #expect(URL.documents() == base)
    }
}

struct ProcessInfoTests {
    @Test func isTestEnvironment() {
        #expect(ProcessInfo.processInfo.isTestEnvironment == (ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil))
    }
}
