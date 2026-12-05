# Red team scope

Rules of engagement for the cross audit of #47. Read them before starting.

## Target

`tools/redteam-up.sh` brings the target up from a clean checkout, on macOS or Linux, with Go, OpenSSL and Dart installed. It prints the address, the SHA-256 fingerprint to pin and two seeded contact cards, and runs one publish and fetch to show the target answers. `client/tool/redteam_driver.dart` is the reference client: read it to see the protocol as code.

The server is a stateless rendezvous and holds no durable data. A reset is a restart.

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

One issue per finding, opened within the day:

- describe the weakness and its impact, state a severity, and do not publish a working attack: no exploit code, no payload that reproduces it as is
- findings from the partner team against this system are recorded in #47, not in the public tracker

## Contact

robin-vidal, on GitHub.
