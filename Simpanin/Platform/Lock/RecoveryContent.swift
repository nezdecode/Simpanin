//
//  RecoveryContent.swift
//  Simpanin
//
//  Created by Inez Amanda on 14/10/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Foundation
import Observation
import VaultCore

/// A recovery screen's text and its way out, from the recovery table.
nonisolated struct RecoveryContent: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case retry, openSettings, startNewVault, openAppStore, dismiss
    }

    /// The design's four tones follow what the user has to do, not how bad the error is.
    enum Tone: Equatable, Sendable {
        case needsAction, temporary, decision, update

        var systemImage: String {
            switch self {
            case .needsAction: "lock"
            case .temporary: "arrow.clockwise"
            case .decision: "questionmark"
            case .update: "arrow.up"
            }
        }
    }

    let message: LocalizedStringResource
    let action: Action

    var tone: Tone {
        switch action {
        case .openSettings: .needsAction
        case .startNewVault: .decision
        case .openAppStore: .update
        case .retry, .dismiss: .temporary
        }
    }

    init(_ screen: RecoveryScreen) {
        switch screen {
        case .keyMissing: (message, action) = (.recoveryKeyMissing, .startNewVault)
        case .vaultUnreadable: (message, action) = (.recoveryVaultUnreadable, .startNewVault)
        case .passcodeNeeded: (message, action) = (.recoveryPasscodeNeeded, .openSettings)
        case .passcodeTurnedOff: (message, action) = (.recoveryPasscodeTurnedOff, .openSettings)
        case .unlockPhoneAndRetry: (message, action) = (.recoveryUnlockPhoneAndRetry, .retry)
        case .cannotOpenNow: (message, action) = (.recoveryCannotOpenNow, .retry)
        case .updateApp: (message, action) = (.recoveryUpdateApp, .openAppStore)
        case .storageFullOnOpen: (message, action) = (.recoveryStorageFullOnOpen, .retry)
        case .storageFullOnSave: (message, action) = (.recoveryStorageFullOnSave, .dismiss)
        case .saveFailed: (message, action) = (.recoverySaveFailed, .dismiss)
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.message.key == rhs.message.key && lhs.action == rhs.action
    }
}

/// The one extra sentence some recovery screens carry, below the main text.
nonisolated enum RecoveryText {
    static func extra(_ screen: RecoveryScreen) -> LocalizedStringResource? {
        switch screen {
        case .passcodeNeeded: .recoveryExtraPasscodeNeeded
        case .passcodeTurnedOff: .recoveryExtraPasscodeTurnedOff
        case .cannotOpenNow: .recoveryExtraCannotOpenNow
        case .keyMissing: .recoveryExtraKeyMissing
        case .vaultUnreadable: .recoveryExtraVaultUnreadable
        case .updateApp: .recoveryExtraUpdateApp
        case .unlockPhoneAndRetry, .storageFullOnOpen, .storageFullOnSave, .saveFailed: nil
        }
    }
}
