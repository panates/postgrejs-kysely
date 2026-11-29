# Changelog

<!-- rman:documented-up-to 580eb760015ae784d1b962daf0417c60bcfd6d09 -->

## v1.2.4 (2026-11-29)

### 🐛 Bug Fixes

- run parameterless multi-statement SQL over the simple protocol (8d3f2b1)
- throw AbortedTransactionError when a COMMIT is answered with ROLLBACK (bf7af25)
- typecheck the AbortedTransactionError lookup against older kysely (ef4f775)

### 🧪 Tests

- run Kysely's own suite at v0.29.9 (15966ef)

---

## v1.2.3 (2026-11-27)

### 📚 Documentation

- point at the postgrejs notes where they now live (5c26440)
- add the security policy, code of conduct and issue templates (e0a39b8)
- move doc/ to docs/ (86da877)

### 📦 Build System

- install and publish with pnpm (0012140)

### 🤖 Continuous Integration

- guard main, declare the test job's permissions and move coverage to the release (9c803d0)

### 🧹 Chores

- sync lockfile [skip ci] (cdd4227)
- share the Claude settings and keep session notes local (7a0c720)
- bring the shared config files back to the preset templates (0223a9a)
- ignore the graphify git hooks (c443254)
- **deps:** catch the manifest ranges up with what is installed (2bd33f2)

### 💬 General Changes

- Merge pull request #9 from panates/chore/standards (d544682)

---

## v1.2.2 (2026-11-15)

### 📚 Documentation

- point the benchmark link at postgrejs's docs/ folder (36df419)

### 🧹 Chores

- sync lockfile (2d81134)
- copyFiles in run.build.vars, @panates/rman-preset 2.0.0 (4cbfcf4)
- **deps:** upgrade dependencies (1f8a1d1)
- remove auto-changelog and ncu configs (f9463c9)

---

## v1.2.1 (2026-10-06)

### 🧹 Chores

- sync lockfile (1cc575b)

### 💬 General Changes

- say that the 4MB write's clock is mostly PostgreSQL (c6ace54)
- stop billing PostgreJS for a feature pg does not have (85c175b)

---

## v1.2.0 (2026-10-05)

### ✨ Features

- measure this dialect against pg, and rewrite the README around it (219ef0c)

### 🐛 Bug Fixes

- **benchmark:** settle the machine before the first scenario is timed (0ee166e)
- **ci:** restore the type check as a script, and point CI at it (27c05a1)
- **test:** stop pinning the time value to a time zone (deb47dc)

### 📦 Build System

- adopt rman 2 and the shared preset (96d2858)
- move to rman 2.9.0 and preset 1.8.1 (f7b0857)
- move to rman 2.11.0 and preset 1.8.2 (8b5f40a)

### 🤖 Continuous Integration

- move to the shared v3 workflows (0f93919)

---

## v1.1.1 (2026-09-22)

### 📚 Documentation

- say what each default gives you, not what it guards against (7873de7)

---

## v1.1.0 (2026-09-22)

### 📚 Documentation

- keep the unspecified parameter types, and say what they cost (a160295)

### 🧹 Chores

- update PostgreJS peer and dev dependency to 3.10.0 (50d201e)

---

## v1.0.1 (2026-09-20)

### 📚 Documentation

- the suite passes outright, and the peer floor follows PostgreJS (6b1a2c7)

### 🧹 Chores

- require PostgreJS 3.7 (983fd2b)

---

## v1.0.0 (2026-09-20)

### ✨ Features

- the Kysely dialect itself - dialect, driver, connection (8fee481)
- cancelQuery and killSession, the in-flight abort strategies (f7f31d7)
- run Kysely's own dialect suite, and fix what it found (eced70f)
- pass fetchAsString through, and take the suite down to three (946728a)

### 📚 Documentation

- bring CLAUDE.md in line with the dialect that got built (21d5159)
- record where the suite's last failure goes (5ac2d0a)

### 🧪 Tests

- point the suite's two pg-specific tests at this dialect (7773191)

### 🧹 Chores

- packaging, changelog and a CI job for the dialect suite (89c06d7)
- require PostgreJS 3.6, and stop documenting 3.5 (12d405c)
- update CI to ubuntu-24.04, bump PostgreJS to 3.6.1 (f512831)

### 💬 General Changes

- Initial commit (b53971d)
