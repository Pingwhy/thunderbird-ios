// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Account
import Testing

struct SMTPAuthenticationTests {
    @Test func passwordAuthorizationUsesLogin() throws {
        let server = Server(
            .smtp,
            connectionSecurity: .startTLS,
            authenticationType: .password,
            username: "sender@example.test",
            hostname: "smtp.example.test",
            port: 587
        )
        let smtp = try SMTP.Server(server, authorization: .basic(user: "sender@example.test", password: "synthetic-password"))

        #expect(smtp.authenticationMethod == .login)
        #expect(smtp.username == "sender@example.test")
        #expect(smtp.password == "synthetic-password")
        #expect(smtp.port == 587)
    }

    @Test(arguments: [
        (Server.ConnectionSecurity.none, SMTP.ConnectionSecurity.none),
        (.startTLS, .startTLS),
        (.tls, .tls)
    ])
    func connectionSecurityIsMappedExplicitly(accountSecurity: Server.ConnectionSecurity, smtpSecurity: SMTP.ConnectionSecurity) throws {
        let server = Server(
            .smtp,
            connectionSecurity: accountSecurity,
            authenticationType: .none,
            hostname: "smtp.example.test"
        )
        let smtp = try SMTP.Server(server, authorization: .none)

        #expect(smtp.connectionSecurity == smtpSecurity)
    }

    @Test func oauthAuthorizationUsesXOAuth2() throws {
        let server = Server(
            .smtp,
            connectionSecurity: .tls,
            authenticationType: .oauth2,
            username: "sender@example.test",
            hostname: "smtp.example.test",
            port: 465
        )
        let authorization = Authorization.oauth(
            user: "sender@example.test",
            token: .bearer("synthetic-access-token", .distantFuture),
            refresh: .refresh("synthetic-refresh-token")
        )
        let smtp = try SMTP.Server(server, authorization: authorization)

        #expect(smtp.authenticationMethod == .xoauth2)
        #expect(smtp.password == "synthetic-access-token")
        #expect(smtp.connectionSecurity == .tls)
    }

    @Test func expiredOauthAuthorizationIsRejected() {
        let server = Server(
            .smtp,
            connectionSecurity: .startTLS,
            authenticationType: .oauth2,
            username: "sender@example.test",
            hostname: "smtp.example.test"
        )
        let authorization = Authorization.oauth(
            user: "sender@example.test",
            token: .bearer("expired-synthetic-token", .distantPast),
            refresh: .refresh("synthetic-refresh-token")
        )

        #expect(throws: SMTPError.authenticationExpired) {
            try SMTP.Server(server, authorization: authorization)
        }
    }

    @Test func unauthenticatedServerMayUsePlaintextButAuthenticatedServerMayNot() throws {
        let plaintextServer = Server(
            .smtp,
            connectionSecurity: .none,
            authenticationType: .none,
            hostname: "smtp.example.test"
        )
        #expect(try SMTP.Server(plaintextServer, authorization: .none).connectionSecurity == .none)

        let authenticatedServer = Server(
            .smtp,
            connectionSecurity: .none,
            authenticationType: .password,
            username: "sender@example.test",
            hostname: "smtp.example.test"
        )
        #expect(throws: SMTPError.requiredTLSNotConfigured) {
            try SMTP.Server(authenticatedServer, authorization: .basic(user: "sender@example.test", password: "synthetic-password"))
        }
    }
}
