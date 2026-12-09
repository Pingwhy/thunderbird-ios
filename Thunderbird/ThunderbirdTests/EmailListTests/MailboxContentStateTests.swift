// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@testable import Thunderbird
import Testing

struct MailboxContentStateTests {
    @Test func loadingDoesNotShowMailboxAsEmpty() {
        #expect(MailboxContentState.resolve(isLoading: true, hasEmails: false, hasError: false) == .loading)
    }

    @Test func successfulEmptyMailboxShowsEmptyState() {
        #expect(MailboxContentState.resolve(isLoading: false, hasEmails: false, hasError: false) == .empty)
    }

    @Test func failedMailboxLoadShowsFailureState() {
        #expect(MailboxContentState.resolve(isLoading: false, hasEmails: false, hasError: true) == .failed)
    }

    @Test func realMessagesRemainVisibleAfterRefreshError() {
        #expect(MailboxContentState.resolve(isLoading: false, hasEmails: true, hasError: true) == .messages)
    }
}
