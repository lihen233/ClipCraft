# Security Policy

## Reporting a vulnerability

Please report security issues privately through GitHub's **Report a vulnerability** flow (Security → Advisories) instead of opening a public issue. Include the macOS version, the ClipCraft version, and steps to reproduce.

We aim to acknowledge reports within 7 days.

## Scope

ClipCraft is a local-only utility. It:

- reads the system pasteboard and stores captures under `~/Library/Application Support/ClipCraft`;
- may synthesize `⌘V` into the previously focused app when Accessibility permission is granted;
- makes no network requests.

Vulnerabilities of interest include unintended capture of concealed items, safe-storage flaws, and any code path that could paste into the wrong application.
