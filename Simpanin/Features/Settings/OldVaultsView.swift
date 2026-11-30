//
//  OldVaultsView.swift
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

/// "Data lama": old vaults moved aside by "Mulai vault baru". Deleting one asks first, because it
/// also deletes the old vault's Keychain item.
struct OldVaultsView: View {
    let model: OldVaultsModel
    @State private var pendingDelete: QuarantinedVault?

    var body: some View {
        Group {
            if model.loadFailed {
                // Scrolls, so "Coba lagi" stays reachable at the largest text sizes.
                ScrollView {
                    LoadFailedView(title: OldVaultText.loadFailedTitle) { Task { await model.reload() } }
                        .padding(.top, 80)
                }
                .background(Color(.systemGroupedBackground))
            } else {
                List {
                    Section {
                        if model.vaults.isEmpty && model.unreadable.isEmpty {
                            Text(.oldVaultsEmpty).foregroundStyle(.secondary)
                        }
                        ForEach(model.vaults, id: \.folder) { old in
                            OldVaultRow(vault: old) { pendingDelete = old }
                        }
                        ForEach(model.unreadable, id: \.url) { folder in
                            UnreadableFolderRow(folder: folder)
                        }
                    } header: {
                        Text(.oldVaultsExplanation).textCase(nil)
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            if !model.vaults.isEmpty { Text(.oldVaultsFooter) }
                            if !model.unreadable.isEmpty { Text(.oldVaultsUnreadableFooter) }
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(.settingsOldVaults))
        .task { await model.reload() }
        .confirmationDialog(
            Text(.oldVaultsDeleteConfirm),
            isPresented: Binding(isPresent: $pendingDelete),
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                if let old = pendingDelete { Task { await model.delete(old) } }
                pendingDelete = nil
            } label: {
                Text(.buttonDeleteForever)
            }
        } message: {
            Text(.oldVaultsDeleteMessage)
        }
        .alert(Text(OldVaultText.deleteFailedTitle), isPresented: Bindable(model).deleteFailed) {
            Button {
                model.deleteFailed = false
            } label: {
                Text(.buttonOk)
            }
        } message: {
            Text(OldVaultText.deleteFailedMessage)
        }
    }
}
