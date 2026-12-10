// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import EmailAddress
import NIOCore
import NIOSSL

/// Runs one SMTP transaction, sending each command when the reply to the previous one arrives.
///
/// The steps are: wait for the greeting, `EHLO`, optionally `STARTTLS`, authenticate using the configured method,
/// then send `MAIL FROM`, `RCPT TO` for every recipient, `DATA`, and `QUIT`. `DATA` is sent only after every recipient
/// is accepted. `done` succeeds after the reply to `QUIT`, or fails with the first error.
final class SendHandler: ChannelInboundHandler, @unchecked Sendable {
    let email: Email
    /// Unique To, Cc and Bcc recipients, all of which must be accepted before DATA.
    let recipients: [EmailAddress]
    /// The server, its security setting and the credentials.
    let server: Server

    /// Make a handler for one send.
    ///
    /// - Parameters:
    ///   - email: The email to send.
    ///   - recipients: The unique addresses for `RCPT TO`.
    ///   - server: The server and credentials.
    ///   - done: Succeeds when the server accepts `QUIT`, or fails with the first error. If the recipient's address is
    ///     empty, it fails at once with ``SMTPError/emailRecipientNotFound``.
    init(_ email: Email, recipients: [EmailAddress], server: Server, done: EventLoopPromise<Void>) {
        self.email = email
        self.recipients = recipients
        self.server = server
        self.done = done
        if recipients.isEmpty || recipients.contains(where: { $0.value.isEmpty }) {
            expect = .error(SMTPError.emailRecipientNotFound)
        }
    }

    private var recipientIndex: Int = 0

    /// The reply the handler is waiting for, which decides the next command.
    private enum Expect {
        case initialMessageFromServer
        case okForHello
        case okForStartTLS
        case tlsHandlerToBeAdded
        case okForAuthBegin
        case okAfterOAuth
        case okAfterOAuthChallenge
        case okAfterUsername
        case okAfterPassword
        case okAfterMailFrom
        case okAfterRecipient
        case okAfterData
        case okAfterTransferData
        case okAfterQuit
        case error(Error)
        case nothing
    }

    private let done: EventLoopPromise<Void>
    private var context: ChannelHandlerContext?

    /// The current step. Setting it to `.error` fails `done`.
    private var expect: Expect = .initialMessageFromServer {
        didSet {
            guard case .error(let error) = expect else { return }
            done.fail(error)
        }
    }

    /// Write a command, and fail `done` if the write fails.
    private func send(context: ChannelHandlerContext, command: Request) {
        context.writeAndFlush(wrapOutboundOut(command)).cascadeFailure(to: done)
    }

    /// Require the reply code for the current SMTP command before continuing.
    private func require(_ code: Int, _ accepted: Set<Int>, text: String) -> Bool {
        guard accepted.contains(code) else {
            expect = .error(SMTPError.response("Unexpected SMTP response: \(code) \(text)"))
            return false
        }
        return true
    }

    /// Start the configured authentication method after transport encryption is ready.
    ///
    /// Uses and then clears the context saved in `context`. The check succeeds right away when it runs on the event
    /// loop, which it always does here.
    private func sendAuthentication() {
        @Sendable func send() {
            guard let context else { return }
            switch server.authenticationMethod {
            case .none:
                self.send(context: context, command: .mailFrom(email.sender))
                expect = .okAfterMailFrom
            case .login:
                self.send(context: context, command: .authLogin)
                expect = .okForAuthBegin
            case .xoauth2:
                self.send(context: context, command: .authXOAuth2(user: server.username, token: server.password))
                expect = .okAfterOAuth
            }
        }

        switch server.connectionSecurity {
        case .startTLS:
            if let context {
                context.channel.pipeline.handler(type: NIOSSLClientHandler.self).map { _ in
                    send()  // SSL handler present in pipeline
                }.whenFailure { error in
                    self.expect = .error(error)
                }
            } else {
                expect = .error(SMTPError.requiredTLSNotConfigured)
            }
        case .tls, .none:
            send()  // `.tls` is provided by Network.framework during bootstrap
        }
        self.context = nil
    }

    // MARK: ChannelInboundHandler
    typealias OutboundIn = Email
    typealias OutboundOut = Request
    typealias InboundIn = Response

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        switch unwrapInboundIn(data) {
        case .error(let error):
            if case .okAfterRecipient = expect, recipients.indices.contains(recipientIndex) {
                expect = .error(SMTPError.response("Recipient \(recipients[recipientIndex].value) rejected: \(error)"))
            } else {
                expect = .error(SMTPError.response(error))
            }
        case .ok(let code, let text):
            switch expect {
            case .initialMessageFromServer:
                guard require(code, [220], text: text) else { break }
                send(context: context, command: .hello(server.hostname))
                expect = .okForHello
            case .okForHello:
                guard require(code, [250], text: text) else { break }
                switch server.connectionSecurity {
                case .startTLS:
                    send(context: context, command: .startTLS)
                    expect = .okForStartTLS
                case .tls, .none:
                    self.context = context
                    sendAuthentication()
                }
            case .okForStartTLS:
                guard require(code, [220], text: text) else { break }
                expect = .tlsHandlerToBeAdded
                self.context = context
                context.channel.eventLoop.makeCompletedFuture {
                    try context.channel.pipeline.syncOperations.addHandler(
                        try NIOSSLClientHandler(context: .ssl, serverHostname: server.hostname),
                        position: .first
                    )
                }.whenComplete { result in
                    switch self.expect {
                    case .tlsHandlerToBeAdded:
                        switch result {
                        case .failure(let error):
                            self.expect = .error(error)
                        case .success:
                            self.sendAuthentication()
                        }
                        break
                    default:
                        self.expect = .error(SMTPError.requiredTLSNotConfigured)
                    }
                }
            case .tlsHandlerToBeAdded:
                expect = .error(SMTPError.response("Unexpected SMTP reply while enabling TLS"))
            case .okForAuthBegin:
                guard require(code, [334], text: text) else { break }
                send(context: context, command: .authUser(server.username))
                expect = .okAfterUsername
            case .okAfterOAuth:
                if code == 334 {
                    send(context: context, command: .authContinuation)
                    expect = .okAfterOAuthChallenge
                } else if code == 235 {
                    send(context: context, command: .mailFrom(email.sender))
                    expect = .okAfterMailFrom
                } else {
                    expect = .error(SMTPError.response("Unexpected OAuth authentication response: \(code) \(text)"))
                }
            case .okAfterOAuthChallenge:
                expect = .error(SMTPError.response("Unexpected OAuth challenge response: \(code) \(text)"))
            case .okAfterUsername:
                guard require(code, [334], text: text) else { break }
                send(context: context, command: .authPassword(server.password))
                expect = .okAfterPassword
            case .okAfterPassword:
                guard require(code, [235], text: text) else { break }
                send(context: context, command: .mailFrom(email.sender))
                expect = .okAfterMailFrom
            case .okAfterMailFrom:
                guard require(code, [250], text: text) else { break }
                send(context: context, command: .recipient(recipients[recipientIndex]))
                expect = .okAfterRecipient
            case .okAfterRecipient:
                guard require(code, [250, 251, 252], text: text) else { break }
                recipientIndex += 1
                if recipientIndex < recipients.count {
                    send(context: context, command: .recipient(recipients[recipientIndex]))
                    expect = .okAfterRecipient
                } else {
                    send(context: context, command: .data)
                    expect = .okAfterData
                }
            case .okAfterData:
                guard require(code, [354], text: text) else { break }
                send(context: context, command: .transferData(email))
                expect = .okAfterTransferData
            case .okAfterTransferData:
                guard require(code, [250], text: text) else { break }
                send(context: context, command: .quit)
                expect = .okAfterQuit
            case .okAfterQuit:
                guard require(code, [221], text: text) else { break }
                done.succeed()
                expect = .nothing
            case .error:
                // Keep the first failure and avoid crashing if the server sends more data while the channel closes.
                break
            case .nothing:
                break
            }
        }
    }

    /// Fail the send with ``SMTPError/remoteConnectionClosed`` when the connection closes.
    func channelInactive(context: ChannelHandlerContext) {
        switch expect {
        case .nothing, .error:
            break
        default:
            expect = .error(SMTPError.remoteConnectionClosed)
        }
    }

    /// Fail the send with any error from the pipeline, and close the connection.
    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        expect = .error(error)
        context.close(promise: nil)
    }
}

/// Extends `NIOSSLContext` with the client context used after `STARTTLS`.
private extension NIOSSLContext {
    /// A client TLS context with the default configuration, which verifies the server's certificate. It's the same as
    /// the one in `SMTPClient.swift`.
    static var ssl: Self { try! Self(configuration: .makeClientConfiguration()) }
}
