# Local mirror of GitLab CI. See ci/README.md for usage.
#
# Default platform is linux/amd64 to match the GitLab CI runner.
# On Apple Silicon this uses Rosetta/QEMU emulation — slower but identical to CI.
# Override with PLATFORM=linux/arm64 for native ARM speed (e.g. local iteration).

IMAGE     := id5-mobile-sdk-ios-ci
PLATFORM  ?= linux/amd64
REPO_ROOT := $(shell git -C $(CURDIR) rev-parse --show-toplevel)
BUILD_VOLUME := id5-mobile-sdk-ios-ci-build
DOCKER_RUN = docker run --rm --platform $(PLATFORM) -v $(REPO_ROOT):/work --mount type=volume,src=$(BUILD_VOLUME),dst=/work/.build -w /work $(IMAGE)

.PHONY: help image lint unit integration unit-filter test ci shell clean

help:
	@echo "Targets:"
	@echo "  image         build the local CI image"
	@echo "  lint          swiftlint --strict (mirrors GitLab 'lint/swiftlint')"
	@echo "  unit          unit tests (mirrors GitLab 'test/unit-tests')"
	@echo "  integration   integration tests (mirrors GitLab 'test/integration-tests')"
	@echo "  unit-filter   unit tests filtered: 'make unit-filter FILTER=<pattern>'"
	@echo "  test          all tests (unit + integration)"
	@echo "  ci            full pipeline: lint + unit + integration"
	@echo "  shell         interactive shell in the container"
	@echo "  clean         remove the local image"
	@echo ""
	@echo "Variables:"
	@echo "  PLATFORM      default $(PLATFORM); set to linux/arm64 for native ARM speed"
	@echo "  FILTER        pattern for unit-filter target (regex matching test function name)"

image:
	docker build --platform $(PLATFORM) -t $(IMAGE) $(CURDIR)

lint: image
	$(DOCKER_RUN) swiftlint lint --strict

unit: image
	$(DOCKER_RUN) swift test --filter "ID5SDKCoreTests|ID5SDKPrebidAdapterTests"

integration: image
	$(DOCKER_RUN) swift test --filter "IntegrationTests"

unit-filter: image
	@if [ -z "$(FILTER)" ]; then echo "Usage: make unit-filter FILTER=<pattern>"; exit 2; fi
	$(DOCKER_RUN) swift test --filter "$(FILTER)"

test: image
	$(DOCKER_RUN) swift test

ci: lint unit integration

shell: image
	docker run --rm -it --platform $(PLATFORM) -v $(REPO_ROOT):/work --mount type=volume,src=$(BUILD_VOLUME),dst=/work/.build -w /work $(IMAGE) bash

clean:
	-docker rmi $(IMAGE)
	-docker volume rm $(BUILD_VOLUME)
