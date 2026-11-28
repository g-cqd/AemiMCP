# Contributing to AemiMCP

## Requirements

- Swift 6.4+ on macOS 15+ or Linux

## Workflow

1. Fork or branch from `main`.
2. Keep changes focused and covered by tests.
3. Run formatting and tests before opening a pull request:

```sh
swift format lint --strict --recursive Sources Tests Package.swift
AEMIMCP_HTTP=1 swift test
```

## Standards

- Strict Swift 6 concurrency and strict memory safety across all targets.
- Warnings are treated as errors; keep public APIs documented and minimal.
- Every bug fix or behavioural change includes a regression test.
