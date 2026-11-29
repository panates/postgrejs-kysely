# SQL holding several statements: the simple protocol, answering no rows

Parameterless SQL that holds more than one statement goes through PostgreJS's `connection.execute()`,
the simple protocol. Everything else goes through `connection.query()`, the extended protocol.

## Why

`query()` speaks the extended protocol, and PostgreSQL refuses more than one command in a Parse:
`42601 cannot insert multiple commands into a prepared statement`. MikroORM's schema generator joins
each group of DDL statements with `\n` and sends the group as one call, and `executeDump()` sends a
whole dump the same way. Before v1.2.4, `orm.schema.create()`, `update()` and `refresh()` all failed
on this dialect.

## Where the line is

The check is `compiledQuery.parameters.length === 0 && isMultiStatement(compiledQuery.sql)`.
`isMultiStatement` is exported by PostgreJS (since 3.11) and skips everything a `;` can hide inside:
strings, quoted identifiers, dollar-quoted bodies and comments.

- With parameters, the SQL stays on `query()`. The simple protocol cannot carry parameters, and the
  server's own refusal is the right answer to a script that has them.
- A single statement without parameters also stays on `query()`, with its prepared-statement cache.
  `pg` draws the line on parameters alone and sends every parameterless statement over the simple
  protocol. Asking `isMultiStatement` keeps single statements prepared.

The script runs with the same `rollbackOnError` as every other statement (false by default; see
[transaction-semantics.md](transaction-semantics.md)), so a failing statement in it aborts the
transaction it runs in.

## What it answers

A script answers `{ rows: [] }` and no `numAffectedRows`. That is what Kysely's `pg` dialect answers:
`pg` returns an array of results for a multi-statement query, Kysely reads `rows` off the array, gets
`undefined`, and answers `[]`.

The last statement's rows were the alternative, and would be more useful. They were left out because
they are a shape `pg` never gives: code written against this dialect could come to rely on it and
then break when moved to `pg`.
