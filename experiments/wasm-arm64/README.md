# Isolated compatibility experiment

This is not an authentication implementation. It runs four synthetic ARM64
instructions in the public Unicorn.js 2.1.4 WASM bundle, and verifies memory,
64-bit registers and instruction callbacks in Node and headless WebKit.
The bundle is downloaded and hash-checked in CI, never added to the IPA.
No proprietary guest code, account data or service credentials are used.
The fixture suite checks that the existing login client fails closed.

A passing WebKit probe demonstrates basic emulator compatibility in that
browser only; it does not establish iPhone compatibility, private framework
support, or successful Apple authentication. Sign in with Apple authenticates
users to an app, not to the App Store commerce API.
