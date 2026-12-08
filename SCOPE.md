# Red team scope

Rules of engagement for the cross audit of #47. Read them before starting.

## Target

`tools/redteam-up.sh` brings the target up from a clean checkout, on macOS or Linux, with Go, OpenSSL and Dart 3.13 or newer installed. An older Dart cannot resolve `client/pubspec.lock`, and the script stops rather than downgrade the dependencies you are auditing. It prints the address, the SHA-256 fingerprint to pin and two seeded contact cards, and runs one publish and fetch to show the target answers. `client/tool/redteam_driver.dart` is the reference client: read it to see the protocol as code.

The server is a stateless rendezvous and holds no durable data. A reset is a restart.

The target binds loopback by default, so it answers only the machine it runs on. Set `REDTEAM_HOST` to a reachable address to expose it to the tester, and only on a network you accept it to be reachable from.

## In scope

- the registry server in `registry-server/`, as running code: TLS, `HELLO`, `AUTH`, `PUBLISH`, `FETCH`, the limits it states in `docs/protocol.md`
- the Dart client in `client/`, as code
- the peer protocol, as documents only: `docs/frames.md`, `docs/session.md` and `docs/chat.md` describe the peer transport and the chat layer, which are not implemented yet, so they are audited as designs, not attacked as a target

The repository is public: reading the source is part of the audit.

## Out of scope

- the teaching infrastructure, the school network and any machine other than the target you were given
- anyone's real device, account or Apple ID
- denial of service against shared infrastructure. Load against the target itself is allowed only on a target you started on your own machine
- social engineering of either team

## Reporting a finding

A finding stays private until it is fixed. This repository is public, so its issue tracker is not a reporting channel: an issue would hand the weakness to anyone reading, including people outside either team.

One report per finding, within the day:

- report it on this repository, under Security, Advisories, Report a vulnerability. The form is open to any GitHub account and needs no access to the repository. What you write there is readable by you and the maintainers, nobody else
- describe the weakness and its impact and state a severity. Do not attach a working attack: no exploit code, no payload that reproduces it as is
- if the form is unreachable, send the finding to the contact below. Do not open an issue in the meantime
- #47 tracks the audit, not its findings. It records that the cross audit is running and links each advisory once it is published, which happens after the fix

## Contact

robin-vidal, on GitHub.
