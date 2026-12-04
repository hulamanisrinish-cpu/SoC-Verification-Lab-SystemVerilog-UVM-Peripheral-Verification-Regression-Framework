# Security Policy

## Scope

This repository contains RTL, a SystemVerilog testbench and Python helper
scripts. It ships no service, no network listener and no credentials. The most
realistic "security" issues are therefore:

* a script that writes outside the repository (`scripts/regress.py`,
  `scripts/run_uvm.py` only write under `build/` and `regress_results/`);
* a CI workflow that could be made to execute untrusted input;
* a dependency in the GitHub Actions workflow that is not pinned.

Reports about the RTL's logical behaviour (a wrong register value, a missed
interrupt) are **not** security issues — please open a normal bug report.

## Supported versions

| Version | Supported |
|---|---|
| 1.x | yes |

## Reporting a vulnerability

Please **do not** open a public issue for a security problem. Either:

1. Use GitHub's private reporting: **Security → Report a vulnerability** on the
   repository page, or
2. Email [hulamanisrinish@gmail.com](mailto:hulamanisrinish@gmail.com) with the
   affected file, the impact, and a minimal reproduction.

You can expect an acknowledgement within a few days. Once a fix is available it
will be released as a patch version and credited in `CHANGELOG.md` unless you ask
otherwise.

## Dependency policy

* GitHub Actions are pinned to major versions and kept current by Dependabot
  (`.github/dependabot.yml`).
* `scripts/check_uvm_syntax.py` installs `pyslang` in CI only; it is not a
  runtime dependency of the RTL or the Verilator flow.
* No secrets are read by any script. Nothing in this repository needs a token.
