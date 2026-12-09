// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
@testable import MIME
import Testing

struct StringTests {
    @Test func crlf() {
        #expect(String.crlf == "\r\n")
    }

    @Test func separator() {
        #expect(String.separator == "-")
    }

    @Test func ascii() {
        #expect("👎 NOT ASCII".ascii == nil)
        #expect("/@scii=12345...".ascii == "/@scii=12345...")
        #expect("".ascii == "")
    }

    @Test func capitalized() {
        #expect("when i was little".capitalized(.sentence) == "When i was little")
        #expect("when I was little".capitalized(.sentence) == "When I was little")
        #expect("when i was little".capitalized(.title) == "When I Was Little")
        #expect("when i was little".capitalized == "When I Was Little")
    }

    @Test func htmlEntitiesDecoded() {
        #expect("– &ndash; &#8211; &#x2013; en dash".htmlEntitiesDecoded() == "– – – – en dash")
        #expect("• &bull; &#8226; &#x2022; bullet".htmlEntitiesDecoded() == "• • • • bullet")
        #expect("& &amp; &#38; &#x26; ampersand".htmlEntitiesDecoded() == "& & & & ampersand")
        #expect("< &lt; &#60; &#x3C; less-than sign".htmlEntitiesDecoded() == "< < < < less-than sign")
        #expect("".htmlEntitiesDecoded() == "")
    }

    // An `&` with no `;` after it used to loop forever (#625), so each input runs on another thread with a time limit
    // instead of hanging the test run.
    @Test(arguments: [
        ("AT&T rocks", "AT&T rocks"),
        ("Q&A", "Q&A"),
        ("Tom & Jerry", "Tom & Jerry"),
        ("&", "&"),
        ("&amp; AT&T", "& AT&T"),
        ("AT&T; ok", "AT&T; ok")
    ])
    func htmlEntitiesDecoded_finishes_whenAmpersandHasNoSemicolon(_ input: String, _ expected: String) async {
        #expect(await decodedWithinTimeLimit(input) == expected)
    }

    @Test func parameters() {
        #expect(
            "multipart/alternative; boundary=\"Thunderbird-Test-Alternative-11\"".parameters == [
                "boundary": "Thunderbird-Test-Alternative-11"
            ])
        #expect(
            "multipart/mixed;\nboundary=\"Thunderbird-Test-Mixed-08\"".parameters == [
                "boundary": "Thunderbird-Test-Mixed-08"
            ])
        #expect(
            "multipart/alternative;\nboundary=\"Thunderbird-Test-Related-07\"".parameters == [
                "boundary": "Thunderbird-Test-Related-07"
            ])
        #expect(
            "text/plain; charset=utf-8; charset=\"utf-8\"".parameters == [
                "charset": "utf-8"
            ])
        #expect(
            "text/html; charset=ISO-8859-1".parameters == [
                "charset": "ISO-8859-1"
            ])
        #expect(
            "inline; filename=mime-part.jpg; modification-date=\"Mon, 31 Oct 1977 08:14:00 +0000 (GMT)\"".parameters == [
                "filename": "mime-part.jpg",
                "modification-date": "Mon, 31 Oct 1977 08:14:00 +0000 (GMT)"
            ])
        #expect(
            "attachment; filename=\"mime-part.zip\"; creation-date=\"Mon, 31 Oct 1977 08:14:00 +0000 (GMT)\"; modification-date=\"Mon, 31 Oct 1977 03:14:00-0500\"".parameters == [
                "filename": "mime-part.zip",
                "creation-date": "Mon, 31 Oct 1977 08:14:00 +0000 (GMT)",
                "modification-date": "Mon, 31 Oct 1977 03:14:00-0500"
            ])
        #expect(
            "attachment; filename=\"mime-part.png\"".parameters == [
                "filename": "mime-part.png"
            ])
        #expect("inline".parameters == [:])
    }

    @Test func headerDecoded() throws {
        let subject: String = "=?UTF-8?Q?=F0=9F=91=8D=F0=9F=A4=96_S=C3=A4mpl=C3=A9_=C3=A6m?= =?UTF-8?Q?@il_$\\ubject=F0=9F=93=A6?="
        #expect(try subject.headerDecoded() == "👍🤖_Sämplé_æm@il_$\\ubject📦")
        #expect(try "=?utf-8?B?4p2k77iP4p2k77iP4p2k77iPw6nDhvCfpJYiXOKdpO+4j+KdpO+4jw==?=".headerDecoded() == "❤️❤️❤️éÆ🤖\"\\❤️❤️")
        #expect(try "=?utf-8?Q?=E2=9D=A4=EF=B8=8F=E2=9D=A4=EF=B8=8F=E2=9D=A4=EF=B8=8F=C3=A9=C3=86=F0=9F=A4=96\"\\=E2=9D=A4=EF=B8=8F=E2=9D=A4=EF=B8=8F?=".headerDecoded() == "❤️❤️❤️éÆ🤖\"\\❤️❤️")
        #expect(try "Fictional account notification received".headerDecoded() == "Fictional account notification received")
        #expect(try encodedQuotedPrintable.headerDecoded() == "❤️❤️❤️éÆ🤖\"\\❤️❤️")
        #expect(throws: MIMEError.self) {
            try "=?utf-8?B?4p2k77iP4p2k77iP4p2k77iPw6nDhvCfpJYi+4j+KdpO+4jw==?=".headerDecoded()
        }
    }

    @Test func headerEncoded() throws {
        #expect(try "❤️❤️❤️éÆ🤖\"\\❤️❤️".headerEncoded() == "=?UTF-8?B?4p2k77iP4p2k77iP4p2k77iPw6nDhvCfpJYiXOKdpO+4j+KdpO+4jw==?=")
        #expect(try "Plain ASCII string requiring 0/no encoding".headerEncoded() == "Plain ASCII string requiring 0/no encoding")
        #expect(try "".headerEncoded() == "")
    }

    @Test func quotedPrintableInit() throws {
        #expect(try String(quotedPrintable: .quotedPrintable) == decodedQuotedPrintable)
    }

    @Test func decodingQuotedPrintable() throws {
        let quotedPrintable: String = String(data: .quotedPrintable, encoding: .ascii)!
        #expect(try quotedPrintable.decodingQuotedPrintable() == decodedQuotedPrintable)
    }

    @Test func decodingBase64() throws {
        #expect(try "4p2k77iP4p2k77iP4p2k77iPw6nDhvCfpJYiXOKdpO+4j+KdpO+4jw==".decodingBase64() == "❤️❤️❤️éÆ🤖\"\\❤️❤️")
        #expect(throws: MIMEError.self) {
            try "4p2k77iP4p2k77iPw6nDhvCfpJYi4j+KdpO+4jw==".decodingBase64()
        }
    }

    @Test func unwrapping() {
        #expect("<1762463150.A51D5B17@example.com>".unwrapping("<", ">") == "1762463150.A51D5B17@example.com")
        #expect("<1762463150.A51D5B17@example.com>".unwrapping("<", "") == "1762463150.A51D5B17@example.com>")
        #expect("<1762463150.A51D5B17@example.com>".unwrapping("", ">") == "<1762463150.A51D5B17@example.com")
        #expect("<1762463150.A51D5B17@example.com>".unwrapping("[", "]") == "<1762463150.A51D5B17@example.com>")
        #expect("1762463150.A51D5B17@example.com>".unwrapping("<", ">") == "1762463150.A51D5B17@example.com")
        #expect("<1762463150.A51D5B17@example.com".unwrapping("<", ">") == "1762463150.A51D5B17@example.com")
        #expect("<1762463150.A51D5B17@example.com>".unwrapping("", "") == "<1762463150.A51D5B17@example.com>")
    }
}

private extension Data {
    static var quotedPrintable: Self { try! Bundle.module.data(forResource: "quoted-printable.html") }
}

private let decodedQuotedPrintable = "<p>Safe & sound café</p>"

// swift-format-ignore
private let encodedQuotedPrintable: String = """
=?utf-8?Q?=E2=9D=A4=EF=B8=8F=E2=9D=A4=EF=B8=8F=E2=9D=A4=EF=B8=8F=C3=A9=C3=86=
=F0=9F=A4=96"\\=E2=9D=A4=EF=B8=8F=E2=9D=A4=EF=B8=8F?=
"""

extension StringTests {
    @Test func quotedPrintableInitErrors() throws {
        #expect(try String(quotedPrintable: "caf=E9", encoding: .isoLatin1) == "café")
        #expect(throws: MIMEError.dataNotQuotedPrintable) {
            try String(quotedPrintable: "caf=ZZ")
        }
        #expect(throws: MIMEError.dataNotQuotedPrintable) {
            try String(quotedPrintable: "=FF", encoding: .utf8)  // Not a UTF-8 byte sequence
        }
    }

    @Test func base64Init() throws {
        #expect(try String(base64: "Y2Fmw6k=".data(using: .ascii)!) == "café")
        #expect(throws: MIMEError.self) {
            try String(base64: Data([0xFF]))  // Not ASCII
        }
        #expect(throws: MIMEError.dataNotFound) {
            try String(base64: "café")  // Neither base64 nor ASCII
        }
    }

    @Test func headerDecodedCharacterSets() throws {
        #expect(try "=?US-ASCII?Q?plain?=".headerDecoded() == "plain")
        #expect(try "=?ISO-8859-1?Q?caf=E9?=".headerDecoded() == "café")
        #expect(try "=?ISO-8859-2?Q?=B1?=".headerDecoded() == "ą")
        #expect(throws: MIMEError.self) {
            try "=?x-not-a-charset?Q?abc?=".headerDecoded()
        }
        #expect(throws: MIMEError.self) {
            try "=?UTF-8?X?abc?=".headerDecoded()  // Encoding is neither B nor Q
        }
        #expect(throws: MIMEError.self) {
            try "=?UTF-8?B?=".headerDecoded()  // No encoded text
        }
    }

    @Test func htmlEntitiesDecodedUnknown() {
        #expect("&#xZZ; &#99999999999; &foo;".htmlEntitiesDecoded() == "&#xZZ; &#99999999999; &foo;")
    }
}
