# Benchmarks measure the query, not the fixture

A fixture that bulk-inserts into Postgres runs `ANALYZE` before its timings, as autovacuum would on a live database.
Without statistics the numbers measure the missing statistics and hide the query's real problem.
