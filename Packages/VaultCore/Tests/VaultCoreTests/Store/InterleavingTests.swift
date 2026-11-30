//
//  InterleavingTests.swift
//  VaultCoreTests
//
//  Created by Inez Amanda on 13/10/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Crypto
import Foundation
import Synchronization
import Testing

@testable import VaultCore

/// VaultStore only waits on the key store. While it waits, other calls to the actor run,
/// so each wait is tested with the calls that could land in it.
@Suite("Calls that overlap", .timeLimit(.minutes(1)))
struct InterleavingTests {
    func makeStore(_ vault: TestVault, _ keyStore: GatedKeyStore) -> VaultStore {
        VaultStore(
            rootDirectory: vault.root, projectionURL: vault.projectionURL, keyStore: keyStore,
            clock: vault.clock, fileProtector: NoFileProtection())
    }

    @Test func lockWhileOpenWaitsForTheKeyLeavesTheVaultLocked() async throws {
        // The phone locks while the Face ID prompt is up.
        let vault = try TestVault()
        try await vault.makeStore().open()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let opening = Task { try await store.open() }
        try #require(await keyStore.waitForCalls())

        await store.lock()
        await keyStore.release()
        await #expect(throws: VaultError.locked) { try await value(of: opening) }
        await #expect(throws: VaultError.locked) { try await store.documents() }

        // Nothing is stuck: the next open works.
        try await store.open()
        #expect(try await store.documents().isEmpty)
    }

    @Test func lockWhileANewVaultIsCreatedKeepsTheVault() async throws {
        let vault = try TestVault()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let opening = Task { try await store.open() }
        try #require(await keyStore.waitForCalls())

        await store.lock()
        await keyStore.release()
        await #expect(throws: VaultError.locked) { try await value(of: opening) }

        // The key and vault.json were already written, so the next open finds the same vault.
        let report = try await vault.makeStore().open()
        #expect(!report.createdVault)
        #expect(await vault.keyStore.createCount == 1)
    }
    @Test func quarantineWhileOpenWaitsWritesNothingAfterwards() async throws {
        // quarantineVault waits for an open in progress, but a new open can start before it
        // resumes. Then it locks and moves the folder while that open waits for the key.
        // The test does those two steps itself, because the real call would wait at the gate.
        let vault = try TestVault()
        try await vault.makeStore().open()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let opening = Task { try await store.open() }
        try #require(await keyStore.waitForCalls())

        await store.lock()
        let moved = vault.base.appending(path: "Moved", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: vault.root, to: moved)
        await keyStore.release()
        await #expect(throws: VaultError.locked) { try await value(of: opening) }
        #expect(!FileManager.default.fileExists(atPath: vault.root.path))  // no empty Vault/pages/
    }

    @Test func deletingTheSameQuarantinedVaultTwiceSucceedsOnce() async throws {
        // A double tap on "delete": both calls wait for the key store at the same time.
        let vault = try TestVault()
        try await vault.makeStore().open()
        let oldID = try vault.header().vaultID
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let folder = try #require(try await store.quarantineVault(to: vault.quarantineURL))
        let entry = try #require(try await store.quarantinedVaults(in: vault.quarantineURL).vaults.first)

        let first = Task { try await store.deleteQuarantinedVault(entry) }
        let second = Task { try await store.deleteQuarantinedVault(entry) }
        try #require(await keyStore.waitForCalls(2))
        await keyStore.release()
        try await value(of: first)
        try await value(of: second)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(await vault.keyStore.key(for: oldID) == nil)
    }

    @Test func anOpenWaitingForTheKeyIsShared() async throws {
        let vault = try TestVault()
        try await vault.makeStore().open()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let first = Task { try await store.open() }
        try #require(await keyStore.waitForCalls())
        let openTask = try #require(await store.openTask)

        let arrived = SharedValue(false)
        let second = Task { try await store.openSignalingArrival { arrived.set(true) } }
        try #require(await waitUntil { arrived.value })
        // The second call has reached the actor, so it has joined or replaced the task by now,
        // and the first open can't end before it does.
        #expect(await store.openTask == openTask)

        await keyStore.release()
        _ = try await value(of: first)
        _ = try await value(of: second)
        #expect(await keyStore.callsStarted == 1)
    }

    @Test func anOpenThatEndedIsNotJoinedAfterALock() async throws {
        let vault = try TestVault()
        try await vault.makeStore().open()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let executor = HoldingExecutor()
        defer { executor.drain() }
        let first = Task(executorPreference: executor) { try await store.open() }
        try #require(await keyStore.waitForCalls())
        let openTask = try #require(await store.openTask)

        // The first caller can't resume while the executor holds, so the next calls land in the
        // gap between the open's end and its caller waking up. They go through `value(of:)` too:
        // if a runtime ever put the actor itself behind the held executor, they would never return.
        executor.hold()
        await keyStore.release()
        _ = try await value(of: openTask)
        _ = try await value { try await store.lockThenOpenWhenTheOpenEnds() }
        #expect(executor.heldCount == 1)
        executor.drain()
        _ = try await value(of: first)

        #expect(await keyStore.callsStarted == 2)
        await #expect(throws: Never.self) { try await store.documents() }
    }

    @Test func aRetryAfterACancelledPromptAsksAgain() async throws {
        let vault = try TestVault()
        try await vault.makeStore().open()
        await vault.keyStore.setReadFailure(.userCanceled)
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let executor = HoldingExecutor()
        defer { executor.drain() }
        let first = Task(executorPreference: executor) { try await store.open() }
        try #require(await keyStore.waitForCalls())
        let openTask = try #require(await store.openTask)

        let canceled = VaultError.vaultKeyUnavailable(status: -128)
        executor.hold()
        await keyStore.release()
        await #expect(throws: canceled) { try await value(of: openTask) }
        await #expect(throws: canceled) {
            try await value { try await store.openWhenTheOpenEnds() }
        }
        #expect(executor.heldCount == 1)
        executor.drain()
        await #expect(throws: canceled) { try await value(of: first) }

        #expect(await keyStore.callsStarted == 2)
    }

    @Test func aRetryAfterALockedOpenAsksAgain() async throws {
        let vault = try TestVault()
        try await vault.makeStore().open()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let executor = HoldingExecutor()
        defer { executor.drain() }
        let first = Task(executorPreference: executor) { try await store.open() }
        try #require(await keyStore.waitForCalls())
        let openTask = try #require(await store.openTask)

        await store.lock()
        executor.hold()
        await keyStore.release()
        await #expect(throws: VaultError.locked) { try await value(of: openTask) }
        await #expect(throws: Never.self) {
            try await value { try await store.openWhenTheOpenEnds() }
        }
        #expect(executor.heldCount == 1)
        executor.drain()
        await #expect(throws: VaultError.locked) { try await value(of: first) }

        #expect(await keyStore.callsStarted == 2)
        await #expect(throws: Never.self) { try await store.documents() }
    }

    @Test func anOpenAfterAQuarantineStartsANewVault() async throws {
        let vault = try TestVault()
        try await vault.makeStore().open()
        let keyStore = GatedKeyStore(vault.keyStore)
        let store = makeStore(vault, keyStore)
        let executor = HoldingExecutor()
        defer { executor.drain() }
        let first = Task(executorPreference: executor) { try await store.open() }
        try #require(await keyStore.waitForCalls())
        let openTask = try #require(await store.openTask)

        executor.hold()
        await keyStore.release()
        _ = try await value(of: openTask)
        let quarantineURL = vault.quarantineURL
        _ = try #require(try await value { try await store.quarantineVault(to: quarantineURL) })
        let report = try await value { try await store.openWhenTheOpenEnds() }
        #expect(executor.heldCount == 1)
        executor.drain()
        _ = try await value(of: first)

        // The old open's report would say the vault already existed.
        #expect(report.createdVault)
    }
}

/// Calls a test makes on the actor while a caller of `open()` waits to resume. In each, `open()`
/// is the first await, so nothing else runs on the actor in between.
extension VaultStore {
    func lockThenOpenWhenTheOpenEnds() async throws -> OpenReport {
        lock()
        return try await open()
    }

    func openWhenTheOpenEnds() async throws -> OpenReport {
        try await open()
    }

    /// Calls `arrive` on the actor right before `open()`, so a test knows this call has reached
    /// the store: nothing else runs on the actor until `open()` suspends.
    func openSignalingArrival(_ arrive: @Sendable () -> Void) async throws -> OpenReport {
        arrive()
        return try await open()
    }
}

/// A value one task sets and a test polls.
private final class SharedValue<Value: Sendable>: Sendable {
    private let mutex: Mutex<Value>
    init(_ value: Value) { mutex = Mutex(value) }
    var value: Value { mutex.withLock { $0 } }
    func set(_ value: Value) { mutex.withLock { $0 = value } }
}

private struct TaskTimedOut: Error {}

/// True once `condition` holds. False after 2,000 one-millisecond sleeps (a few seconds), like
/// `waitForCalls`.
private func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<2_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

/// The task's value, or its error. Awaiting `.value` ignores cancellation and the suite's time
/// limit doesn't end it, so a task that never ends would hang the run; this throws instead.
private func value<T: Sendable>(of task: Task<T, any Error>) async throws -> T {
    let outcome = SharedValue<Result<T, any Error>?>(nil)
    Task {
        do {
            let value = try await task.value
            outcome.set(.success(value))
        } catch {
            outcome.set(.failure(error))
        }
    }
    guard await waitUntil({ outcome.value != nil }), let result = outcome.value else {
        throw TaskTimedOut()
    }
    return try result.get()
}

/// Runs `operation` in a task of its own, so a call that might never return is bounded too.
private func value<T: Sendable>(
    of operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let task = Task { try await operation() }
    return try await value(of: task)
}

/// Holds every key store call at a gate until the test calls `release()`, like a Face ID
/// prompt that is still on screen. Lets a test run other calls while `open()` waits.
actor GatedKeyStore: KeyStore {
    let inner: InMemoryKeyStore
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var isReleased = false
    private(set) var callsStarted = 0

    init(_ inner: InMemoryKeyStore) { self.inner = inner }

    func release() {
        isReleased = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }

    /// True once `count` calls are waiting at the gate (or have passed it). False after 2,000
    /// one-millisecond sleeps (a few seconds), so a store that never reaches the key store fails
    /// the test instead of hanging it.
    func waitForCalls(_ count: Int = 1) async -> Bool {
        for _ in 0..<2_000 where callsStarted < count {
            try? await Task.sleep(for: .milliseconds(1))
        }
        return callsStarted >= count
    }

    private func gate() async {
        callsStarted += 1
        if !isReleased { await withCheckedContinuation { waiting.append($0) } }
    }

    func readVaultKey(for vaultID: VaultID) async throws -> SymmetricKey {
        await gate()
        return try await inner.readVaultKey(for: vaultID)
    }

    func createVaultKey(for vaultID: VaultID) async throws -> SymmetricKey {
        await gate()
        return try await inner.createVaultKey(for: vaultID)
    }

    func deleteVaultKey(for vaultID: VaultID) async throws {
        await gate()
        try await inner.deleteVaultKey(for: vaultID)
    }
}
