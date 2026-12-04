# Security policy

## Reporting a vulnerability

Please report security problems privately, not in a public issue. Use GitHub's
private reporting: on the repository's **Security** tab, choose **Report a
vulnerability**. Ji is a one-person project, so reports are read and answered
as time allows. Credit goes in the release notes unless you would rather not
be named.

Help is welcome: if you would like to take part in security reviews like the
one each release goes through (see below), open an issue and say so.

## Supported versions

Only the latest release gets security fixes.

## What Ji does to stay safe

- Passwords live in the desktop keyring (libsecret). They reach ssh, FreeRDP
  and libvncclient through stdin or a small helper, never on a command line,
  in a file or in a log.
- Ji never turns off a server check. ssh host keys are always checked, and a
  changed RDP certificate is always refused.
- A host's options are free text, and a hosts file can come from someone else,
  so Ji passes on only options known to be safe. Options that run local
  commands, weaken a check or put a secret on a command line are left out.
  An imported file also loses options that share this computer with the
  server (drives, devices, forwarding).
- Ji makes no network connections of its own and never asks for root.
- A shared connections folder (Settings) should be one that only you can
  write to: Ji trusts the hosts and settings in it.

## How releases are checked

Every release passes our security gate first: automatic checks (`bin/precheck`:
secrets, dependencies, static analysis, tests, the package's hardening flags),
a manual review with a threat model, and a test install on a clean machine.
The gate is built on NIST SSDF, OWASP ASVS and the OpenSSF Baseline. Passing it
means the checks were done and recorded, not that Ji is certified safe.
