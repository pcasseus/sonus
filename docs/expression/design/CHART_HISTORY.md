# Chart history: approved direction

Decisions CH-01 to CH-05 in `../DECISION_REGISTER.md`. **No schema change has been made or approved.**

## Direction (approved)

- **Store cumulative standings daily**, as packed daily snapshots: one compact record per chart per day.
- **Finalized weekly reference data** is the durable record, with recorded titles.
- **Charts:** songs, albums and **artists**.
- **Existing weekly records stay intact.**
- This is not part of the first visual checkpoint.

## Under separate technical review (pending)

The following must be decided before any schema implementation:
- **permanent deletion:** what is rewritten, and from when;
- **late-arriving plays**;
- **recorded versus reconstructed** semantics and wording.

The measured comparison of storage shapes and the working design live in `_internal/expression/03_chart_history/`.
