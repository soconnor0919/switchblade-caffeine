SHELL := /bin/bash
SB ?= /Applications/Switchblade.app/Contents/MacOS/switchblade
SWITCHBLADE_BLOOD ?= $(HOME)/.blood/default/blood
SB_SDK ?= $(HOME)/Projects/switchblade

.PHONY: all check check-ui check-wasm install archive
all: build/caffeine build/Action build/plugin.wasm

build/caffeine: main.blood package.blood power.m Status.h duration.blood Makefile
	mkdir -p build
	MACOSX_DEPLOYMENT_TARGET=15.0 BLOOD_CPU=generic blood build --release -o $@
	codesign --force --sign - $@
	codesign --verify --strict $@

build/Action: Action.m Makefile
	mkdir -p build
	clang -mmacosx-version-min=15.0 -fobjc-arc -O2 -framework AppKit -framework QuartzCore $< -o $@

build/plugin.wasm: inline/plugin.blood inline/package.blood duration.blood Makefile
	mkdir -p build/.blood/guest
	cp inline/package.blood inline/plugin.blood duration.blood build/.blood/guest/
	SWITCHBLADE_BLOOD="$(SWITCHBLADE_BLOOD)" bash "$(SB_SDK)/scripts/build-plugin.sh" build/.blood/guest -o $@

check-wasm: build/plugin.wasm
	python3 test-wasm.py "$(SB_SDK)"

check: all check-wasm
	blood check
	blood test
	./test.sh
	"$(SB)" ext validate . --json

install: all
	python3 install.py

check-ui: all
	python3 test-ui.py

archive: all
	python3 archive.py

.PHONY: release-assets
release-assets: all
	python3 release.py "$(TAG)"
	python3 test-release.py
