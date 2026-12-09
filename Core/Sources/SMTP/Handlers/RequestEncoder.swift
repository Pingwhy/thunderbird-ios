// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import EmailAddress
import Foundation
import MIME
import NIOCore

/// The commands the client sends, in the order a send uses them.
enum Request {
    /// `EHLO`, the greeting, with a host name.
    ///
    /// ``SendHandler`` passes the server's host name, but
    /// [RFC 5321](https://www.rfc-editor.org/rfc/rfc5321#section-4.1.1.1) expects the client's own domain or address.
    // TODO: Send the client's own host name, or an address literal, in `EHLO`.
    case hello(String)
    /// `STARTTLS`, which asks to upgrade the connection to TLS.
    case startTLS
    /// `AUTH LOGIN`, which starts signing in with a user name and password.
    ///
    case authLogin
    /// `AUTH XOAUTH2` with a base64-encoded user and bearer token.
    case authXOAuth2(user: String, token: String)
    /// Empty response to an OAuth challenge that reports an authentication failure.
    case authContinuation
    /// The user name for `AUTH LOGIN`, written as base64.
    case authUser(String)
    /// The password for `AUTH LOGIN`, written as base64.
    case authPassword(String)
    /// `MAIL FROM` with the sender's address.
    case mailFrom(EmailAddress)
    /// `RCPT TO` with one recipient's address.
    case recipient(EmailAddress)
    /// `DATA`, which asks to start sending the email.
    case data
    /// The email itself: its headers, its body, and the line with a single `.` that ends it.
    case transferData(Email)
    /// `QUIT`, which ends the session.
    case quit
}

/// Writes each ``Request`` as the line of text SMTP sends, ending with CRLF.
struct RequestEncoder: MessageToByteEncoder {

    // MARK: MessageToByteEncoder
    typealias OutboundIn = Request

    /// Write one command.
    ///
    /// For ``Request/transferData(_:)`` the email is written as `From`, `To`, optional `Cc`, `Date`, `Message-ID` and `Subject`
    /// headers, then the body's own headers and content, then the line with a single `.`. The `To` addresses are
    /// separated with commas, as [RFC 5322](https://www.rfc-editor.org/rfc/rfc5322#section-3.4) requires. Body lines
    /// that start with `.` are sent with an extra `.`
    /// ([RFC 5321 section 4.5.2](https://www.rfc-editor.org/rfc/rfc5321#section-4.5.2)), so only that last line ends
    /// the email.
    ///
    /// - Parameters:
    ///   - data: The command to write.
    ///   - out: The buffer to write it to.
    /// - Important: Several things about the email text don't follow the standards yet:
    ///   - Names and subjects that aren't ASCII are written as raw UTF-8, not as
    ///     [RFC 2047](https://www.rfc-editor.org/rfc/rfc2047) encoded words.
    ///   - A line break in a display name can start a new header.
    ///   - There is no `MIME-Version` header for a single-part body.
    ///   - The `Date` header follows the device's locale and calendar (#626).
    // TODO: Encode non-ASCII names and the subject with `headerEncoded()` (#643), remove line breaks from header values
    // (#644), and always write `MIME-Version`.
    func encode(data: OutboundIn, out: inout ByteBuffer) throws {
        switch data {
        case .hello(let hostname):
            out.writeString("EHLO \(hostname)")
        case .startTLS:
            out.writeString("STARTTLS")
        case .authLogin:
            out.writeString("AUTH LOGIN")
        case .authXOAuth2(let user, let token):
            let payload: String = "user=\(user)\u{1}auth=Bearer \(token)\u{1}\u{1}"
            out.writeString("AUTH XOAUTH2 ")
            out.writeBytes((payload.data(using: .utf8) ?? Data()).base64EncodedData())
        case .authContinuation:
            break
        case .authUser(let value), .authPassword(let value):
            out.writeBytes((value.data(using: .utf8) ?? Data()).base64EncodedData())
        case .mailFrom(let emailAddress):
            out.writeString("MAIL FROM:<\(emailAddress.value)>")
        case .recipient(let emailAddress):
            out.writeString("RCPT TO:<\(emailAddress.value)>")
        case .data:
            out.writeString("DATA")
        case .transferData(let email):
            out.writeString("From: \(headerValue(email.sender.description))\(crlf)")
            out.writeString("To: \(headerValue(email.recipients.map { $0.description }.joined(separator: ", ")))\(crlf)")
            if !email.copied.isEmpty {
                out.writeString("Cc: \(headerValue(email.copied.map { $0.description }.joined(separator: ", ")))\(crlf)")
            }
            out.writeString("Date: \(email.date.rfc822Format())\(crlf)")
            out.writeString("Message-ID: \(email.messageID)\(crlf)")
            out.writeString("Subject: \(headerValue(email.subject))\(crlf)")
            out.writeBytes(email.body.rawValue.dotStuffed())
            out.writeString("\(crlf).")
        case .quit:
            out.writeString("QUIT")
        }
        out.writeString(crlf)
    }
}

/// Prevent user supplied header content from creating additional message headers.
private func headerValue(_ value: String) -> String {
    value.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
}

/// Extends `Data` with functions for resolving specific sequences that terminate emails.
private extension Data {
    /// The data with an extra `.` added to every line that starts with `.`, as
    /// [RFC 5321 section 4.5.2](https://www.rfc-editor.org/rfc/rfc5321#section-4.5.2) requires, so no line of the
    /// email can be read as the `.` that ends it. The server removes the extra `.` again.
    func dotStuffed() -> Self {
        var stuffed: Self = Self()
        stuffed.reserveCapacity(count)
        var isLineStart: Bool = true
        for byte in self {
            if isLineStart, byte == UInt8(ascii: ".") {
                stuffed.append(byte)
            }
            stuffed.append(byte)
            isLineStart = byte == UInt8(ascii: "\n")
        }
        return stuffed
    }
}
