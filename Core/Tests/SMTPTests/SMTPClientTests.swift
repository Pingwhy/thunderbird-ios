// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import EmailAddress
import Foundation
import MIME
import NIOCore
import NIOEmbedded
@testable import SMTP
import Testing

struct SMTPClientTests {
    @Test(arguments: Server.allCases(disabled: false)) func send(server: Server) async throws {
        try await SMTPClient(server).send(.email(EmailAddress(server.username)))
    }

    // An email with no To, Cc or Bcc recipients used to return as if it had been sent (#640). The server host doesn't
    // exist, so the test can't pass by connecting; it passes only if the client refuses before connecting.
    @Test func send_throwsRecipientNotFound_whenEmailHasNoRecipients() async {
        let client: SMTPClient = SMTPClient(Server(hostname: "smtp.invalid", username: "user", password: "pass"), logger: nil)
        await #expect(throws: SMTPError.emailRecipientNotFound) {
            try await client.send(Email(sender: "sender@example.com"))
        }
        await #expect(throws: SMTPError.emailRecipientNotFound) {
            try await client.send([Email(sender: "sender@example.com")])
        }
    }

    @Test func sendHandler_sendsOAuthMessageAfterSimulatedSMTPReplies() throws {
        let channel = EmbeddedChannel()
        let done = channel.eventLoop.makePromise(of: Void.self)
        let server = Server(.none, hostname: "smtp.example.test", username: "alice@example.test", password: "access-token", authenticationMethod: .xoauth2)
        let message = Email(sender: "alice@example.test", recipients: ["bob@example.test"])
        try channel.pipeline.addHandler(SendHandler(message, recipients: message.allRecipients, server: server, done: done)).wait()

        try channel.writeInbound(Response.ok(220, "ready"))
        try assertNextRequest(channel, equals: "EHLO smtp.example.test\r\n")
        try channel.writeInbound(Response.ok(250, "hello"))
        try assertNextRequest(channel, equals: "AUTH XOAUTH2 dXNlcj1hbGljZUBleGFtcGxlLnRlc3QBYXV0aD1CZWFyZXIgYWNjZXNzLXRva2VuAQE=\r\n")
        try channel.writeInbound(Response.ok(235, "authenticated"))
        try assertNextRequest(channel, equals: "MAIL FROM:<alice@example.test>\r\n")
        try channel.writeInbound(Response.ok(250, "sender accepted"))
        try assertNextRequest(channel, equals: "RCPT TO:<bob@example.test>\r\n")
        try channel.writeInbound(Response.ok(250, "recipient accepted"))
        try assertNextRequest(channel, equals: "DATA\r\n")
        try channel.writeInbound(Response.ok(354, "send data"))
        try assertNextRequestStartsWith(channel, prefix: "From: alice@example.test\r\nTo: bob@example.test\r\n")
        try channel.writeInbound(Response.ok(250, "message accepted"))
        try assertNextRequest(channel, equals: "QUIT\r\n")
        try channel.writeInbound(Response.ok(221, "bye"))
        try done.futureResult.wait()
        _ = try channel.finish()
    }

    @Test func sendHandler_surfacesSimulatedOAuthAuthenticationFailure() throws {
        let channel = EmbeddedChannel()
        let done = channel.eventLoop.makePromise(of: Void.self)
        let server = Server(.none, hostname: "smtp.example.test", username: "alice@example.test", password: "expired-token", authenticationMethod: .xoauth2)
        let message = Email(sender: "alice@example.test", recipients: ["bob@example.test"])
        try channel.pipeline.addHandler(SendHandler(message, recipients: message.allRecipients, server: server, done: done)).wait()

        try channel.writeInbound(Response.ok(220, "ready"))
        try channel.writeInbound(Response.ok(250, "hello"))
        try assertNextRequest(channel, equals: "AUTH XOAUTH2 dXNlcj1hbGljZUBleGFtcGxlLnRlc3QBYXV0aD1CZWFyZXIgZXhwaXJlZC10b2tlbgEB\r\n")
        try channel.writeInbound(Response.ok(334, "OAuth token rejected"))
        try assertNextRequest(channel, equals: "\r\n")
        try channel.writeInbound(Response.error("535 5.7.8 Authentication credentials invalid"))
        #expect(throws: SMTPError.response("535 5.7.8 Authentication credentials invalid")) {
            try done.futureResult.wait()
        }
    }

    @Test func sendHandlerSendsOneTransactionForUniqueToCcAndBccRecipients() throws {
        let channel = EmbeddedChannel()
        let done = channel.eventLoop.makePromise(of: Void.self)
        let server = Server(.none, hostname: "smtp.example.test", username: "alice@example.test", password: "unused", authenticationMethod: .none)
        let message = Email(
            sender: "alice@example.test",
            recipients: ["to@example.test", "repeat@example.test"],
            copied: ["copy@example.test", "to@example.test"],
            blindCopied: ["secret@example.test", "copy@example.test"]
        )
        try channel.pipeline.addHandler(SendHandler(message, recipients: message.allRecipients, server: server, done: done)).wait()

        #expect(message.allRecipients.map(\.value) == ["to@example.test", "repeat@example.test", "copy@example.test", "secret@example.test"])
        try channel.writeInbound(Response.ok(220, "ready"))
        try assertNextRequest(channel, equals: "EHLO smtp.example.test\r\n")
        try channel.writeInbound(Response.ok(250, "hello"))
        try assertNextRequest(channel, equals: "MAIL FROM:<alice@example.test>\r\n")
        try channel.writeInbound(Response.ok(250, "sender accepted"))
        for recipient in message.allRecipients {
            try assertNextRequest(channel, equals: "RCPT TO:<\(recipient.value)>\r\n")
            try channel.writeInbound(Response.ok(250, "recipient accepted"))
        }
        try assertNextRequest(channel, equals: "DATA\r\n")
        try channel.writeInbound(Response.ok(354, "send data"))
        let wireMessage = try nextRequest(channel)
        #expect(wireMessage.contains("To: to@example.test, repeat@example.test\r\n"))
        #expect(wireMessage.contains("Cc: copy@example.test, to@example.test\r\n"))
        #expect(!wireMessage.contains("secret@example.test"))
        try channel.writeInbound(Response.ok(250, "message accepted"))
        try assertNextRequest(channel, equals: "QUIT\r\n")
        try channel.writeInbound(Response.ok(221, "bye"))
        try done.futureResult.wait()
        _ = try channel.finish()
    }

    @Test func sendHandlerStopsBeforeDataWhenARecipientIsRejected() throws {
        let channel = EmbeddedChannel()
        let done = channel.eventLoop.makePromise(of: Void.self)
        let server = Server(.none, hostname: "smtp.example.test", username: "alice@example.test", password: "unused", authenticationMethod: .none)
        let message = Email(sender: "alice@example.test", recipients: ["first@example.test", "rejected@example.test", "not-attempted@example.test"])
        try channel.pipeline.addHandler(SendHandler(message, recipients: message.allRecipients, server: server, done: done)).wait()

        try channel.writeInbound(Response.ok(220, "ready"))
        try assertNextRequest(channel, equals: "EHLO smtp.example.test\r\n")
        try channel.writeInbound(Response.ok(250, "hello"))
        try assertNextRequest(channel, equals: "MAIL FROM:<alice@example.test>\r\n")
        try channel.writeInbound(Response.ok(250, "sender accepted"))
        try assertNextRequest(channel, equals: "RCPT TO:<first@example.test>\r\n")
        try channel.writeInbound(Response.ok(250, "first accepted"))
        try assertNextRequest(channel, equals: "RCPT TO:<rejected@example.test>\r\n")
        try channel.writeInbound(Response.error("550 5.1.1 recipient rejected"))

        #expect(throws: SMTPError.response("Recipient rejected@example.test rejected: 550 5.1.1 recipient rejected")) {
            try done.futureResult.wait()
        }
        #expect(try channel.readOutbound(as: Request.self) == nil)
        _ = try channel.finish()
    }

    @Test func sendHandlerReportsConnectionClosedBeforeGreeting() throws {
        let channel = EmbeddedChannel()
        let done = channel.eventLoop.makePromise(of: Void.self)
        let server = Server(.none, hostname: "smtp.example.test", username: "alice@example.test", password: "unused", authenticationMethod: .none)
        let message = Email(sender: "alice@example.test", recipients: ["bob@example.test"])
        try channel.pipeline.addHandler(SendHandler(message, recipients: message.allRecipients, server: server, done: done)).wait()

        try channel.close().wait()
        #expect(throws: SMTPError.remoteConnectionClosed) {
            try done.futureResult.wait()
        }
        _ = try channel.finish()
    }

    private func assertNextRequest(_ channel: EmbeddedChannel, equals expected: String) throws {
        let actual: String = try nextRequest(channel)
        #expect(actual == expected)
    }

    private func assertNextRequestStartsWith(_ channel: EmbeddedChannel, prefix: String) throws {
        let actual: String = try nextRequest(channel)
        #expect(actual.hasPrefix(prefix))
    }

    private func nextRequest(_ channel: EmbeddedChannel) throws -> String {
        guard let request = try channel.readOutbound(as: Request.self) else {
            Issue.record("Expected an SMTP command")
            return ""
        }
        var buffer = ByteBufferAllocator().buffer(capacity: 128)
        try RequestEncoder().encode(data: request, out: &buffer)
        return buffer.readString(length: buffer.readableBytes) ?? ""
    }
}

private extension Email {
    static func email(_ address: EmailAddress) -> Self {
        Self(
            sender: address,
            recipients: [
                address  // Send to self
            ],
            subject: "Example email subject",
            body: try! Body(
                part:
                    Part(data: "For a brief period of time, email body contents were made of plain, ASCII text only :)".data(using: .ascii)!, contentType: .text(.plain, .ascii))
            ),
            id: UUID(uuidString: "A51D5B17-CA61-4FF1-A4A8-C717289B8F9E")!
        )
    }
}
