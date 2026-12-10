# Example evaluation: not a significant change

> **Real change**, used as the example for FedRAMP SCN-CSO-EVA.

- **Change (2026-12-03):** the drift drill changes a tag on an empty test log group instead of its retention (self-test PR #170, substrate ADR 0056).
- **Significant change?** No. It changes only how a test of the drift check is run. Nothing customers use, no data handling and no security measure changes, and the drill's role loses a permission rather than gaining one.
- **Type:** not significant. No change notice rules apply.
- **Decided by:** kernwill (Administrator), 2026-12-04.
