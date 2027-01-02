//
//  URLSystemLinksTests.swift
//  SimpaninTests
//
//  Created by Inez Amanda on 31/12/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Foundation
import Testing

@testable import Simpanin

@MainActor
@Suite("System links")
struct URLSystemLinksTests {
    /// The way out for a vault written by a newer version, so it has to reach Simpanin's page.
    @Test func theAppStoreLinkOpensSimpaninsPage() {
        #expect(URL.appStore?.absoluteString == "itms-apps://apps.apple.com/app/id6854518699")
    }

    /// App Review needs the policy reachable from inside the app, so these have to be the published pages.
    @Test func thePrivacyAndSupportLinksOpenSimpaninsPages() {
        #expect(URL.privacyPolicy?.absoluteString == "https://www.inezamanda.com/simpanin/privacy")
        #expect(URL.support?.absoluteString == "https://www.inezamanda.com/simpanin/support")
    }
}
