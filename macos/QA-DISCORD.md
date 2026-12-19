# Discord Gold QA

## Verification

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build --filter 'Discord'
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build --filter '^LauncherCoreTests.DiscordTests'
```

Tests use dummy authorization codes, state and tokens. Loopback tests require local socket permission. The standard Linux sandbox returned `Operation not permitted` from a separate bind probe. With local socket permission the filtered run passed all eight tests, including three callback tests and five OAuth and membership tests. A subsequent targeted run passed all seven OAuth and membership tests, including the newly added storage-failure cases.

| Check | Result |
| --- | --- |
| Loopback callback | PASS. The network fixture sends the wrong state before a valid code. Parser tests reject wrong hosts, paths, state and repeated parameters. Additional socket tests exercise timeout and a busy port. The listener binds to IPv4 loopback only. |
| Browser response | PASS by source review. Responses contain fixed copy and include `no-store` and `no-referrer` headers. No callback code or state is echoed in the page. |
| OAuth configuration | PASS. Fixture tests inspect the authorization URL and form-encoded token exchange. The public client, guild, redirect and member endpoint match Windows. The authorization request uses a one-time state, PKCE S256 and only `guilds.members.read`. The token transport uses HTTPS, rejects redirects and disables implicit cookies and credential storage. |
| Membership scope | PASS. Fixture tests cover member and nonmember outcomes, callback failure, token rejection, seven-day recheck, rotation before membership lookup, temporary outage, revocation, disconnect, failed-save token rollback and revocation when metadata cannot be removed. Gold requires a positive member response. A seven-day recheck rotates refresh tokens, preserves state on temporary failures and clears it on definitive revocation or nonmembership. Disk state is separate from the refresh token secret, and the access token is transient. |

## Not tested

- The live Discord registration, browser consent, token exchange and real guild membership.
- The native AppKit browser opener, CryptoKit S256 including its RFC 7636 vector and signed macOS Keychain continuity.
