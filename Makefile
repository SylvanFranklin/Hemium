BLOOD ?= blood
OUT := .build
WORK := $(OUT)/upstream
CHROME := $(WORK)/helium-macos/build/src
BUNDLE := $(OUT)/Hemium.app
SOURCES := $(filter-out %_tests.blood,$(wildcard *.blood)) package.blood package.lock
ICONS := $(shell find assets/AppIcon.icon -type f) assets/legacy.png

.PHONY: all app engine prepare install run check test smoke icons blood
all: app

prepare: $(WORK)/ready
$(WORK)/ready: tools/archives.sha256
	@mkdir -p $(OUT)
	@tools/prepare.sh

icons: $(OUT)/icons/Assets.car
$(OUT)/icons/Assets.car: tools/icons.sh $(ICONS)
	@tools/icons.sh

engine: prepare icons
	@tools/engine.sh

blood: $(OUT)/libHemium.dylib $(OUT)/hemium
$(OUT)/libHemium.dylib: $(SOURCES)
	@mkdir -p $(OUT)
	$(BLOOD) build hemium --release --emit cdylib --emit-header $(OUT)/hemium.h -o $@

$(OUT)/hemium: $(SOURCES)
	@mkdir -p $(OUT)
	$(BLOOD) build --release -o $@

app: blood engine
	@tools/package.sh

install: app
	@tools/install.sh

run: app
	open "$(BUNDLE)"

check:
	$(BLOOD) check hemium
	$(BLOOD) lint hemium

test:
	$(BLOOD) test

smoke: app
	node tests/browser.mjs
