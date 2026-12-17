# Accounts QA

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build --filter 'AccountsTests|SettingsTests'
```

Swift 6.0.3 on x86-64 Linux reported 6 Accounts tests and 5 Settings tests with zero failures. All passwords came from dummy fixtures and were handled by an injected secret store.

| Check | Result |
| --- | --- |
| Account lifecycle | PASS. Tests cover add, edit, remove, missing-field validation, duplicate display names, blank edits preserving the existing password and typed errors when secret operations fail. |
| Metadata and private writes | PASS. Account metadata and selections round-trip without passwords. Tests cover file permissions, corrupt metadata preservation, default game on older metadata, staged replacement and rollback of a newly written secret on replacement failure. |
| Selection and reveal | PASS. Tests cover selection order, unavailable-password status, skipping rows without readable passwords and explicit password reveal. |
| Consent and refusal | PASS. Automated login defaults to disabled. Tests cover enabling with consent, persisted consent and refusal, and blocking a refused account after reload. Source review found no automatic login execution or game launch. |
| Keychain boundary | PASS by source review. The macOS implementation uses generic-password items with opaque account identifiers, non-synchronizing storage and device-only accessibility. The portable fixture confirms behavior through the injected interface. |

**NOT TESTED** on this host. macOS Security framework queries, provisioning and entitlement configuration, a locked Keychain, native prompts, Keychain continuity across signed replacement builds, and the account UI. Verify those on a signed build using dummy accounts. [Apple TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains)
