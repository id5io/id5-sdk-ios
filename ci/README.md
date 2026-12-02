# Local CI environment

The Docker image defined here (`Dockerfile`) is **the single source of truth** for the SDK build/test environment. It is used by:

- Local developers via `make -C ci ...` (works on macOS and Linux).
- GitLab CI via the `build-ci-image` job in `.gitlab-ci.yml`, which builds the same Dockerfile through the shared `container_image` CI component and publishes the result to this project's GitLab Container Registry. Subsequent CI jobs (`swiftlint`, `unit-tests`, `integration-tests`) pull that image.

Result: zero drift between local and CI — when local reproduces an issue, CI will too (and vice-versa).

## Prerequisites

- Docker (or Podman aliased to `docker`) running.
- GNU Make (preinstalled on macOS and Linux).

## Quick start

From any path inside the repo:

```bash
make -C ci ci             # full pipeline: lint + unit + integration
make -C ci lint           # just swiftlint
make -C ci unit           # just unit tests
make -C ci integration    # just integration tests
make -C ci shell          # interactive bash in the container
```

First run builds the image (slower on Apple Silicon due to amd64 emulation — image always targets `linux/amd64` to match the CI runner).

## Running a single failing test

```bash
make -C ci unit-filter FILTER=freshIdWithConsentMismatchIsStillServed
```

`FILTER` is forwarded to `swift test --filter` (regex matching test function names).

## Files

- `Dockerfile` — `swift:6.1` + SwiftLint 0.63.2.
- `Makefile` — convenience targets above.
