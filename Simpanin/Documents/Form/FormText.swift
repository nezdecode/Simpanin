//
//  FormText.swift
//  Simpanin
//
//  Created by Inez Amanda on 5/11/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Foundation
import Parsers
import VaultCore

/// The texts the form shows for its marks and refusals, and the duplicate alert's title.
nonisolated enum FormText {
    /// What shows under the type or the expiry: "Periksa lagi", with its reason when one is known.
    static func text(for note: DocumentForm.Note, numberKey: String?, onType: Bool = false) -> LocalizedStringResource {
        switch note {
        case .refusal(let problem): reason(for: problem)
        case .mark(nil): .reviewCheckAgain
        case .mark(let reason?):
            .reviewMarkWithReason(String(localized: reasonText(reason, numberKey: numberKey, onType: onType)))
        case .dateFromAnotherType: .reviewMarkWithReason(String(localized: .reviewDateFromAnotherType))
        }
    }

    // swiftlint:disable cyclomatic_complexity - each case is a lookup in an exhaustive switch, not a branch
    /// The text of a reason. Three name the number that holds the birth date: the NIK on a KTP, the number
    /// on a SIM, and any other number key reads as the NIK. On the type, a lookalike is a SIM class read
    /// with a 1 for an I.
    static func reasonText(_ reason: CheckReason, numberKey: String?, onType: Bool = false) -> LocalizedStringResource {
        let onSIMNumber = numberKey == FieldKey.simNumber
        return switch reason {
        case .mixedLayout: .reviewReasonMixedLayout
        case .impossibleDate: .reviewReasonImpossibleDate
        case .disagreesWithBirthDate:
            onSIMNumber ? .reviewReasonDisagreesWithBirthDateSimNumber : .reviewReasonDisagreesWithBirthDateNik
        case .sexDisagrees: onSIMNumber ? .reviewReasonSexDisagreesSimNumber : .reviewReasonSexDisagreesNik
        case .implausibleExpiry: .reviewReasonImplausibleExpiry
        case .noDateInNumber: onSIMNumber ? .reviewReasonNoDateInNumberSimNumber : .reviewReasonNoDateInNumberNik
        case .lookalike: onType ? .reviewReasonLookalikeType : .reviewReasonLookalike
        case .oddCharacters: .reviewReasonOddCharacters
        case .severalNumbers: .reviewReasonSeveralNumbers
        case .severalDates: .reviewReasonSeveralDates
        case .classUnclear: .reviewReasonClassUnclear
        case .noDocumentRecognized: .reviewReasonNoDocumentRecognized
        case .notFound: .reviewReasonNotFound
        case .readFromAnotherLine: .reviewReasonReadFromAnotherLine
        case .expiryUnconfirmed: .reviewReasonExpiryUnconfirmed
        case .mayContinue: .reviewReasonMayContinue
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// "Kamu sudah punya SIM A dengan nomor ini.": a KTP has a NIK, a SIM a number.
    static func duplicateTitle(_ name: DocumentType) -> LocalizedStringResource {
        name == .ktp ? .reviewDuplicateKtp : .reviewDuplicateSim(String(localized: DocumentStyle.name(name)))
    }

    static func reason(for problem: DocumentForm.FieldProblem) -> LocalizedStringResource {
        switch problem {
        case .notADate: .reviewNotADate
        case .birthDateInFuture: .reviewBirthDateInFuture
        case .nikLength: .reviewNikLength
        }
    }
}
