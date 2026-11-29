# Kysely peer range: `>=0.29.0 <0.31.0`

The dialect supports Kysely 0.29 and the 0.30 line that is in beta. The `Dialect`, `Driver` and
`DatabaseConnection` interfaces were compared between 0.29.6 and 0.30.0-beta.2 and found
byte-identical.

## What differs inside the range

Kysely 0.29.8 added `AbortedTransactionError`. 0.29.0 to 0.29.7 and 0.30.0-beta.2 do not have it.
The dialect throws it where it exists and keeps working where it does not; see
[transaction-semantics.md](transaction-semantics.md).

## How the range is held

CI tests three Kysely versions: 0.29.6, 0.29.9 and 0.30.0-beta.2, both ends of the range plus the
first stable line with `AbortedTransactionError`. The unit tests and Kysely's own dialect suite run
on each. The coverage report kept for a release comes from the 0.29.9 job, because on the other two
the code that throws the error never runs.

Kysely's suite passes outright on all three, the same count as Kysely's own `pg` dialect on each
checkout (684, 766 and 728). The README holds the current figures.
