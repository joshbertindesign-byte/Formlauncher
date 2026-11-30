# Bridge kits

Droppable folders for the PCs that feed the platform (the scan station, the ERP PC, later others). Planned in `docs/roadmap/bridge-kits.md`; **none is built yet**. Each kit will live in `ops/bridges/<name>/`, share the converter in `ops/bridges/common/`, and be built into a zip by CI.

Rules that every kit follows: no site values in scripts (everything in `config.json`), no credentials in files or in this repository, read-only on the source PC, idempotent and safe to repeat, a heartbeat on every run, works on Windows PowerShell 5.1.

`KIT-README-TEMPLATE.md` is the README every kit starts from.
