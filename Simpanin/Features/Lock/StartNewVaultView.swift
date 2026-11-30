//
//  StartNewVaultView.swift
//  Simpanin
//
//  Created by Inez Amanda on 14/10/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import SwiftUI

/// "Mulai vault baru" with its typed confirmation.
struct StartNewVaultView: View {
    @State private var model: StartNewVaultModel
    @Environment(\.dismiss) private var dismiss

    /// The sheet creates a fresh model each time it opens, so the view owns it from then on.
    init(model: StartNewVaultModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(.startNewExplanation)
                    Text(.startNewInstruction(StartNewVaultModel.confirmationWord))
                    TextField(StartNewVaultModel.confirmationWord, text: $model.typed)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("startNew.field")
                }
                if model.failed {
                    Text(.startNewFailed).foregroundStyle(Color(.destructive))
                }
                Button {
                    Task {
                        await model.confirm()
                        if !model.failed { dismiss() }
                    }
                } label: {
                    Text(.buttonStartNewVault)
                }
                .disabled(!model.canConfirm)
                .accessibilityIdentifier("startNew.confirm")
            }
            .navigationTitle(Text(.startNewTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.buttonCancel)
                    }
                }
            }
        }
    }
}
