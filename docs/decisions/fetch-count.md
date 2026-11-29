# `fetchCount`: ask for every row, out loud

Every statement asks for `MAX_FETCH_COUNT` rows (4294967295, the largest row count an Execute
message can carry) unless the config sets `fetchCount`.

## Why

Kysely's contract is a complete result. Its `QueryResult` has nowhere to report that rows were left
behind, so a truncated result would reach the caller as a short answer with nothing wrong about it.

Before PostgreJS 3.6 the default was 100 rows, and a truncated result said nothing at all. That is
the hazard the explicit limit was written against, and a live test pins it with a 1000-row result.
Since 3.6, PostgreJS fetches every row by default and flags a truncated result with `suspended`. The
dialect still passes the maximum: it is the one thing that cannot be got wrong quietly, and saying
it costs nothing.

Lowering `fetchCount` brings the hazard back: a result can come back short with no way for Kysely to
know. `streamQuery` ignores the setting and uses Kysely's `chunkSize` as the cursor's batch size.
