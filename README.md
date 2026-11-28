# kysely-postgrejs

[![NPM Version][npm-image]][npm-url]
[![NPM Downloads][downloads-image]][downloads-url]
[![CI Tests][ci-test-image]][ci-test-url]
[![Test Coverage][coveralls-image]][coveralls-url]

A [Kysely](https://kysely.dev) dialect for [PostgreJS](https://github.com/panates/postgrejs). Put it
where Kysely's own `PostgresDialect` goes and everything above it stays the same - your schema
types, your queries, your migrations.

<!-- bench:intro -->

It is faster where it counts, and it allocates far less doing it. A 4 MB `bytea` comes back in 15.8
ms against 37.2 ms, on 4.1 MB a call against 51.6 MB - `pg` reads that column as hex text, twice the
size, off the JS heap where a heap figure alone cannot see it. A 100k-element `int4[]` runs 3.9x, on
2.2 MB against 22.9 MB. Ordinary queries gain less and gain it repeatably: a point read is the
faster of the two in 100 of 101 alternated pairs. All of it measured through Kysely against Kysely's
own `PostgresDialect` over `pg`, on the same server: [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md).

<!-- /bench:intro -->

And the client underneath can do things Kysely has no way to ask for.

## Install

```sh
npm install kysely-postgrejs kysely postgrejs
```

`kysely` (>=0.29 <0.31) and `postgrejs` (>=3.11 <4) are peer dependencies. Node >=22, PostgreSQL 14
or later - 16 and 18 are what CI runs.

Only the driver is PostgreJS-specific. The adapter, the introspector and the query compiler are
Kysely's own `Postgres*` implementations, so the SQL is the same either way.

## Quick start

```ts
import { Kysely } from 'kysely';
import { Pool } from 'postgrejs';
import { PostgrejsDialect } from 'kysely-postgrejs';

const db = new Kysely<Database>({
  dialect: new PostgrejsDialect({
    pool: new Pool('postgres://localhost:5432/mydb'),
  }),
});
```

That is the whole change.

## Usage

### Connecting

`pool` takes a PostgreJS `Pool`, or an async function returning one - it is called once, when the
driver initialises, which is where a factory belongs if the connection details have to be fetched
first:

```ts
new PostgrejsDialect({ pool: new Pool('postgres://…') });
new PostgrejsDialect({ pool: async () => new Pool(await secrets()) });
```

`db.destroy()` closes the pool. The pool you passed in is still yours to `acquire()` from directly.

### Queries

Everything the query builder does works as it does on any PostgreSQL dialect. A transaction holds
one connection for the whole block and gives it back however it ends, and `trx.savepoint()` is a
savepoint:

```ts
await db.transaction().execute(async trx => {
  await trx.insertInto('person').values({ name: 'ada' }).execute();
});
```

Every one of those statements goes out through `executeQuery`, which is the seam Kysely wraps its
logging around - so `log` and `db.on('query')` see the `BEGIN`, the `SAVEPOINT` and the `COMMIT`,
not only the queries between them.

SQL that holds several statements and no parameters, such as a schema dump or the DDL MikroORM's
schema generator sends in one call, goes over PostgreSQL's simple protocol, the only one that
accepts more than one command. It answers with no rows, as the `pg` dialect does. A single
statement, or one with parameters, stays on the extended protocol and its prepared-statement cache.

When a statement inside a transaction fails and the error is caught, PostgreSQL answers the `COMMIT`
with `ROLLBACK` and writes nothing. On Kysely 0.29.8 and later that rejects with Kysely's
`AbortedTransactionError`, as on the `pg` dialect. Older versions have no such error, and there the
commit is reported as done, which is also what `pg` does on them.

### Streaming

Streaming goes through a server-side cursor, with Kysely's chunk size as the cursor's batch size:

```ts
for await (const person of db.selectFrom('person').selectAll().stream(100)) {
  // one round trip per 100 rows; the cursor closes when the loop ends,
  // whether it runs out, breaks, or throws
}
```

### Aborting a query

Pass a signal, and pick what should happen to the statement already running on the server:

```ts
const controller = new AbortController();

await db.selectFrom('person').selectAll().execute({
  signal: controller.signal,
  inflightQueryAbortStrategy: 'cancel query', // or 'kill session'
});
```

Both strategies are supported, and neither queues behind the pool:

- **`'cancel query'`** sends a CancelRequest, which the protocol carries on a connection of its own.
  The statement rejects with PostgreSQL's `57014` and the connection stays usable. Kysely's `pg`
  dialect has to run `pg_cancel_backend()` from a second connection instead - either a dedicated
  client or, failing that, one it waits for the pool to free.
- **`'kill session'`** runs `pg_terminate_backend()` from a session opened for the occasion. The
  query, its transaction and its locks go with the backend; the pool notices the closed connection
  and replaces it.

The default, `'ignore query'`, stops waiting and leaves the statement running - no dialect support
is involved.

### Options

| Option                | Default          | What it does                                                                                  |
| --------------------- | ---------------- | --------------------------------------------------------------------------------------------- |
| `pool`                | (required)       | A PostgreJS `Pool`, or a function returning one.                                                |
| `fetchAsString`       | -                | OIDs to hand back as the server's own text. `[DataTypeOIDs.int8]` is how to get `pg`'s bigints. |
| `fetchCount`          | `4294967295`     | How many rows a statement may return before the portal suspends. See below.                     |
| `inferParameterTypes` | `true`           | Whether parameters go to the server untyped, for PostgreSQL to resolve from context.            |
| `prepare`             | connection's own | Whether statements are cached as server-side prepared statements. `false` for PgBouncer.        |
| `rollbackOnError`     | `false`          | Whether a failed statement leaves the rest of the transaction usable. See below.                |
| `typeMap`             | `GlobalTypeMap`  | A custom `DataTypeMap`, to override how individual PostgreSQL types are decoded.                |
| `onCreateConnection`  | -                | Called once per physical connection, before it is first handed to Kysely.                       |
| `onReserveConnection` | -                | Called every time a connection is acquired from the pool.                                       |

#### Complete results by default

`fetchCount` is set to the protocol maximum, so every row a statement produces comes back in one
result and a row count is a row count. Lower it when you want a statement to stop early and you know
what a short result means for your queries. Streaming is unaffected: `streamQuery` works from
Kysely's `chunkSize`, which becomes the cursor's batch size.

#### PostgreSQL's own transaction semantics

Inside a transaction a failed statement aborts the transaction, the way PostgreSQL and `pg` behave,
so code written against either keeps working unchanged. PostgreJS can instead wrap each statement in
a savepoint of its own and leave the transaction usable afterwards: `rollbackOnError: true` opts
into that.

#### Getting `pg`'s bigints

PostgreJS decodes `int8` as a number inside the safe integer range and a `BigInt` beyond it, where
`pg` hands back a string - which is what Kysely's generated types and most code ported from `pg`
expect, `count(*)` and `sum(...)` above all. One line asks for the same thing:

```ts
import { DataTypeOIDs } from 'postgrejs';

new PostgrejsDialect({ pool, fetchAsString: [DataTypeOIDs.int8] });
```

The server renders those columns as text and the dialect hands them over untouched, so a value past
2^53 keeps every digit. Any OID works - `numeric`, `date`, `json` - and nothing else is affected.

### Reaching the client underneath

COPY, LISTEN/NOTIFY, large objects, logical replication and pipelining are all a method call away:
the two hooks hand you the PostgreJS connection, with its full API intact.

```ts
new PostgrejsDialect({
  pool,
  onCreateConnection: async connection => {
    const postgrejs = (connection as PostgrejsConnection).connection;
    await postgrejs.query(`set application_name = 'reports'`);
  },
});
```

## Why

It is a drop-in swap for Kysely's own `PostgresDialect`: the same `new Kysely({ dialect })` call,
the same schema types, the same queries, the same migrations. What you get for it:

<!-- bench:payload -->

- **Faster where the payload is large** - 2.4x on a 4 MB `bytea` and 3.9x on a 100k-element
  `int4[]`, on a fraction of the memory, because the values arrive in PostgreSQL's binary format
  rather than as text to be parsed.

<!-- /bench:payload -->

- **Slightly faster on ordinary round trips**, repeatably - statements are prepared and reused
  without anyone asking for it.
- **A client that can do what Kysely has no way to ask for** - cursors, `COPY`, `LISTEN`/`NOTIFY`,
  large objects, logical replication and pipelining, on the same pool your queries use.
- **Checked against Kysely's own dialect suite** - every test, no skips, with Kysely's `pg` dialect
  run over the same checkout as the control.

<!-- bench:headline -->

| Scenario                                                                                               | node-postgres<br>allocated per call | postgrejs<br>allocated per call  |                       |
| ------------------------------------------------------------------------------------------------------ | ----------------------------------- | -------------------------------- | --------------------- |
| point read - 1 row of 9 columns                                                                        | 0.288 ms<br>**26 KB**/call          | **0.251 ms**<br>28 KB/call       | **1.15x**<br>+8%      |
| point read through the builder - the same row, selected with selectFrom().where() instead of a sql tag | 0.288 ms<br>**28 KB**/call          | **0.252 ms**<br>30 KB/call       | **1.15x**<br>+8%      |
| page of 200 - 200 rows of 9 columns, mixed types                                                       | 0.656 ms<br>471 KB/call             | **0.531 ms**<br>**339 KB**/call  | **1.24x**<br>**-28%** |
| concurrent reads - 20 reads at once of 1 row each, pool of 10                                          | 1.164 ms<br>**420 KB**/call         | **1.054 ms**<br>464 KB/call      | **1.10x**<br>+11%     |
| int4[] of 100k, full width - 1 row holding 1 array of 100 000 values that use the whole type           | 21.859 ms<br>22.9 MB/call           | **5.545 ms**<br>**2.2 MB**/call  | **3.94x**<br>**-90%** |
| float8 of 5k rows, full width - 5000 rows of 1 value, eight bytes against seventeen significant digits | 1.194 ms<br>1.4 MB/call             | **0.822 ms**<br>**1.2 MB**/call  | **1.45x**<br>**-13%** |
| float8[] of 5k in one row - 1 row holding 1 array of the same 5000 values                              | 2.240 ms<br>2.8 MB/call             | **0.612 ms**<br>**226 KB**/call  | **3.66x**<br>**-92%** |
| uuid of 5k rows - 5000 rows of 1 value, sixteen bytes against thirty-six characters                    | 1.294 ms<br>1.5 MB/call             | **0.950 ms**<br>1.5 MB/call      | **1.36x**<br>level    |
| box of 5k rows - 5000 rows of 1 value, four float8s against coordinates that use them                  | 2.161 ms<br>1.9 MB/call             | **1.219 ms**<br>**1.9 MB**/call  | **1.77x**<br>**-2%**  |
| bytea of 4MB - 1 row holding 1 value of 4 MB                                                           | 37.207 ms<br>51.6 MB/call           | **15.819 ms**<br>**4.1 MB**/call | **2.35x**<br>**-92%** |
| insert one row - 1 row, six parameters                                                                 | 0.314 ms<br>**22 KB**/call          | **0.273 ms**<br>27 KB/call       | **1.15x**<br>+22%     |
| insert 500 rows - 500 rows in 1 statement, 2500 parameters that fill their types                       | 4.398 ms<br>**1.3 MB**/call         | 4.309 ms<br>1.4 MB/call          | level<br>+7%          |
| insert a 4MB bytea - 1 row holding 1 value of 4 MB - the clock is mostly the server                    | 17.322 ms<br>**2.6 MB**/call        | **15.038 ms**<br>2.7 MB/call     | **1.15x**<br>+3%      |
| insert a 100k int4[] - 1 row holding 1 array of 100 000 values, text on both sides                     | 17.951 ms<br>27.2 MB/call           | **12.847 ms**<br>**993 KB**/call | **1.40x**<br>**-96%** |
| twenty inserts in a transaction - 20 rows, one statement each, inside one transaction                  | 5.610 ms<br>**276 KB**/call         | **4.901 ms**<br>362 KB/call      | **1.14x**<br>+31%     |

`kysely` 0.29.6, `postgrejs` 3.13.0, `pg` 8.23.1, PostgreSQL on loopback, Node 24.15.0. Medians; how
that was measured and how much each row can bear are in [How the numbers were
measured](#how-the-numbers-were-measured).

<!-- /bench:headline -->

**The gain follows the payload, not the query.** An ordinary read or write gains a little and gains
it consistently; a column that carries bulk - an array, a `bytea`, anything large in a single row -
gains twice over, in time and in memory. A schema of text, integers and timestamps will see the top
of that table and not the bottom.

## How the numbers were measured

Both drivers run in one process and alternate inside every pair, with the order swapped each time,
so neither gets a warmer machine than the other. Each figure above is a median of 101 pairs, or 61
and 41 for the heavier workloads.

The medians alone would not be worth much: this is a shared machine, and the absolute figures drift.
What does not drift is _which_ of the two won each pair, so that is counted separately:

<!-- bench:signtest -->

| Scenario                        | pairs | postgrejs faster in | odds of that by luck |
| ------------------------------- | ----- | ------------------- | -------------------- |
| point read                      | 101   | 100                 | < 1 in 10^28         |
| point read through the builder  | 101   | 100                 | < 1 in 10^28         |
| page of 200                     | 101   | 93                  | < 1 in 10^18         |
| concurrent reads                | 61    | 41                  | p = 0.010            |
| int4[] of 100k, full width      | 41    | 41                  | < 1 in 10^12         |
| float8 of 5k rows, full width   | 61    | 61                  | < 1 in 10^18         |
| float8[] of 5k in one row       | 61    | 61                  | < 1 in 10^18         |
| uuid of 5k rows                 | 61    | 57                  | < 1 in 10^12         |
| box of 5k rows                  | 61    | 61                  | < 1 in 10^18         |
| bytea of 4MB                    | 41    | 41                  | < 1 in 10^12         |
| insert one row                  | 101   | 98                  | < 1 in 10^24         |
| insert 500 rows                 | 61    | 38                  | not distinguishable  |
| insert a 4MB bytea              | 41    | 40                  | < 1 in 10^10         |
| insert a 100k int4[]            | 41    | 41                  | < 1 in 10^12         |
| twenty inserts in a transaction | 61    | 59                  | < 1 in 10^14         |

<!-- /bench:signtest -->

That is a sign test - only which driver won counts, and by how much is thrown away, which is exactly
what makes it survive a noisy machine. Two drivers of equal speed would split the pairs evenly, so
the last column is the probability of seeing a split that lopsided from a fair coin. It says which
differences are real; it says nothing about their size, which is what the ratio column is for. A
split a coin would produce is printed as level rather than rounded into a win.

<!-- bench:binary -->

Result columns arrive in PostgreSQL's binary format and are decoded per type, where `pg` asks for
text and parses it. On bulk that is the whole difference: a 100k-element `int4[]` costs 5.5 ms and
2.2 MB here against 21.9 ms and 22.9 MB, because the text path has to materialise the array literal
as one string before it can parse it.

<!-- /bench:binary -->

<!-- bench:prepared -->

PostgreJS names and caches a statement per connection - 64 by default, least-recently-used closed -
so each distinct SQL string is parsed and planned once rather than on every call. `pg` prepares only
a query it was given a name for, and Kysely does not give it one, so the same statement is parsed
again on every call there. That is what the point read's 100 pairs of 101 is made of.

<!-- /bench:prepared -->

<!-- bench:builder -->

The query builder itself costs 1.7 KB a call over a `sql` tag here and 1.6 KB on `pg`, and nothing
that separates from drift on the clock - Kysely's own compiler runs on both sides, so it is the same
work paid once per driver rather than a difference between them. The same read is 1.15x through the
tag and 1.15x through the builder.

<!-- /bench:builder -->

Memory is measured in a child process per driver, because it cannot be measured in a shared one: the
baseline would be taken with both clients already up, so what a client allocates once and keeps
would sit under the window rather than in it. The figure is `heapUsed + external`, since a `bytea`
arrives as a `Buffer` and lives outside the JS heap entirely.

Run it yourself with `pnpm run bench`; [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) has the held-memory
and high-water figures, the wire counts, and the rest of the method.

## Tested against Kysely's own suite

Kysely holds its dialects to a suite of several hundred tests. `scripts/run-kysely-suite.sh` checks
Kysely out at a known version, points its `postgres` variant at this dialect instead of the built-in
`pg` one, and runs all of it:

```sh
scripts/run-kysely-suite.sh
```

Against Kysely v0.29.6: **684 passing, nothing failing** - the same score Kysely's own `pg` dialect
gets on that checkout, measured the same way on the same machine, with no test skipped by the patch.
Against v0.30.0-beta.2, the other end of the peer range: **728 passing, nothing failing**, and again
the same for `pg`. Against v0.29.9, the first stable line with `AbortedTransactionError` and its
tests: **766 passing, nothing failing**, the same as `pg`. At every tag one performance test is
pending for both dialects, because Kysely's own source skips it.

Some of those tests name the `pg` driver itself: a few assert an error is an instance of `pg`'s
`DatabaseError`, and one stubs `PostgresDriver.prototype` and expects the stub to be called. The
patch points them at this dialect's equivalents, so they exercise the same behaviour here that they
exercise for `pg`.

The suite also runs with `fetchAsString: [DataTypeOIDs.int8]`, since every expectation in it is
written against `pg`'s string bigints.

A weekly CI job re-runs all three and fails if any count moves in either direction.

The suite is also what settled two design decisions. Transaction and savepoint commands go through
`connection.executeQuery`, the seam Kysely wraps its logging around, so `log` and `db.on('query')`
see every `BEGIN`, `SAVEPOINT` and `COMMIT` - two dozen tests assert the exact statements a
transaction runs. And parameter types are left to the server, which is what keeps a parameter usable
in every context PostgreSQL can infer a type from.

## What changes when you switch

Everything above the driver is Kysely's own code, so the SQL, the types and the query builder are
unchanged. What differs is what the client underneath makes of a value on its way back, and
[`test/B-live/value-shapes.spec.ts`](test/B-live/value-shapes.spec.ts) runs every row of this
section through both dialects so the table is a test rather than a note.

### Values

`pg` hands most of the less common types back as the server's own text. PostgreJS decodes them:

| case                                   | Kysely + `pg`           | kysely-postgrejs                |
| -------------------------------------- | ----------------------- | ------------------------------- |
| `int8`, so `count` and `sum`           | `"2"`                   | `2`, and a `BigInt` past 2^53   |
| `numeric`                              | `"12.34"`               | `12.34`                         |
| `money`                                | `"$12.34"`              | `12.34`                         |
| `time`                                 | `"10:20:30"`            | a `Date`                        |
| `int4range` and the rest of the family | `"[1,5)"`               | a `Range`                       |
| `point`, `circle`                      | plain objects           | `Point`, `Circle` - same fields |
| `box`, `line`, `lseg`, `path`, `polygon` | the text literal      | their own classes               |

Everywhere else the two agree, which is the stronger half of the table: `text`, `boolean`,
`float8`, `date`, `timestamptz`, `json`, `jsonb`, `uuid`, `bytea`, arrays, `inet` and `bit` all
arrive identically.

`int8` is the one worth deciding about rather than discovering, since `count(*)` is in everyone's
code: `fetchAsString: [DataTypeOIDs.int8]` gives you `pg`'s strings back, and the test asserts that
the two then match exactly.

### Parameters take their type from where they appear

Strings, numbers, booleans, bigints and nulls go to the server untyped, exactly as `pg` sends them,
so PostgreSQL resolves each one from the position it appears in. The same value is a `varchar` next
to a `varchar` column, a `jsonb` next to a `jsonb` one, and an `int4` in arithmetic - which is what
keeps `coalesce`, `json` and `jsonb` operators, string concatenation, overloaded functions and
subscripted assignment working with a plain JavaScript argument:

```ts
await sql`select coalesce(nickname, ${'anonymous'}) from person`.execute(db);
```

Dates, buffers, arrays and objects keep PostgreJS's typed binary encoders, which is what makes them
compact on the wire.

A parameter standing on its own has nothing to resolve against, and PostgreSQL settles on `text`
there:

```ts
await sql`select ${5} as v`.execute(db); // '5'
await sql`select ${5} + 1 as v`.execute(db); // 6 - the context decides
```

`inferParameterTypes: false` declares each type from the JavaScript value instead.

### Errors

Errors are PostgreJS's `DatabaseError`, not `pg`'s. The PostgreSQL `code` (`23505`, `42P01`) is the
same and is what to match on; `instanceof` against `pg`'s class is not.

## Use from a MikroORM driver

MikroORM's SQL layer runs on Kysely, so a custom driver only has to hand this dialect over:

```ts
import { PostgrejsDialect } from 'kysely-postgrejs';

class PostgrejsSqlConnection extends AbstractSqlConnection {
  createKyselyDialect() {
    // `pool` being whichever PostgreJS pool the driver manages
    return new PostgrejsDialect({ pool });
  }
}
```

Nothing the dialect needs is behind a deep import: `PostgrejsDialect`, `PostgrejsDriver`,
`PostgrejsConnection` and the config types are all exported from the package root.

## Development

The unit tests need nothing; the live ones need a PostgreSQL at `127.0.0.1:5432`
(`postgres`/`postgres`, database `postgres`), which `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD` and
`PGDATABASE` override.

```sh
pnpm test          # unit + live tests
pnpm run citest    # the same, with coverage
pnpm run typecheck # type check without emitting
rman lint         # eslint, with the organization's flags
rman check        # circular dependencies
rman build        # compile into build/, ready to publish

scripts/run-kysely-suite.sh   # Kysely's own suite, on its own database
pnpm run bench                 # the benchmark, against pg through Kysely
pnpm run bench:report          # render the last run into the docs
```

The tests come in two kinds, and the split is deliberate:

- `test/A-common` - against the fakes in `test/_support/fakes.ts`, no server. What SQL the dialect
  sends, in what order, with which options: a fake connection records every call and can hold a
  query open, which is how the abort handlers are tested without a server.
- `test/B-live` - against a real server, including the truncation regression and both abort
  strategies, asserted against `pg_stat_activity` rather than just the promise.

## License

BSD-3-Clause

[npm-image]: https://img.shields.io/npm/v/kysely-postgrejs
[npm-url]: https://npmjs.org/package/kysely-postgrejs
[downloads-image]: https://img.shields.io/npm/dm/kysely-postgrejs.svg
[downloads-url]: https://npmjs.org/package/kysely-postgrejs
[ci-test-image]: https://github.com/panates/postgrejs-kysely/actions/workflows/test.yml/badge.svg
[ci-test-url]: https://github.com/panates/postgrejs-kysely/actions/workflows/test.yml
[coveralls-image]: https://img.shields.io/coveralls/panates/postgrejs-kysely/dev.svg
[coveralls-url]: https://coveralls.io/r/panates/postgrejs-kysely
