# Builds the AirClip menu bar shell. Requires Xcode, XcodeGen and Go.
ROOT   := $(abspath ..)
BUILD  := $(CURDIR)/.build
DEST   ?= $(BUILD)/stage
VERSION ?= dev
GOENV_MAC := CGO_ENABLED=1 CGO_CFLAGS=-mmacosx-version-min=14.0 CGO_LDFLAGS=-mmacosx-version-min=14.0

.PHONY: project build test bundle-daemon clean

project:
	xcodegen generate

build: project
	xcodebuild -project AirClip.xcodeproj -scheme AirClip -configuration Debug -derivedDataPath $(BUILD)/dd build

test: project
	xcodebuild -project AirClip.xcodeproj -scheme AirClip -derivedDataPath $(BUILD)/dd test

# Universal (arm64 + amd64) airclip into Contents/Helpers, LaunchAgent plist into Contents/Library/LaunchAgents.
bundle-daemon:
	@mkdir -p "$(DEST)/Helpers" "$(DEST)/Library/LaunchAgents" $(BUILD)
	cd $(ROOT)/cli && GOOS=darwin GOARCH=arm64 CGO_ENABLED=1 go build -ldflags "-X github.com/yuler/airclipboard/cli/internal/daemon.Version=$(VERSION)" -o $(BUILD)/airclip-arm64 ./cmd/airclip
	cd $(ROOT)/cli && GOOS=darwin GOARCH=amd64 CGO_ENABLED=1 go build -ldflags "-X github.com/yuler/airclipboard/cli/internal/daemon.Version=$(VERSION)" -o $(BUILD)/airclip-amd64 ./cmd/airclip
	lipo -create -output "$(DEST)/Helpers/airclip" $(BUILD)/airclip-arm64 $(BUILD)/airclip-amd64
	cp LaunchAgent/dev.yuler.airclip.daemon.plist "$(DEST)/Library/LaunchAgents/"

clean:
	rm -rf $(BUILD) AirClip.xcodeproj
