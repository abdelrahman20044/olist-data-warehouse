# Changelog

## v1.1 (2026-12-24): quality gate and reliable logging

The report numbers did not change.

- **C1:** a failed `ERROR` check now ends the run as `Failed`. Silver is checked before gold loads, so bad silver data never reaches gold or the views. New procedure: `etl.stop_on_failed_checks`.
- **C2:** removed 16 checks that could never fail, because primary keys, `UNIQUE` constraints and foreign keys already enforce them. Added 11 checks that can fail. There are now 24 checks (15 `ERROR`, 9 `WARN`).
- **C3:** `etl.run_all` allows one run at a time and marks log rows left by a cancelled run as `Failed`, so nothing stays `Running` forever.
- **C4:** documented the rule for bad values in required silver columns (`DECISIONS.md`, Q7).

## v1.0 (2026-12-24): first version

- Bronze: 6 CSV files loaded as raw text.
- Silver: typed, cleaned and deduplicated tables.
- Gold: star schema with 4 dimensions and 2 facts.
- Reports: 4 views, quality checks, `etl.run_all`, and tests for each layer.
