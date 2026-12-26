BLOOD ?= blood
OUT := .build
WORK := $(OUT)/upstream
BUNDLE := $(OUT)/Hemium.app
SOURCES := $(filter-out %_tests.blood,$(wildcard *.blood)) package.blood package.lock
ICONS := $(shell find assets/AppIcon.icon -type f) assets/Hemium.png

.NOTPARALLEL:
.PHONY: all app engine prepare install run check test smoke icons blood guide
all: app

prepare: $(WORK)/ready
$(WORK)/ready: tools/archives.sha256
	@mkdir -p $(OUT)
	@lockf -t 0 $(OUT)/engine.lock tools/prepare.sh

icons: $(OUT)/icons/Assets.car
$(OUT)/icons/Assets.car: tools/icons.sh $(ICONS)
	@tools/icons.sh

engine: prepare icons
	@lockf -t 0 $(OUT)/engine.lock tools/engine.sh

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
	$(BLOOD) check
	$(BLOOD) lint

test: $(OUT)/window-test
	$(BLOOD) test
	$(OUT)/window-test "--user-data-dir=temporary profile" -- "https://example.invalid/?a=1"

$(OUT)/window-test: tests/window.m native/main.m $(OUT)/libHemium.dylib
	xcrun clang -std=c11 -fobjc-arc -Wall -Wextra -Werror -I$(OUT) $^ \
	    -framework AppKit -Wl,-rpath,@executable_path -o $@

smoke: app
	node tests/browser.mjs

guide: $(OUT)/Hemium-guide.pdf
$(OUT)/Hemium-guide.pdf: README.typ assets/Hemium.png
	@mkdir -p $(OUT)
	typst compile README.typ $@
