# Aborting a query that is still running

Kysely races a query against the caller's `AbortSignal` itself. What happens to the statement still
running on the server is the caller's choice, made with `inflightQueryAbortStrategy`. The two
strategies that act on the server each need a method from the dialect, and Kysely refuses a strategy
outright when its method is missing, rather than quietly downgrading it.

## `cancelQuery`: the protocol's own CancelRequest

`cancelQuery` calls PostgreJS's `connection.cancel()`, which opens the out-of-band connection the
protocol provides for a CancelRequest. So the `controlConnectionProvider` Kysely offers goes unused,
and nothing waits for a second pooled connection. Kysely's `pg` dialect has to run
`pg_cancel_backend()` from a dedicated client, or wait for the pool to free one. The cancelled
statement rejects with `57014`, and the connection stays usable.

## `killSession`: a session of its own, not one from the pool

`pg_terminate_backend` has to run from another session. `killSession` opens one from the pooled
connection's own `config` instead of borrowing one from the pool. Killing is the strategy for when the
query must stop at all costs, and waiting in line for a busy pool, possibly behind the very connection
being killed, would defeat it.

## Both do nothing unless a query is in flight

A cancel that arrives after its query finished is harmless. A terminate is not: the connection may
already be doing someone else's work. So both methods check for an in-flight query, and
`killSession` checks again once its own session is up, because opening it takes a moment.

## The signal is not passed down

Neither `executeQuery` nor `streamQuery` hands Kysely's signal to PostgreJS. PostgreJS cancels the
statement when its signal fires, so passing it down would silently make every abort behave like
`'cancel query'`, whatever strategy the caller chose. Kysely's `pg` dialect ignores the argument for
the same reason. A stream needs neither method: Kysely aborts it by calling the iterator's
`return()`, which closes the cursor.

## `collectSessionInfo` is not implemented

The hook exists so a dialect can find its backend process id before a query starts. PostgreJS
already knows it, and Kysely skips the hook when it is missing, which saves the `pg_backend_pid()`
round trip Kysely's `pg` dialect spends.

The live tests check the server, not only the promise: after a cancel the backend is still there with
nothing running, and after a kill it is gone and the pool has replaced it (`pg_stat_activity`).
