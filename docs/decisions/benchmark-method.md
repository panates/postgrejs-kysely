# How the benchmarks measure

`benchmark/` compares this dialect with Kysely's own `PostgresDialect` over `pg`, through Kysely on
both sides, so the SQL is identical and only the driver differs. Four rules shape the harness, and
each one is a mistake that was already paid for.

## Memory is three questions, not one

What a client holds between calls, what it allocates per call, and its high-water mark under load.
The two clients rank differently on each, so one number would hide the answer to the other two.

A per-call peak is not reported because it cannot be measured. It was tried and failed three
separate ways; the account is in the header of `benchmark/heap-worker.mjs`. What is reported instead
is the total allocated over a batch of calls.

## `heapUsed + external`, never `heapUsed` alone

A `bytea` arrives as a `Buffer`, and its bytes live outside the JavaScript heap. `heapUsed` alone
would leave them out. `--trace-gc` sees only the JavaScript heap, so its figure is stored as a
cross-check and never printed.

## One child process per client

Memory is measured with one client per process. In a shared process the baseline is taken after
both clients are up, so what a client allocates once and keeps sits under the baseline instead of in
the measurement.

## Every scenario binds a parameter and reads stored values

Without a parameter, `pg` uses the simple protocol, and the run would compare two protocols instead
of two drivers. Generated values add a server-side cost that both clients pay, which pushes the ratio
towards 1, so the scenarios read rows that are already stored.

## Running a measurement

Nothing else runs on the machine during a measurement. A difference over five repetitions is not
called a regression. Both have cost a re-measurement in a sibling repository. When two versions are
compared, they alternate inside one run and the medians are taken: sequential blocks on a loaded
machine produce differences that are only ordering artifacts.
