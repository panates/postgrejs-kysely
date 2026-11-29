# Parameter types: left to the server

Strings, numbers, booleans, bigints and nulls go out with no declared type (OID 0), so PostgreSQL
resolves each parameter from where it appears. Dates, buffers, arrays and objects keep PostgreJS's
typed binary encoding. `inferParameterTypes: false` goes back to declaring a type for everything.

## Why

PostgreJS gives every parameter a type derived from its JavaScript value, and a declared type is one
PostgreSQL will not coerce. With a string declared `varchar`, inserting into a `json` column,
`coalesce($1, 1)`, `$1 || x` and calls to overloaded functions all fail. None of that happens on
`pg`, which sends type 0. Kysely's own suite found this on its first run against the dialect.

Wrapping a value in `new BindParam(0, value)` asks PostgreJS for the same thing `pg` does: type 0 in
Parse, the value as text in Bind. A date, buffer, array or object has no text form the server could
parse out of context, so those keep their typed encoding.

## Narrowing it was tried and reverted

PostgreJS 3.9 started sending strings and dates unspecified by itself, which made the dialect's own
wrapping look redundant. Measured across seven query shapes, the only difference left was a number
with no context coming back as text, so narrowing the wrapping to `null` alone looked like a plain
improvement.

It failed three tests in Kysely's suite, all ordinary query shapes:

| Query shape | Error with the number declared `int4` |
| --- | --- |
| `coalesce(varchar_column, $1)` | COALESCE types character varying and integer cannot be matched |
| `jsonb_col->>'x' = $1` | operator does not exist: jsonb = integer |
| `set data['x'] = $1` | subscripted assignment requires jsonb, expression is double precision |

A declared `int4` is as rigid as a declared `varchar`, so the wrapping stayed.

## The cost, accepted

A parameter with neither a declared type nor a context resolves to `text`: `select $1` with a 5
answers `'5'`. Live tests pin both sides: the three shapes above that need the wrapping, and the
contextless parameter that pays for it.
