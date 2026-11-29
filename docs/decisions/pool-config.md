# Connections come from a PostgreJS `Pool`

The config's `pool` takes a PostgreJS `Pool`, or an async function that returns one. There is no
connection-string form and no way to hand over a single `Connection`.

## Why a factory

The function is called once, when the driver initialises. That is where a factory belongs when the
connection details have to be fetched first, for example from a secrets store.

## Why acquire and release, not `pool.query()`

`acquireConnection` and `releaseConnection` map onto `pool.acquire()` and `pool.release(connection)`.
The driver is not built on `pool.query()`: that call is free to pick a different connection each
time, which would scatter a transaction across connections.

## Not recorded

Why a connection string and a bare `Connection` were left out was not written down when it was
decided. Re-open it only with a reason of its own.

## Related: `onCreateConnection` runs once per physical connection

PostgreJS's pool builds a new `Connection` object on every acquire, so "the same connection" cannot
be recognised by object identity. The driver recognises it by its backend process id, and forgets the
id when the pool destroys that connection, so the hook runs again for its replacement.
