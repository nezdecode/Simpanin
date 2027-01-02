//
//  SettingsView.swift
//  Simpanin
//
//  Created by Inez Amanda on 14/10/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import SwiftUI
import VaultCore

struct SettingsView: View {
    let vault: AppVault
    let lock: LockController
    let library: LibraryModel
    /// Builds a document opened from Baru dihapus; the list owns the store it needs.
    let documentScreen: (VaultCore.Document) -> DocumentDetailView
    /// Owned here and shared with Data lama, so the size and the list come from one place.
    @State private var oldVaults: OldVaultsModel

    init(
        vault: AppVault, lock: LockController, library: LibraryModel,
        documentScreen: @escaping (VaultCore.Document) -> DocumentDetailView
    ) {
        self.vault = vault
        self.lock = lock
        self.library = library
        self.documentScreen = documentScreen
        _oldVaults = State(initialValue: OldVaultsModel(store: vault.store, folder: vault.locations.quarantine))
    }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    AutoLockView(lock: lock)
                } label: {
                    LabeledContent {
                        Text(lock.autoLock.title)
                    } label: {
                        Text(.settingsAutoLock)
                    }
                }
                .accessibilityIdentifier("settings.autoLock")
            } header: {
                Text(.settingsSecurity)
            }
            Section {
                NavigationLink {
                    RecentlyDeletedView(library: library, documentScreen: documentScreen)
                } label: {
                    LabeledContent {
                        // No count while the list can't load: a 0 would say the bin is empty.
                        if !library.loadFailed {
                            Text(library.deleted.count, format: .number)
                        }
                    } label: {
                        Text(.listRecentlyDeleted)
                    }
                }
                .accessibilityIdentifier("settings.recentlyDeleted")
                NavigationLink {
                    OldVaultsView(model: oldVaults)
                } label: {
                    LabeledContent {
                        if !oldVaults.loadFailed, oldVaults.totalSizeInBytes > 0 {
                            Text(verbatim: oldVaults.totalSizeInBytes.formatted(.byteCount(style: .file)))
                        }
                    } label: {
                        Text(.settingsOldVaults)
                    }
                }
                .accessibilityIdentifier("settings.oldVaults")
            } header: {
                Text(.settingsData)
            }
            #if DEBUG
                Section {
                    NavigationLink {
                        DeviceChecksView(vault: vault, lock: lock)
                    } label: {
                        Text(verbatim: "Device checks")
                    }
                }
            #endif
            // No Privasi heading until "Cara Simpanin melindungi dokumenmu" exists; a heading with
            // nothing under it would look broken.
            Section {
                if let url = URL.privacyPolicy {
                    webLink(.settingsPrivacyPolicy, to: url)
                        .accessibilityIdentifier("settings.privacyPolicy")
                }
                if let url = URL.support {
                    webLink(.settingsSupport, to: url)
                        .accessibilityIdentifier("settings.support")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 16) {
                    Text(.privacyDeviceOnly)
                    Label {
                        Text(.settingsNoAccount(Bundle.main.shortVersion))
                    } icon: {
                        Image(systemName: "checkmark.shield").foregroundStyle(.tint).accessibilityHidden(true)
                    }
                }
            }
        }
        .navigationTitle(Text(.settingsTitle))
        .task { await oldVaults.reload() }
    }

    /// A page that opens in the browser, so the app itself still makes no network calls.
    private func webLink(_ title: LocalizedStringResource, to url: URL) -> some View {
        Link(destination: url) {
            LabeledContent {
                Image(systemName: "arrow.up.right").accessibilityHidden(true)
            } label: {
                Text(title)
            }
        }
    }
}

extension Bundle {
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
