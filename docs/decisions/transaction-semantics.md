# Transaction semantics: PostgreSQL's, as Kysely's `pg` dialect has them

Three decisions keep a transaction on this dialect behaving the way it does on Kysely's `pg` dialect.

## A failed statement aborts the transaction (`rollbackOnError: false`)

PostgreJS wraps every statement inside a transaction in a savepoint of its own by default
(`rollbackOnError: true`). One failed statement then leaves the transaction usable. That is neither
PostgreSQL's behaviour nor what a Kysely user expects: on `pg`, a failed statement aborts the
transaction and nothing but a rollback is accepted after it.

The dialect passes `rollbackOnError: false` on every query, and on the multi-statement scripts too
(see [multi-statement-sql.md](multi-statement-sql.md)). The config option `rollbackOnError: true`
opts back into PostgreJS's behaviour. A live test asserts that a duplicate-key error leaves the
transaction answering "current transaction is aborted".

## Transaction and savepoint commands go through `executeQuery`

`beginTransaction`, `commitTransaction`, `rollbackTransaction` and the three savepoint methods send
SQL through the connection's own `executeQuery`. They do not call PostgreJS's `startTransaction()`,
`commit()`, `rollback()` or `savepoint(name)`.

`executeQuery` is where Kysely wraps its logging: `RuntimeDriver` patches it on each connection it
hands out. A `BEGIN` sent any other way never reaches the `log` callback, `db.on('query')`, or
anything built on that seam. Kysely's own suite asserts the exact statements a transaction runs, and
running the primitives instead failed about two dozen of those tests.

Nothing is lost by going through SQL. PostgreJS reads `inTransaction` from the server's transaction
status, not from the depth counter its primitives keep, and recognises BEGIN/COMMIT/SAVEPOINT in a
statement, so its bookkeeping stays in step. Savepoint names also stop being limited to PostgreJS's
`/^[a-zA-Z]\w+$/`: Kysely compiles the name as a quoted identifier (an `IdentifierNode`), as `pg`
does. Kysely keeps its `parseSavepointCommand` internal, so the driver builds the same two nodes
itself.

## A COMMIT answered with ROLLBACK throws `AbortedTransactionError`

When an earlier statement left the transaction aborted, PostgreSQL completes the `COMMIT` with a
`ROLLBACK` tag. Nothing was written, and the tag is the only thing that says so. Until v1.2.4 the
driver ignored it and Kysely reported the transaction as committed. MikroORM depends on the error:
its `rollback()` returns early when Kysely has already marked the transaction rolled back.

Kysely 0.29.8 added `AbortedTransactionError`, and its `pg` dialect does two things with it, which
this dialect copies:

- `executeQuery` answers a `COMMIT` or `ROLLBACK` tag with `{ rows: [{ command }] }`. That is the
  only channel a driver has to a statement's result, and the COMMIT still has to go through
  `executeQuery` for the reason above.
- `commitTransaction` throws `AbortedTransactionError` when that row says `ROLLBACK`. Kysely then
  marks the transaction aborted and releases the connection.

The class does not exist in Kysely 0.29.0 to 0.29.7 or in 0.30.0-beta.2, and both ends of the peer
range are in the CI matrix. So the driver does not import it by name, which would fail to link on
those versions. It reads it at runtime with `Reflect.get(kysely, 'AbortedTransactionError')` and
types it locally. The first version typed it from Kysely's own declarations
(`Pick<typeof kysely, 'AbortedTransactionError'>`), and that failed typecheck on every CI leg whose
Kysely lacks the export.

Where the class is missing, the COMMIT is reported as done. That is also what Kysely's `pg` dialect
does on those versions, and Kysely's transaction code there has nothing that would catch the error.

Raising the peer floor to 0.29.8 was the alternative. It would have dropped 0.30.0-beta.2 from the
range, so it was not taken.
