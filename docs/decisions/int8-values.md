# `int8`: PostgreJS's numbers by default, `pg`'s strings on request

By default an `int8` comes back the way PostgreJS decodes it: a number inside the safe integer
range, a `BigInt` beyond it. `fetchAsString: [DataTypeOIDs.int8]` gives back `pg`'s strings instead.
The option goes straight through to PostgreJS.

## Why the default stays

The default was chosen to stay PostgreJS-native. The commits that settled it record the choice, but
not a longer argument for it.

## Why the opt-in is a passthrough

Kysely's generated types and most code ported from `pg` expect `count(*)` and `sum(...)` as strings,
and so does Kysely's own suite, whose expectations are all written against `pg`. Five of the suite's
failures on the dialect's first run were this difference, and the suite harness now runs with the
option set.

Since PostgreJS 3.6, `fetchAsString` takes any OID and has the server render those columns as text.
Passing it through means a value past 2^53 keeps every digit, instead of being rounded on its way
through a JavaScript number. Any other OID works too (`numeric`, `date`, `json`), and nothing else is
affected.
