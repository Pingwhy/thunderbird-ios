// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Account
import Core
import MIME
import SwiftUI

/// A compose screen whose draft remains available when validation or SMTP delivery fails.
struct ComposeView: View {
    init(email: Email? = nil) {
        _email = State(initialValue: email)
        _selectedSender = State(initialValue: UUID())
        _to = State(initialValue: formatAddresses(email?.to ?? []))
        _cc = State(initialValue: formatAddresses(email?.cc ?? []))
        _bcc = State(initialValue: formatAddresses(email?.bcc ?? []))
        _subject = State(initialValue: email?.subject ?? "")
        _bodyHTML = State(initialValue: email?.body?.html() ?? email?.body?.text.map { "<pre>\(htmlEscapedForCompose($0))</pre>" } ?? "")
    }

    @Environment(AccountManager.self) private var accountManager: AccountManager
    @Environment(\.dismiss) private var dismiss
    @State private var email: Email?
    @State private var selectedSender: UUID
    @State private var to: String
    @State private var cc: String
    @State private var bcc: String
    @State private var subject: String
    @State private var bodyHTML: String
    @State private var isSending = false
    @State private var alert: ComposeAlert?

    private func addresses(from field: String) -> [EmailAddress] {
        field
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { EmailAddress(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.value.isEmpty }
    }

    @MainActor
    private func send() async {
        guard !isSending else { return }
        let toAddresses = addresses(from: to)
        let ccAddresses = addresses(from: cc)
        let bccAddresses = addresses(from: bcc)
        let allRecipients = toAddresses + ccAddresses + bccAddresses
        guard !allRecipients.isEmpty else {
            alert = ComposeAlert(title: "Add a recipient", message: "Enter at least one recipient address.")
            return
        }
        guard allRecipients.allSatisfy(\.isEmailAddress) else {
            alert = ComposeAlert(title: "Check the recipient addresses", message: "One or more addresses are invalid.")
            return
        }
        guard let account = accountManager.account(for: selectedSender),
            let sender = account.emailAddress,
            let outgoingServer = account.server(.smtp)
        else {
            alert = ComposeAlert(title: "Sending account unavailable", message: "Choose an account with an outgoing mail server.")
            return
        }

        isSending = true
        defer { isSending = false }
        await accountManager.checkAndRenewExpirations()
        guard accountManager.error == nil,
            let account = accountManager.account(for: selectedSender)
        else {
            alert = ComposeAlert(title: "Sign-in needs attention", message: accountManager.error?.description ?? "The selected account is no longer available.")
            return
        }

        do {
            let server = try SMTP.Server(outgoingServer, authorization: account.authorization)
            let body = try MIME.Body(part: MIME.Part(data: Data(bodyHTML.utf8), contentType: .text(.html, .utf8)))
            let message = SMTP.Email(
                sender: sender,
                recipients: toAddresses,
                copied: ccAddresses,
                blindCopied: bccAddresses,
                subject: subject,
                body: body
            )
            let client = SMTPClient(server)
            do {
                try await client.send(message)
                await client.shutdown()
            } catch {
                await client.shutdown()
                throw error
            }
            alert = ComposeAlert(
                title: "Message sent",
                message: "The outgoing mail server accepted your message.",
                dismissAfterAcknowledgement: true
            )
        } catch {
            alert = ComposeAlert(title: "Couldn't send message", message: AccountError(error)?.description ?? error.localizedDescription)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("From") {
                    Picker("Account", selection: $selectedSender) {
                        ForEach(accountManager.allAccounts) { account in
                            Text(account.name).tag(account.id)
                        }
                    }
                }

                Section("Recipients") {
                    TextField("To", text: $to, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    TextField("Cc", text: $cc, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    TextField("Bcc", text: $bcc, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                }

                Section("Subject") {
                    TextField("Subject", text: $subject)
                }
            }
            Divider()
            EmailBodyView(html: $bodyHTML, email: email, editable: true, showHeader: false)
                .frame(minHeight: 220)
        }
        .navigationTitle("Compose")
        .toolbar {
            ToolbarItem(placement: .trailing) {
                Button {
                    Task { await send() }
                } label: {
                    if isSending {
                        ProgressView()
                    } else {
                        Label("Send", systemImage: "paperplane.fill")
                    }
                }
                .disabled(isSending || accountManager.allAccounts.isEmpty)
            }
        }
        .onAppear {
            if !accountManager.allAccounts.contains(where: { $0.id == selectedSender }) {
                selectedSender = accountManager.allAccounts.first?.id ?? UUID()
            }
        }
        .alert(item: $alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK")) {
                if alert.dismissAfterAcknowledgement { dismiss() }
            })
        }
    }
}

private struct ComposeAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var dismissAfterAcknowledgement = false
}

private func formatAddresses(_ addresses: [EmailAddressProtocol]) -> String {
    addresses
        .flatMap { $0.addresses }
        .map(\.description)
        .joined(separator: ", ")
}

private func htmlEscapedForCompose(_ text: String) -> String {
    text
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
}

/// Extends `ToolbarItemPlacement` with platform-appropriate trailing placement.
private extension ToolbarItemPlacement {
    static var trailing: Self {
        #if os(iOS)
        .topBarTrailing
        #else
        .automatic
        #endif
    }
}
