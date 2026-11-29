# Changelog

## 2.0.4 — experimental build 23061

- Handle account-action dialogs without following untrusted URLs.
- Stop on explicit HTTP access denial; distinguish empty responses and unavailable login service.
- Tighten authentication host validation and use structured, redacted error categories.

## 2.0.4 — experimental build 23060

- Debug-only controlled transport comparison, keeping the stable baseline as default.
- Add fixed-field diagnostics for cookies, device proof presence and response MIME category.
- The experimental branch builds independently without publishing the stable release.

## 2.0.4 — build 23059

- Normalize validated authentication redirects and accept both Store Bag envelope formats.
- Bound authentication retry duration and add non-sensitive response metadata to Debug.

## 2.0.4 — build 23058

- Improve authentication error handling and transient network recovery.
- Add a Debug-only shareable diagnostic console with bounded, redacted events.
- Keep the production interface free of diagnostic controls.
- Clarify signing and shared-storage errors.

## Previous maintenance

- Remove the retired pairing and external-helper pipeline.
- Simplify local signing validation and remove obsolete test infrastructure.
- Retain the active App Group, login, download and OTA workflows.

## 2.0.3 — build 23057

- Integrate the iPadN WebKit/WASM SAP runtime, KBSync and FairPlayCore.
- Update App Groups integration, Apple account handling and export privacy.
- Credit iPadN contributors.

## 2.0.2

- Decrypter fix.

## 2.0.1

- Login fix.

Earlier development history is available in Git commits and releases.
