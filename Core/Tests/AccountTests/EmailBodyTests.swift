// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import Testing
import Foundation

struct EmailBodyTests {}

extension EmailBodyTests {
    @Test(arguments: uuids) func bodyInit(_ uuid: String) throws {
        let body: EmailBody = try EmailBody(body: try Body(.mock(uuid)))
        let expected: (html: Bool, text: Bool, attachments: Int)
        switch uuid {
        case "fictional-01":
            expected = (true, false, 0)
        case "fictional-02":
            expected = (true, true, 0)
        case "fictional-03":
            expected = (true, true, 0)
        case "fictional-04":
            expected = (false, true, 0)
        case "fictional-05":
            expected = (false, true, 0)
        case "fictional-06":
            expected = (true, false, 1)
        case "fictional-07":
            expected = (true, true, 0)
        case "fictional-08":
            expected = (true, false, 0)
        case "fictional-09":
            expected = (true, true, 0)
        case "fictional-10":
            expected = (true, false, 1)
        case "fictional-11":
            expected = (false, true, 0)
        case "fictional-12":
            expected = (true, true, 0)
        case "fictional-13":
            expected = (true, true, 5)
        default:
            throw URLError(.fileDoesNotExist)
        }

        #expect((body.html(.none) != nil) == expected.html)
        #expect((body.text != nil) == expected.text)
        #expect(body.attachments.count == expected.attachments)

        if let html: String = body.html(.none) {
            #expect(!html.isEmpty)
            #expect(html.contains("<"))
        }
        if let text: String = body.text {
            #expect(!text.isEmpty)
        }
        if uuid == "fictional-01" {
            #expect(body.html(.none)?.contains("tove@example.invalid") == true)
            #expect(body.html(.none)?.contains("😀") == true)
            #expect(body.html(.none)?.contains("&amp;") == true)
        } else if uuid == "fictional-03" {
            #expect(body.html(.none)?.contains("naïve") == true)
        } else if uuid == "fictional-08" {
            #expect(body.html(.none)?.contains("café") == true)
        } else if uuid == "fictional-04" {
            #expect(body.text?.contains("café") == true)
        } else if uuid == "fictional-11" {
            #expect(body.text?.contains("Mira Example") == true)
        }
        if uuid == "fictional-06" {
            #expect(body.attachments.first?.contentType == .image("png"))
        } else if uuid == "fictional-10" {
            #expect(body.attachments.first?.contentType == .application("pdf"))
        } else if uuid == "fictional-13" {
            #expect(body.attachments.filter { $0.contentType == .image("jpeg") }.count == 4)
            #expect(body.attachments.filter { $0.contentType == .image("png") }.count == 1)
        }
    }
}

extension Data {
    static func mock(_ uuid: String) throws -> Self {
        try Bundle.module.data(forResource: "mime-body-\(uuid).eml")
    }
}

// Short UUID strings correspond to `mime-body`-prefixed `.eml` file in test `Resources`
private let uuids: [String] = [
    "fictional-01",
    "fictional-02",
    "fictional-03",
    "fictional-04",
    "fictional-05",
    "fictional-06",
    "fictional-07",
    "fictional-08",
    "fictional-09",
    "fictional-10",
    "fictional-11",
    "fictional-12",
    "fictional-13"
]
