//
//  HoldingExecutor.swift
//  VaultCoreTests
//
//  Created by Inez Amanda on 30/11/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Dispatch
import Synchronization

/// A task executor a test can pause. A task that prefers it runs as usual until `hold()`; from
/// then on its jobs wait for `drain()`. That keeps the task from resuming, even when what it
/// awaited has ended, while the test runs other calls in that gap. Swift doesn't promise which
/// waiter of a task runs first, so without it the gap would be hit only by chance.
final class HoldingExecutor: TaskExecutor {
    private struct State {
        var isHolding = false
        var jobs: [UnownedJob] = []
    }

    private let state = Mutex(State())

    /// How many jobs are waiting for `drain()`.
    var heldCount: Int { state.withLock { $0.jobs.count } }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let runsNow = state.withLock { state in
            if state.isHolding { state.jobs.append(job) }
            return !state.isHolding
        }
        if runsNow { run(job) }
    }

    func hold() { state.withLock { $0.isHolding = true } }

    /// Stops holding and hands the held jobs to a global queue, so it never waits on them.
    /// Safe to call again, so a test can also drain in a `defer` and leave nothing held.
    func drain() {
        let jobs = state.withLock { state in
            let jobs = state.jobs
            state.jobs = []
            state.isHolding = false
            return jobs
        }
        for job in jobs { run(job) }
    }

    private func run(_ job: UnownedJob) {
        DispatchQueue.global().async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
