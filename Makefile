.DEFAULT_GOAL := help

ifeq ($(OS),Windows_NT)
PYTHON ?= python
SMX_PLATFORM ?= windows
SPCOMP_NAME := spcomp.exe
else
PYTHON ?= $(shell command -v python3 >/dev/null 2>&1 && echo python3 || echo python)
SMX_PLATFORM ?= linux
SPCOMP_NAME := spcomp
endif

# Support make -f from a different directory, including paths that contain spaces.
ROOT_DIR := $(shell $(PYTHON) -c "import sys; from pathlib import Path; print(Path(sys.argv[1]).resolve().parent.as_posix())" "$(MAKEFILE_LIST)")

SOURCEMOD_VERSION ?= 1.12
SPCOMP ?= .deps/smx/sourcemod-$(SMX_PLATFORM)/addons/sourcemod/scripting/$(SPCOMP_NAME)
SMX_BUILD_DIR ?= .build/smx
SMX_PACKAGE_DIR ?= .build/package-smx
SMX_COMPILE_LOG ?= .build/build-smx-compile.log
VOTE_PROBE_DIR ?= .build/vote-probe
SOURCEMOD_ARTIFACT_DIR ?= dist/sourcemod/artifact
RELEASE_BASENAME ?= callvote-manager-local
RUN = cd "$(ROOT_DIR)" && $(PYTHON)

.PHONY: help stage-smx deps-smx build-smx package-smx validate-artifact release clean clean-all
help:
	@$(RUN) -c "print('deps-smx, build-smx, build-vote-probe, build-vote-context-test, package-smx, release, validate-artifact, clean, clean-all, test-ci, test-offline')"

deps-smx:
	$(RUN) scripts/deps/fetch-sourcemod.py --root . --platform "$(SMX_PLATFORM)" --version "$(SOURCEMOD_VERSION)" --archive-url "$(SOURCEMOD_ARCHIVE_URL)"

build-smx:
	$(RUN) scripts/build/build-local.py --root . --spcomp "$(SPCOMP)" --output-root "$(SMX_BUILD_DIR)" --compile-log "$(SMX_COMPILE_LOG)"

.PHONY: build-vote-probe
build-vote-probe:
	cd "$(ROOT_DIR)" && mkdir -p "$(VOTE_PROBE_DIR)/plugins" "$(VOTE_PROBE_DIR)/gamedata" && \
		"$(SPCOMP)" tests/runtime/callvote_core_probe.sp -iaddons/sourcemod/scripting -E -o"$(VOTE_PROBE_DIR)/plugins/callvote_core_probe.smx" && \
		cp addons/sourcemod/gamedata/callvote_core.games.txt "$(VOTE_PROBE_DIR)/gamedata/callvote_core_probe.games.txt"

.PHONY: build-vote-context-test
build-vote-context-test:
	cd "$(ROOT_DIR)" && mkdir -p ".build/diagnostics" && \
		"$(SPCOMP)" tests/runtime/callvote_context_test.sp -iaddons/sourcemod/scripting/include -E -o".build/diagnostics/callvote_context_test.smx"

package-smx:
	$(RUN) scripts/package/stage-artifact.py . "$(SMX_BUILD_DIR)" "$(SMX_COMPILE_LOG)" "$(SMX_PACKAGE_DIR)"

stage-smx:
	$(RUN) scripts/package/stage-artifact.py . "$(SMX_PACKAGE_DIR)" "$(SMX_COMPILE_LOG)" "$(SOURCEMOD_ARTIFACT_DIR)"

release: stage-smx
	$(RUN) scripts/package/package-release.py --root . --artifact "$(SOURCEMOD_ARTIFACT_DIR)" --basename "$(RELEASE_BASENAME)"

validate-artifact:
	$(RUN) scripts/package/artifact_contract.py --root . --artifact "$(SOURCEMOD_ARTIFACT_DIR)"

clean:
	$(RUN) -c "import shutil; shutil.rmtree('.build', ignore_errors=True); shutil.rmtree('dist', ignore_errors=True)"

clean-all: clean
	$(RUN) -c "import shutil; shutil.rmtree('.deps', ignore_errors=True)"

.PHONY: test-offline
test-offline:
	$(RUN) -m unittest discover -s tests -v

.PHONY: test-ci
test-ci:
	$(RUN) -m unittest discover -s tests -p test_channel_release.py -v
	$(RUN) -m unittest discover -s tests -p test_vote_hooks.py -v
	$(RUN) -m unittest discover -s tests -p test_sql_schemas.py -v

RELEASE_TAG ?= $(GITHUB_REF_NAME)
.PHONY: resolve-release
resolve-release:
	@cd "$(ROOT_DIR)" && bash scripts/ci/ci-resolve-release.sh "$(RELEASE_TAG)"
