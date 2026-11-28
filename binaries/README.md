# Binaries directory (`binaries/`)

This directory stores the official Zopfli reference CLI binaries
(`zopfli-1.0.0` .. `zopfli-1.0.3`) used as the differential-testing
oracles of the zopfli-replicant engine, plus the vendored untouched
upstream 1.0.3 source distribution (`vendor/zopfli-zopfli-1.0.3/`,
kept as the independent reference and audit baseline, Apache-2.0).

## Building the reference CLIs

```sh
bash binaries/build-references.sh
```

builds every official release CLI from the official tagged sources
(1.0.3 from the vendored tree, 1.0.0-1.0.2 downloaded on demand and
verified against `SHA256SUMS`) and installs them here as
`zopfli-<version>`. The enclosing zlib-fingerprint repository delegates
here with `OUT_DIR`/`VENDOR_DIR` pointing at its own `binaries/`
directory (its `build-binaries.sh`), so one shared set of reference
CLIs serves both the package suites and the fingerprint fixtures.

The reference CLIs speak the official CLI convention: they take a FILE
argument, `--zlib -c --i<iterations>` selects the zlib container,
iteration count and stdout output.
