//
//  URL+SystemLinks.swift
//  Simpanin
//
//  Created by Inez Amanda on 14/10/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import UIKit

/// Places outside the app that a screen can send the user to.
extension URL {
    /// Simpanin's own page in Settings; iOS doesn't allow linking deeper.
    static var appSettings: URL? { URL(string: UIApplication.openSettingsURLString) }
    /// Simpanin's page in the App Store. It opens only once the app is published.
    static var appStore: URL? { URL(string: "itms-apps://apps.apple.com/app/id\(appStoreID)") }
    /// Simpanin's privacy policy, which App Review asks for inside the app too, not only on its App Store page.
    static var privacyPolicy: URL? { URL(string: "https://www.inezamanda.com/simpanin/privacy") }
    /// Help with Simpanin, and how to reach its developer.
    static var support: URL? { URL(string: "https://www.inezamanda.com/simpanin/support") }

    /// The Apple ID App Store Connect gave the app; it never changes.
    private static let appStoreID = "6854518699"
}
