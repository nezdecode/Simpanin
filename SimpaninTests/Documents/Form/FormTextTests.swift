//
//  FormTextTests.swift
//  SimpaninTests
//
//  Created by Inez Amanda on 5/11/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Foundation
import Parsers
import Testing
import VaultCore

@testable import Simpanin

@Suite("Form texts")
struct FormTextTests {
    /// The keys are built at run time, so Xcode can't see they're missing; a missing one shows its key.
    @Test func everyReasonHasACatalogText() {
        for reason in CheckReason.allCases {
            for number in [FieldKey.nik, FieldKey.simNumber] {
                let text = String(localized: FormText.reasonText(reason, numberKey: number))
                #expect(!text.hasPrefix("review."), "\(reason.rawValue), \(number)")
                #expect(text.hasSuffix("."), "\(reason.rawValue), \(number)")
            }
        }
        let other = String(localized: FormText.text(for: .dateFromAnotherType, numberKey: nil))
        #expect(other == "Periksa lagi: tanggal ini dibaca untuk jenis dokumen lain.")
    }

    /// Pins the key each reason reads today, so two reasons swapping texts fails, which the test above
    /// would pass. Each row gives the key for a NIK, a SIM number and no number, off the type, then on it.
    @Test(arguments: CheckReason.allCases)
    func everyReasonReadsItsOwnKey(_ reason: CheckReason) throws {
        let expected = try #require(Self.reasonKeys[reason], "\(reason.rawValue) has no row")
        var keys: [String] = []
        for onType in [false, true] {
            for number in [FieldKey.nik, FieldKey.simNumber, nil] {
                keys.append(FormText.reasonText(reason, numberKey: number, onType: onType).key)
            }
        }
        #expect(keys == expected)
    }

    private static func everywhere(_ key: String) -> [String] { Array(repeating: key, count: 6) }

    private static let reasonKeys: [CheckReason: [String]] = [
        .mixedLayout: everywhere("review.reason.mixedLayout"),
        .impossibleDate: everywhere("review.reason.impossibleDate"),
        .disagreesWithBirthDate: [
            "review.reason.disagreesWithBirthDate.nik", "review.reason.disagreesWithBirthDate.simNumber",
            "review.reason.disagreesWithBirthDate.nik", "review.reason.disagreesWithBirthDate.nik",
            "review.reason.disagreesWithBirthDate.simNumber", "review.reason.disagreesWithBirthDate.nik",
        ],
        .sexDisagrees: [
            "review.reason.sexDisagrees.nik", "review.reason.sexDisagrees.simNumber", "review.reason.sexDisagrees.nik",
            "review.reason.sexDisagrees.nik", "review.reason.sexDisagrees.simNumber", "review.reason.sexDisagrees.nik",
        ],
        .implausibleExpiry: everywhere("review.reason.implausibleExpiry"),
        .noDateInNumber: [
            "review.reason.noDateInNumber.nik", "review.reason.noDateInNumber.simNumber",
            "review.reason.noDateInNumber.nik", "review.reason.noDateInNumber.nik",
            "review.reason.noDateInNumber.simNumber", "review.reason.noDateInNumber.nik",
        ],
        .lookalike: [
            "review.reason.lookalike", "review.reason.lookalike", "review.reason.lookalike",
            "review.reason.lookalike.type", "review.reason.lookalike.type", "review.reason.lookalike.type",
        ],
        .oddCharacters: everywhere("review.reason.oddCharacters"),
        .severalNumbers: everywhere("review.reason.severalNumbers"),
        .severalDates: everywhere("review.reason.severalDates"),
        .classUnclear: everywhere("review.reason.classUnclear"),
        .noDocumentRecognized: everywhere("review.reason.noDocumentRecognized"),
        .notFound: everywhere("review.reason.notFound"),
        .readFromAnotherLine: everywhere("review.reason.readFromAnotherLine"),
        .expiryUnconfirmed: everywhere("review.reason.expiryUnconfirmed"),
        .mayContinue: everywhere("review.reason.mayContinue"),
    ]

    /// The SIM title is built from a key with the class name as its argument, so a slip would show the key.
    @Test func theDuplicateTitleNamesTheType() {
        #expect(String(localized: FormText.duplicateTitle(.ktp)) == "Kamu sudah punya KTP dengan NIK ini.")
        #expect(String(localized: FormText.duplicateTitle(.simA)) == "Kamu sudah punya SIM A dengan nomor ini.")
        #expect(String(localized: FormText.duplicateTitle(.sim)) == "Kamu sudah punya SIM dengan nomor ini.")
    }

    /// Two reasons name the number that holds the birth date: the NIK on a KTP, the number on a SIM.
    @Test func theNIKAndNumberVariantsFollowTheDocument() {
        let ktp = String(localized: FormText.text(for: .mark(.disagreesWithBirthDate), numberKey: FieldKey.nik))
        #expect(ktp == "Periksa lagi: NIK dan tanggal lahir tidak cocok.")
        let sim = String(
            localized: FormText.text(for: .mark(.disagreesWithBirthDate), numberKey: FieldKey.simNumber))
        #expect(sim == "Periksa lagi: nomor dan tanggal lahir tidak cocok.")
        let sex = String(localized: FormText.text(for: .mark(.sexDisagrees), numberKey: FieldKey.simNumber))
        #expect(sex == "Periksa lagi: jenis kelamin tidak cocok dengan nomor SIM.")
    }

    /// On the type, a lookalike is a SIM class read with a 1 for an I.
    @Test func aLookalikeOnTheTypeSpeaksOfTheClass() {
        let type = String(localized: FormText.text(for: .mark(.lookalike), numberKey: nil, onType: true))
        #expect(type == "Periksa lagi: golongan terbaca kurang jelas.")
        let field = String(localized: FormText.text(for: .mark(.lookalike), numberKey: FieldKey.nik))
        #expect(field == "Periksa lagi: ada huruf yang terbaca mirip angka.")
    }

    @Test func severalDatesDontClaimEitherIsTheExpiry() {
        let text = String(localized: FormText.text(for: .mark(.severalDates), numberKey: nil))
        #expect(text == "Periksa lagi: beberapa tanggal terbaca, belum jelas mana tanggal habisnya.")
    }

    @Test func aMarkWithoutAReasonIsPlain() {
        #expect(String(localized: FormText.text(for: .mark(nil), numberKey: nil)) == "Periksa lagi")
    }
}
