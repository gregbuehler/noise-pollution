APP_NAME      := NoisePollution
BUNDLE_NAME   := Noise Pollution
BUNDLE_ID     := dev.gbuehler.NoisePollution
CONFIG        := release
BUILD_DIR     := build
APP_BUNDLE    := $(BUILD_DIR)/$(BUNDLE_NAME).app
CONTENTS      := $(APP_BUNDLE)/Contents
BIN           := .build/$(CONFIG)/$(APP_NAME)
ICONSET       := $(BUILD_DIR)/AppIcon.iconset
ICNS          := $(BUILD_DIR)/AppIcon.icns

VERSION       := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist 2>/dev/null || echo 1.0.0)

# Default to the per-user Applications folder: it needs no admin rights and
# macOS treats it as a first-class app location (Spotlight, Launchpad and login
# items all work). Override for a system-wide install, which needs admin:
#   make install INSTALL_DIR=/Applications
INSTALL_DIR   ?= $(HOME)/Applications
INSTALLED_APP := $(INSTALL_DIR)/$(BUNDLE_NAME).app
# Earlier builds installed under the executable name; clear it so upgrading
# doesn't leave two copies behind.
LEGACY_APP    := $(INSTALL_DIR)/$(APP_NAME).app

DMG           := $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg
DMG_STAGE     := $(BUILD_DIR)/dmg

# Ad-hoc signature. Enough for local launch and for SMAppService registration;
# swap in a Developer ID here if you ever want to distribute this.
CODESIGN_ID   := -

.DEFAULT_GOAL := app

.PHONY: app build bundle icon install uninstall run stop clean reinstall dmg

## build - compile the executable only
build:
	swift build -c $(CONFIG)

## icon - render AppIcon.icns (skipped if already up to date)
icon: $(ICNS)

$(ICNS): Tools/GenerateIcon.swift
	@mkdir -p $(BUILD_DIR)
	@rm -rf $(ICONSET)
	swift Tools/GenerateIcon.swift $(ICONSET)
	iconutil -c icns $(ICONSET) -o $(ICNS)
	@rm -rf $(ICONSET)

## app - build and assemble a signed .app bundle in ./build
app: bundle

bundle: build $(ICNS)
	@rm -rf "$(APP_BUNDLE)"
	@mkdir -p "$(CONTENTS)/MacOS" "$(CONTENTS)/Resources"
	cp $(BIN) "$(CONTENTS)/MacOS/$(APP_NAME)"
	cp Resources/Info.plist "$(CONTENTS)/Info.plist"
	cp $(ICNS) "$(CONTENTS)/Resources/AppIcon.icns"
	@printf 'APPL????' > "$(CONTENTS)/PkgInfo"
	@# Strip extended attributes that would make codesign complain.
	@xattr -cr "$(APP_BUNDLE)"
	codesign --force --sign $(CODESIGN_ID) --timestamp=none "$(APP_BUNDLE)"
	@echo "==> built $(APP_BUNDLE)"

## install - replace the copy in $(INSTALL_DIR) and relaunch it
install: bundle
	@$(MAKE) --no-print-directory stop
	@mkdir -p "$(INSTALL_DIR)"
	@[ -w "$(INSTALL_DIR)" ] || ( echo "error: $(INSTALL_DIR) is not writable; retry with sudo, or use the default ~/Applications" && exit 1 )
	@rm -rf "$(INSTALLED_APP)" "$(LEGACY_APP)"
	cp -R "$(APP_BUNDLE)" "$(INSTALLED_APP)"
	@# Nudge Launch Services so the new bundle is registered immediately.
	@/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
		-f "$(INSTALLED_APP)" 2>/dev/null || true
	@echo "==> installed $(INSTALLED_APP)"
	open "$(INSTALLED_APP)"

## dmg - build a drag-to-install disk image in ./build
dmg: bundle
	@rm -rf "$(DMG_STAGE)" "$(DMG)"
	@mkdir -p "$(DMG_STAGE)"
	cp -R "$(APP_BUNDLE)" "$(DMG_STAGE)/$(BUNDLE_NAME).app"
	@# The /Applications symlink is what makes drag-to-install work.
	ln -s /Applications "$(DMG_STAGE)/Applications"
	hdiutil create -volname "$(BUNDLE_NAME)" -srcfolder "$(DMG_STAGE)" \
		-ov -format UDZO -fs HFS+ "$(DMG)"
	@rm -rf "$(DMG_STAGE)"
	@echo "==> built $(DMG)"

## run - launch the bundle from ./build without installing
run: bundle
	@$(MAKE) --no-print-directory stop
	open "$(APP_BUNDLE)"

## stop - quit any running instance
stop:
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@sleep 0.3

## uninstall - quit, remove the installed copy, drop preferences
uninstall:
	@$(MAKE) --no-print-directory stop
	@rm -rf "$(INSTALLED_APP)" "$(LEGACY_APP)"
	@defaults delete $(BUNDLE_ID) 2>/dev/null || true
	@echo "==> removed $(INSTALLED_APP) and its preferences"

reinstall: clean install

clean:
	swift package clean
	rm -rf $(BUILD_DIR)
