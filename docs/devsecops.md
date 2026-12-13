# DevSecOps pipeline

This document explains which security tools run in CI, why each one was chosen, what makes a job fail, and which OWASP MASVS controls each tool provides evidence for. It is written as tools land, one section per tool.

## Principles

**One place to read the results: GitHub code scanning.** Every tool writes SARIF, the SARIF is uploaded under its own category, and alerts appear in the Security tab and on pull requests. SonarQube Cloud was rejected: on the free plan a project bound to a public repository is public too, so the findings would be world readable. Code scanning alerts require write access to the repository.

**Findings never reach the public log.** The repository is public, so are its Actions logs and artifacts. Every tool writes its results to a file, never to stdout, and no SARIF file is uploaded as a workflow artifact. Pull request annotations remain visible to anyone, so findings are fixed in the pull request before merge.

**No tool can fail silently.** Code scanning compares each upload with the previous one in the same category and closes every alert that is missing. An empty SARIF from a crashed tool would therefore close all its alerts as fixed. Every job checks that its tool ran and actually analysed something, and `.github/scripts/sarif-gate.sh` refuses a missing, empty or malformed SARIF before upload.

**Findings do not fail the job.** Tools that exit non-zero on findings are run so that only a crash fails the job (exit code 0 or 1 is accepted, anything else fails). Blocking a merge is the job of the `protect-main` ruleset on `main`, which:

- requires the `go`, `dart` and `flutter` checks of `build-and-test.yml` to pass;
- refuses a pull request that adds a code scanning alert of security severity high or higher, from CodeQL, gosec, govulncheck, Staticcheck, Semgrep OSS, osv-scanner, actionlint or shellcheck;
- refuses force pushes to `main` and its deletion.

**Everything is pinned.** Actions are pinned to commit SHAs, tool versions are pinned in the workflow `env`, and the shellcheck binary is verified against a SHA-256 checksum. Checkouts use `persist-credentials: false`, so the job token is not left in `.git/config` for the tools to read.

**The threat model is stated honestly.** The code is public, so anyone can run the same tools and reproduce the findings. Keeping alerts private avoids publishing a sorted list with our triage notes; it does not make weaknesses secret. Fixing quickly is the protection.

## Secrets

A secret pushed to a public repository is burned: removing the commit afterwards does not take it back. Two layers look for secrets: GitHub refuses known tokens at push time, and gitleaks scans the whole history in CI for what GitHub does not recognise.

### GitHub secret scanning and push protection

- **Checks:** every push against GitHub's provider patterns: tokens and keys issued by GitHub, cloud providers and other services. Push protection refuses the push itself, so the secret never reaches the repository; secret scanning reports what got through.
- **Runs:** on GitHub's side, on every push to every branch. Nothing in the workflows. Both are on by default for a public repository (#99).
- **Fails when:** a push carries a detected provider secret. Bypassing the block requires an explicit reason, recorded by GitHub.
- **Evidence:** in #99 a well formed but worthless GitHub token was refused at push, and a review of the whole history found nothing.
- **Limits:** provider patterns only. A private key is a non provider pattern, which the free tier cannot enable: in #99 a P-256 private key in PEM was neither blocked nor reported, and private keys are exactly the kind of secret this project handles. `.gitignore` and gitleaks are the defences for them.
- **Alternatives:** GitHub Secret Protection, a paid product, adds non provider patterns. A gitleaks pre-commit hook would stop a key before it is pushed, but depends on every developer installing it.
- **MASVS:** CRYPTO-2, partly: no key material committed to the code base.

### gitleaks: secrets in the whole history

- **Checks:** every commit of every branch with the default gitleaks rules, private keys included, which covers the gap of the free secret scanning.
- **Runs:** job `gitleaks` of `code-scanning.yaml`, on every pull request and every full scan, with no path filter, over the full history (`fetch-depth: 0`). `--redact` keeps each secret out of the public log and out of the SARIF, uploaded under the category `gitleaks`.
- **Job fails when:** the download does not match its pinned SHA-256, gitleaks crashes, or its SARIF is invalid. A finding does not fail the job (`--exit-code 0`), like every other scanner.
- **Limits:** gitleaks is not part of the `protect-main` code scanning rule, so an alert does not block a merge. It also runs after the push: a secret it finds is already public and must be rotated, not only deleted. Alerts are triaged in #51.
- **Alternatives:** trufflehog checks whether a found credential is live against the provider, which matters little for keys this project generates itself. The gitleaks GitHub Action needs a licence for organisations; the binary is installed and pinned instead, like shellcheck.
- **MASVS:** CRYPTO-2, partly.

## Code scanning (`.github/workflows/code-scanning.yaml`)

**Triggers:** every pull request, every push to `main`, weekly on Monday at 06:17 UTC (vulnerabilities are published against dependencies that did not change), and manually. A push to `main`, the schedule and a manual run are full scans: every job runs.

On a pull request, a first `changes` job runs only the scanners of the areas the pull request touches: the Go tools for `registry-server/`, semgrep for `client/`, `app/` and its rules, osv-scanner for a lockfile, `go.mod` or `go.sum`, CodeQL for `app/ios/`, `app/macos/` and the app pubspec, shellcheck for `tools/`. A change under `.github/workflows/` or `.github/scripts/` runs every job, and so do a push to `main`, the schedule and a manual run, so the alerts of `main` always come from a full scan. If `changes` fails, every job runs: a filter that breaks must not skip a check. A scanner that does not run uploads an empty result from the `skipped-scans` job, so the code scanning merge rule still hears from every tool. `build-and-test.yml` filters its `go`, `dart` and `flutter` jobs the same way; a job skipped by its own condition still counts as a passed required check.

**Shared scripts:**
- `empty-sarif.sh` writes a SARIF log with no result for a named tool, uploaded in place of a scanner a pull request does not concern.
- `changed-areas.sh` turns the list of paths a pull request changes into one `true` or `false` per area, for both workflows, so their rules cannot drift apart.
- `sarif-from-json.sh` converts the JSON output of actionlint and shellcheck, which write no SARIF, into SARIF 2.1.0. It fails if the input is not JSON.
- `sarif-prefix.sh` prefixes the paths of gosec, govulncheck and staticcheck with `registry-server/`, the directory they run in. Without it an alert reads `main.go`, code scanning cannot match it to a changed file, and the merge rule never counts it as new.
- `sarif-gate.sh` validates every SARIF before upload, then gives each rule without one a `security-severity` score (from the tool's HIGH/MEDIUM/LOW tags, otherwise from its level), so that the merge rule on `main` ranks every tool's alerts on the same scale. Known limitation: it currently tags lint findings as security too.

### gosec: Go security patterns

- **Runs:** job `gosec`, on a pull request that touches `registry-server/`, and on every full scan.
- **Checks:** the registry server for security anti-patterns: hardcoded credentials, weak cryptography, insecure TLS settings, injection, unsafe file paths, integer overflow on conversions.
- **Job fails when:** gosec could not load a package, read no Go file, or produced an invalid SARIF.
- **Alternatives:** Semgrep's Go rules overlap but are less complete for Go; CodeQL for Go is heavier for a small, standard-library-only server.
- **MASVS:** none, server side. Feeds the registry boundary of the STRIDE dossier.

### govulncheck: known vulnerabilities in Go code and the standard library

- **Runs:** job `govulncheck`, on a pull request that touches `registry-server/`, and on every full scan.
- **Checks:** the registry server against the Go vulnerability database, reporting a vulnerability only if the code can reach the vulnerable function. Covers the Go standard library, which is the server's only dependency.
- **Job fails when:** it does not produce a valid SARIF.
- **Alternatives:** osv-scanner also reads `go.sum` but without reachability analysis, so with more noise. Both run: govulncheck for precision, osv-scanner for one view across ecosystems.
- **MASVS:** none, server side.

### staticcheck: Go correctness

- **Runs:** job `staticcheck`, on a pull request that touches `registry-server/`, and on every full scan.
- **Checks:** bugs and bad practice beyond `go vet`: ignored results, conditions always true, deprecated APIs, dead code.
- **Job fails when:** it crashes or reports a package it could not compile.
- **Alternatives:** golangci-lint bundles many linters, staticcheck included, at the cost of more configuration.
- **MASVS:** none, code quality of the server.

### Semgrep: Dart crypto layer

- **Runs:** job `semgrep`, on a pull request that touches `client/`, `app/` or `.github/semgrep/`, and on every full scan.
- **Checks:** `client/lib` and `app/lib` against hand-written rules in `.github/semgrep/dart-crypto.yaml`, which enforce the conventions of the crypto layer (`client/lib/src/crypto.dart`, `codec.dart`): no weak random, digest or cipher mode; AES-GCM built only in `crypto.dart`, where the fixed nonce rule holds; signature results never discarded; public keys decoded only through `decodePublicKey`; constant-time comparison of secret bytes; no key material in logs; decryption failures never swallowed.
- **Rules are tested:** `.github/semgrep/dart-crypto.dart` holds a `ruleid` and an `ok` case per rule, checked by `semgrep --test` before the scan.
- **Job fails when:** a rule test fails, Semgrep cannot parse a file, or one of `crypto.dart`, `identity.dart`, `address_blob.dart` was not scanned.
- **Alternatives:** CodeQL does not support Dart. No mature Dart security analyser exists.
- **Limits:** Dart support in Semgrep is experimental, and Semgrep CE matches code patterns within a file, without data flow across functions. A discarded `verifyMessage` result is caught; a stored result that is never checked is not. **Dart coverage is exactly these rules.** Behaviour such as "a forged message is never stored" is proven by tests, not by this scan.
- **MASVS:** CRYPTO-1 (eight rules), STORAGE-2 (key material in logs).

### osv-scanner: known vulnerabilities in every dependency

- **Runs:** job `osv-scanner`, on a pull request that changes a `pubspec.lock`, `go.mod`, `go.sum` or `Package.resolved`, and on every full scan.
- **Checks:** `client/pubspec.lock`, `app/pubspec.lock`, `registry-server/go.sum` when the server has dependencies, and any `Package.resolved`, against the OSV database. Lockfiles give exact versions, transitive ones included.
- **Job fails when:** a Dart lockfile is missing, the Go module and `go.sum` disagree, or the tool crashes.
- **Alternatives:** Dependabot alerts cover similar data but report outside code scanning; Snyk requires an account and sends the dependency graph to a third party.
- **MASVS:** CODE-3 for the app's Dart and Swift dependencies. Also the basis of the SBOM (#53).

### actionlint: GitHub Actions workflows

- **Runs:** job `actionlint`, on a pull request that touches `.github/workflows/` or `.github/scripts/`, and on every full scan.
- **Checks:** `.github/workflows/*` for syntax and schema errors, invalid expressions, and script injection from untrusted event data. Runs shellcheck over every `run:` block.
- **Job fails when:** no workflow is found or the tool crashes.
- **Alternatives:** zizmor focuses on Actions security (permissions, injection, pinning) and could complement it.
- **MASVS:** none, CI/CD security.

### shellcheck: shell scripts

- **Runs:** job `shellcheck`, on a pull request that touches `.github/workflows/`, `.github/scripts/` or `tools/`, and on every full scan.
- **Checks:** every script in `.github/scripts` and `tools`, found by extension or shebang, for quoting errors, wrong tests and unhandled failures. These scripts decide whether CI passes, so a bug in them can hide findings.
- **Job fails when:** no script is found or the tool crashes.
- **Alternatives:** none comparable.
- **MASVS:** none, CI/CD security.

### CodeQL: Swift enclave plugin

- **Runs:** job `codeql-swift` on a macOS runner, on a pull request that touches `app/ios/`, `app/macos/` or the app's `pubspec.yaml` or `pubspec.lock`, and on every full scan, once `swift-sources` has found Swift beyond the Flutter template.
- **Checks:** the Swift code with the `security-extended` queries, including taint tracking from untrusted input to sensitive operations.
- **When it runs:** only when Swift beyond the Flutter template exists (the enclave plugin of #31). A cheap Linux job decides, so the macOS runner is not started for nothing. CodeQL observes a build, so the job builds the iOS app, where the enclave plugin lives; the macOS app holds only template Swift and is not built. Flutter only writes the Xcode configuration (`flutter build ios --debug --no-codesign --config-only`) and `xcodebuild` compiles, unsigned: on the arm64 runner Flutter starts `xcodebuild` through `/usr/bin/arch`, a SIP-protected binary that strips the CodeQL tracer, so a plain `flutter build` compiles Swift that CodeQL never sees.
- **Job fails when:** the build fails or CodeQL writes no SARIF.
- **Alternatives:** Semgrep's Swift rules, without data flow.
- **MASVS:** CRYPTO-2 (enclave key handling), partly STORAGE-1 (Keychain use) and PLATFORM-1 (platform channel handler).

## Build and test (`.github/workflows/build-and-test.yml`)

- **Checks:** that the code builds, passes its analysers and passes its tests. Job `go`: `go build`, `go vet` and `go test -race` over `registry-server`. Job `dart`: `dart analyze --fatal-infos` and the tests of `client`, including an integration test against a real registry server. Job `flutter`: `flutter analyze` and the tests of `app`.
- **Runs:** on every pull request to `main` and every push to `main`, filtered like code scanning: `go` for `registry-server/`, `dart` for `client/` or `registry-server/`, `flutter` for `app/` or `client/`. A change to the workflows runs all three.
- **Fails when:** a build, an analyser or a test fails, or a test was skipped: `refuse-skipped-tests.sh` reads the test report, so a test cannot be disabled quietly. The three jobs are required checks of `protect-main`.
- **Why it is security evidence:** the properties the scanners cannot see are proven here. The session key schedule is checked against values computed by an independent implementation; forged signatures, substituted keys and replayed handshakes are refused in `peer_handshake_test.dart`; the decoders refuse truncated and malformed input in `frame_test.dart`, `address_blob_test.dart` and `chat_message_test.dart`.
- **Alternatives:** none considered; there is no coverage threshold.
- **MASVS:** CRYPTO-1 and CODE-4, partly, through the tests above.

## Dependency updates: Dependabot

- **Intended role:** Dependabot security updates, which open a pull request bumping a vulnerable dependency to the first fixed version as soon as an advisory is published. Routine version updates were turned off in #157: only security fixes are wanted.
- **Current state: off.** Dependabot alerts are disabled on the repository (the API answers so on 13/12/2026), and security updates cannot run without them. Nothing opens a fix today; osv-scanner still detects vulnerable dependencies. Turning them on needs a repository admin: Settings, Code security, Dependabot alerts, then Dependabot security updates.
- **Alternatives:** Renovate, which can also update the tool versions pinned in the workflow `env`, which Dependabot cannot read.
- **MASVS:** CODE-3, once enabled.

## Release (`.github/workflows/release.yml`)

- **Checks:** that a release comes from a valid tag. `verify-release-tag.sh` refuses a tag that is not `vX.Y.Z`, not annotated, or not on `main`.
- **Runs:** on a pushed tag matching `v[0-9]+.[0-9]+.[0-9]+`. Job `verify` runs the script, job `build` builds the app on macOS with `flutter build ios --release --no-codesign` and packages it as `p2pchat-vX.Y.Z.ipa` with its SHA-256, job `release` publishes the GitHub release. Only `release` holds `contents: write`.
- **Fails when:** the tag check or the build fails; no release is created then.
- **Limits:** the IPA is unsigned and cannot be installed as is. Its SHA-256 is published next to it, but nothing attests which workflow run built it.
- **Alternatives:** a signed IPA, which needs the Apple certificate and provisioning profile as repository secrets; build provenance attestations (`actions/attest-build-provenance`).
- **MASVS:** none, release integrity.

## Run by hand for the audit

These produce findings, so their output stays in the untracked `audit/` folder and reaches the teaching staff only in the encrypted archive of #55.

### SBOM: `tools/sbom.sh`

- **Checks:** builds a CycloneDX SBOM per component with syft, marks the packages only dev dependencies pull in (from `pub deps --json`), then runs osv-scanner over each SBOM, govulncheck over the server and `pub outdated` over the Dart components. `GENERATED.md` records the command behind each file, the tool versions and the commit (#53).
- **Runs:** by hand, before the handover, writing to `audit/sbom/`.
- **Fails when:** `audit/` is not ignored by git or holds tracked files, a tool is missing, or a tool crashes.
- **Alternatives:** cdxgen, which needs Node.js; cyclonedx-gomod, Go only; the SPDX export of the GitHub dependency graph, which does not tell dev dependencies apart.
- **MASVS:** CODE-3.

### MobSF: binary analysis of the release IPA

- **Checks:** the built IPA rather than the source: Info.plist and App Transport Security settings, entitlements, binary protections, strings in the binary.
- **Runs:** by hand, on the IPA of a release (MobSF 4.7.2 on `v1.0.0`). The report is in `audit/`.
- **Alternatives:** none in CI; MobSF needs its own server.
- **MASVS:** NETWORK-1 and CODE-1, partly, from the IPA's configuration.

## Coverage

| Codebase | Own code | Dependencies |
|---|---|---|
| Registry server (Go) | gosec, staticcheck | govulncheck, osv-scanner |
| Client and app (Dart) | Semgrep, custom rules only | osv-scanner |
| Enclave plugin (Swift) | CodeQL, from #31 | osv-scanner |
| Workflows and scripts | actionlint, shellcheck | n/a |
| Secrets, whole repository | push protection, gitleaks | n/a |

## MASVS control → tool

Derived from the MASVS line of each section above, against MASVS v2.1.0. A tool gives evidence for a control; it rarely proves it alone, so "partly" means the rest is checked by hand in the audit grid (`audit/`, not committed). The findings themselves are triaged in #51.

| Control | Requirement | Evidence from |
|---|---|---|
| STORAGE-1 | stores sensitive data securely | CodeQL (Keychain use), partly |
| STORAGE-2 | prevents leakage of sensitive data | Semgrep (key material in logs), partly |
| CRYPTO-1 | uses current strong cryptography correctly | Semgrep (eight rules), build-and-test (key schedule vectors, forged and replayed handshakes), partly |
| CRYPTO-2 | manages keys correctly | CodeQL (enclave key handling), push protection and gitleaks (no committed keys), partly |
| NETWORK-1 | secures all network traffic | MobSF (App Transport Security), partly |
| PLATFORM-1 | uses IPC securely | CodeQL (platform channel handler), partly |
| CODE-1 | requires an up to date platform version | MobSF (minimum iOS version), partly |
| CODE-3 | uses no component with known vulnerabilities | osv-scanner, SBOM (`tools/sbom.sh`); Dependabot security updates once enabled |
| CODE-4 | validates and sanitises untrusted input | build-and-test (decoders refuse malformed input), partly |

**No tool covers**, so these rest on design and manual review only:

- AUTH-1, AUTH-2, AUTH-3: authentication. The app has no account; peers authenticate through the signed session handshake (`docs/session.md`), and the enclave key sits behind a Face ID gate.
- NETWORK-2: identity pinning. Peers pin identity keys through the handshake rather than certificates.
- PLATFORM-2, PLATFORM-3: WebViews and the user interface.
- CODE-2: enforced app updates.
- RESILIENCE-1 to RESILIENCE-4: platform integrity, anti-tampering, anti-static and anti-dynamic analysis.
- PRIVACY-1 to PRIVACY-4: data minimisation, user identification, transparency, user control.

The registry server, the workflows and the scripts fall outside MASVS, which covers the mobile app: gosec, govulncheck, staticcheck, actionlint, shellcheck and the release checks give evidence for them only.
