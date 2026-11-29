# Changelog

## 0.1.0

- Read SMPTE and Interop ASSETMAP, PKL and CPL metadata.
- Resolve asset IDs to local files and verify lengths, sizes and SHA-1/SHA-256 checksums.
- Build exact rational playback timelines for multiple 2D reels.
- Read SMPTE KDMs and decrypt RSA-OAEP/SHA-1 key blocks with a supplied private key.
- Expose key IDs and AES bytes for the caller's media backend.
- Add the `dcp-info` JSON CLI and reproducible public-fixture integration tests.
