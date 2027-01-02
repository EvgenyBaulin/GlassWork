# GlassWork developer commands. Run `make help` for the list.

SHELL := /bin/bash
PROJECT := GlassWork.xcodeproj
SCHEME := GlassWork
DERIVED := build/DerivedData
PACKAGE := Packages/GlassWorkKit
APP := $(DERIVED)/Build/Products/Release/GlassWork.app
SWIFT := xcrun swift
ICONSET := App/Resources/Assets.xcassets/AppIcon.appiconset
# macOS keeps a widget list per build number, so every commit needs its own.
BUILD_NUMBER := $(shell git rev-list --count HEAD)
XCB := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -derivedDataPath $(DERIVED) -destination 'generic/platform=macOS' CURRENT_PROJECT_VERSION=$(BUILD_NUMBER)

.PHONY: help generate build build-unsigned test test-core test-scripts snapshots lint format install version bump changelog release publish release-personal publish-personal run clean app-icon auto-update-on auto-update-off auto-update-status

help: ## Show this help
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

generate: ## Generate GlassWork.xcodeproj from project.yml
	xcodegen generate --quiet

build: generate ## Debug build, signed with the team from Config/Local.xcconfig
	$(XCB) -configuration Debug build -quiet -allowProvisioningUpdates

build-unsigned: generate ## Debug build without code signing (what CI runs)
	$(XCB) -configuration Debug build -quiet CODE_SIGNING_ALLOWED=NO

# One package test run at a time on this Mac: UI snapshots measure AppKit controls, and their
# heights come out 1-3 pt off when several test processes run side by side.
TEST_LOCK := /tmp/glasswork-package-tests.lock

test-core: ## Fast package tests (core logic and UI snapshots)
	cd $(PACKAGE) && lockf -k $(TEST_LOCK) $(SWIFT) test --quiet

test-scripts: ## Offline version, changelog, release and app registration script tests
	sh scripts/tests/version-test.sh
	scripts/tests/release-test.sh
	scripts/tests/register-app-test.sh

test: test-scripts test-core build-unsigned ## Script and package tests plus a full app build

snapshots: ## Re-record UI snapshots after an intended visual change
	cd $(PACKAGE) && GW_RECORD_SNAPSHOTS=1 lockf -k $(TEST_LOCK) $(SWIFT) test --quiet || true
	cd $(PACKAGE) && lockf -k $(TEST_LOCK) $(SWIFT) test --quiet

lint: ## SwiftLint and SwiftFormat checks
	swiftlint lint --quiet --strict
	swiftformat --lint --quiet .

format: ## Format all Swift files
	swiftformat --quiet .

install: generate ## Release build for this Mac's processor, copy to /Applications and relaunch
	$(XCB) -configuration Release build -quiet -allowProvisioningUpdates ARCHS=$(shell uname -m)
	-pkill -x GlassWork
	rm -rf /Applications/GlassWork.app
	cp -R $(APP) /Applications/
	scripts/register-app.sh /Applications/GlassWork.app $(APP)
	-pkill -x GlassWorkWidgets # the old process cannot draw from a replaced bundle
	open /Applications/GlassWork.app

version: ## Print the marketing version and commit-count build number
	@scripts/version.sh

bump: export PART := $(PART)
bump: export VERSION := $(VERSION)
bump: ## Bump PART=patch|minor|major or set VERSION=MAJOR.MINOR.PATCH; no commit or tag
	@if [[ -n "$$PART" && -n "$$VERSION" ]]; then echo "Use PART or VERSION, not both" >&2; exit 1; fi
	@if [[ -n "$$VERSION" ]]; then scripts/version.sh bump --version "$$VERSION"; \
	else scripts/version.sh bump --part "$$PART"; fi

changelog: ## Print release-note candidates since the last tag
	@scripts/changelog.sh

release: ## Local signed, notarized, versioned DMG in build/Release (paid team only)
	scripts/release.sh

publish: ## Build and publish a GitHub release from main (DRAFT=1 for a draft)
	scripts/release.sh --publish $(if $(filter 1,$(DRAFT)),--draft)

release-personal: ## DMG and update feed signed with a free Personal Team, nothing published
	scripts/release.sh --personal --no-publish

publish-personal: ## Publish a Personal Team release from main (DRAFT=1 for a draft)
	scripts/release.sh --personal --publish $(if $(filter 1,$(DRAFT)),--draft)

run:build ## Debug build and launch
	-pkill -x GlassWork
	open $(DERIVED)/Build/Products/Debug/GlassWork.app

app-icon: ## Redraw the app icon from scripts/app-icon.swift into every size
	mkdir -p build
	$(SWIFT) scripts/app-icon.swift build/AppIcon-1024.png
	@for size in 16 32 128 256 512; do \
		sips -z $$size $$size build/AppIcon-1024.png --out $(ICONSET)/icon_$${size}x$${size}.png >/dev/null; \
		sips -z $$((size * 2)) $$((size * 2)) build/AppIcon-1024.png --out $(ICONSET)/icon_$${size}x$${size}@2x.png >/dev/null; \
	done

clean: ## Remove build products
	rm -rf build $(PACKAGE)/.build

auto-update-on: ## Rebuild latest main every 5 days in the background (LaunchAgent)
	scripts/auto-update.sh enable

auto-update-off: ## Turn the background rebuild off
	scripts/auto-update.sh disable

auto-update-status: ## Show background rebuild state and log
	scripts/auto-update.sh status
