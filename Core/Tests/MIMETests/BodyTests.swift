// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
@testable import MIME
import Testing

struct BodyTests {
    @Test(arguments: mocks) func headers(_ uuid: String) throws {
        let data: Data = try .mock(uuid)
        let body: Body = try Body(data)

        switch uuid {
        case "fictional-01":
            #expect(
                body.headers == [
                    try! Header(.contentType, "multipart/alternative; boundary=\"Thunderbird-Test-Alternative-01\""),
                    .mimeVersion
                ])
        case "fictional-11":
            #expect(
                body.headers == [
                    try! Header(.contentTransferEncoding, "8bit"),
                    try! Header(.contentType, "multipart/alternative; boundary=\"Thunderbird-Test-Alternative-11\""),
                    .mimeVersion
                ])
        case "fictional-08":
            #expect(
                body.headers == [
                    try! Header(.contentType, "multipart/alternative; boundary=\"Thunderbird-Test-Alternative-08\""),
                    .mimeVersion
                ])
        case "fictional-07":
            #expect(
                body.headers == [
                    try! Header(.contentType, "multipart/alternative; boundary=\"Thunderbird-Test-Alternative-07\""),
                    .mimeVersion
                ])
        case "fictional-06":
            #expect(
                body.headers == [
                    try! Header(.contentType, "multipart/alternative; boundary=\"Thunderbird-Test-Alternative-06\""),
                    .mimeVersion
                ])
        default:
            break
        }
    }

    @Test(arguments: mocks) func descriptionInit(_ uuid: String) throws {
        let body: Body = try Body(.mock(uuid))
        switch uuid {
        case "fictional-01":
            #expect(body.contentType == .multipart(.alternative, try! Boundary("Thunderbird-Test-Alternative-01")))
            #expect(body.contentTransferEncoding == nil)
            #expect(try body.part.parts.first?.contentType == .text(.html, .utf8))
            #expect(try body.part.parts.count == 1)
        case "fictional-11":
            #expect(body.contentType == .multipart(.alternative, try! Boundary("Thunderbird-Test-Alternative-11")))
            #expect(body.contentTransferEncoding == .data)
            #expect(try body.part.parts.first?.contentType == .text(.plain, .utf8))
            #expect(try body.part.parts.count == 2)
        case "fictional-08":
            #expect(body.contentType == .multipart(.alternative, try! Boundary("Thunderbird-Test-Alternative-08")))
            #expect(body.contentTransferEncoding == nil)
            #expect(try body.part.parts.first?.contentType == .text(.html, .iso8859))
            #expect(try body.part.parts.count == 1)
        case "fictional-07":
            #expect(body.contentType == .multipart(.alternative, try! Boundary("Thunderbird-Test-Alternative-07")))
            #expect(body.contentTransferEncoding == nil)
            #expect(try body.part.parts.first?.contentType == .text(.plain, .utf8))
            #expect(try body.part.parts.count == 2)
        case "fictional-06":
            #expect(body.contentType == .multipart(.alternative, try! Boundary("Thunderbird-Test-Alternative-06")))
            #expect(body.contentTransferEncoding == nil)
            #expect(try body.part.parts.first?.contentType == .text(.html, .utf8))
            #expect(try body.part.parts.count == 2)
        default:
            break
        }
    }

    // MARK: RawRepresentable
    @Test(arguments: mocks) func rawValue(_ uuid: String) throws {
        let body: Body = try Body(.mock(uuid))
        let rawValue: Data = body.rawValue
        #expect(!rawValue.isEmpty)
        #expect(try Body(rawValue).part.data == body.part.data)
    }
}

extension BodyTests {
    @Test func empty() throws {
        #expect(Body.empty.part.data == "".data(using: .ascii)!)
        #expect(try Body.empty.part.contentType == .text(.plain, .ascii))
        #expect(Body.empty.contentType == .text(.plain, .ascii))
    }

    @Test(arguments: mocks) func isEmpty(_ uuid: String) throws {
        #expect(try Body(try .mock(uuid)).isEmpty == false)
        #expect(Body.empty.isEmpty == true)
    }
}

private extension Data {
    static func mock(_ uuid: String) throws -> Self {
        try Bundle.module.data(forResource: "mime-body-\(uuid).eml")
    }
}

// Short UUID strings correspond to `mime-body`-prefixed `.eml` file in test `Resources`
private let mocks: [String] = [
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

extension BodyTests {
    @Test func partInitRejectsOtherTypes() {
        #expect(throws: MIMEError.contentTypeNotPossible(.image("png"))) {
            try Body(part: Part(data: Data(), contentType: .image("png")))
        }
    }

    @Test func dataInitRejectsNonASCII() {
        #expect(throws: MIMEError.self) {
            try Body("Content-Type: text/plain\n\nnöt ASCII".data(using: .utf8)!)
        }
    }

    @Test func rawValueInit() throws {
        let body: Body = try Body(part: Part(data: "Hello".data(using: .ascii)!, contentType: .text(.plain, .ascii)))
        #expect(body.description == "Content-Type: text/plain; charset=\"US-ASCII\"\r\n\r\nHello\r\n")
        #expect(Body(rawValue: body.rawValue)?.contentType == .text(.plain, .ascii))
        #expect(Body(rawValue: Data([0xFF])) == nil)
    }
}
