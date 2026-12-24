.PHONY: all dist install icon mascots start stop clean test vscode

APP := build/ClaudeTouchBar.app
DEST := $(HOME)/Applications/Claude Touch Bar.app
# Its name before it had spaces.
OLD := $(HOME)/Applications/ClaudeTouchBar.app
BIN := $(APP)/Contents/MacOS/ClaudeTouchBar
# Signing with a fixed certificate lets macOS keep the Accessibility permission across
# builds. Without it, "-" signs each build as if it were a new app.
CERT := ClaudeTouchBar Local Signing
SIGN := $(shell security find-identity -p codesigning | grep -q "$(CERT)" && echo "$(CERT)" || echo -)
SRC := $(wildcard Sources/*.swift)

all: $(BIN)

$(BIN): $(SRC) Resources/Info.plist Resources/AppIcon.icns scripts/relay.sh scripts/limits.sh $(shell find mod mascot -type f | grep -v " ")
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O -o $(BIN) $(SRC)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns scripts/relay.sh scripts/limits.sh $(APP)/Contents/Resources/
	rsync -a --delete --exclude .DS_Store mascot mod $(APP)/Contents/Resources/
	codesign --force --sign "$(SIGN)" $(APP)

# A zip for GitHub releases that runs on Apple silicon and Intel.
dist: all
	for a in arm64 x86_64; do swiftc -O -target $$a-apple-macosx12.0 -o build/ClaudeTouchBar-$$a $(SRC) || exit 1; done
	lipo -create build/ClaudeTouchBar-arm64 build/ClaudeTouchBar-x86_64 -output $(BIN)
	codesign --force --sign "$(SIGN)" $(APP)
	rm -f build/ClaudeTouchBar.zip
	ditto -c -k --keepParent $(APP) build/ClaudeTouchBar.zip

install: all mascots
	@mkdir -p ~/Applications
	rm -rf "$(DEST)" "$(OLD)"
	cp -R $(APP) "$(DEST)"
	# Or Spotlight lists the app twice.
	rm -rf $(APP)
	# Or the app can go missing from the Apps view.
	touch "$(DEST)"
	@echo "Installed. Open it, then allow it in System Settings > Privacy & Security > Accessibility."

# Draws the app icon again, after a change to scripts/icon.swift.
icon:
	swift scripts/icon.swift Resources/AppIcon.icns

# Send the mascots in this project to the Touch Bar (no rebuild) and refresh the page.
mascots:
	@mkdir -p ~/.claudetouchbar/mascot
	rsync -a --delete --exclude .DS_Store mascot/ ~/.claudetouchbar/mascot/
	python3 scripts/gallery.py

clean:
	rm -rf build

start:
	open "$(DEST)"

stop:
	osascript -e 'tell application id "dev.local.ClaudeTouchBar" to quit'

test:
	sh tests/relay_test.sh
	@mkdir -p build
	swiftc -o build/tests Sources/Model.swift Sources/Recap.swift Sources/Theme.swift Sources/Detector.swift tests/main.swift
	build/tests
	node tests/extension_test.js

# The optional VS Code extension, packed for Extensions > ... > Install from VSIX.
VSIX := build/claude-touchbar.vsix
vscode: $(VSIX)

$(VSIX): vscode/package.json vscode/extension.js vscode/vsix/extension.vsixmanifest
	rm -rf build/vsix $(VSIX)
	mkdir -p build/vsix/extension
	cp vscode/vsix/extension.vsixmanifest "vscode/vsix/[Content_Types].xml" build/vsix/
	cp vscode/package.json vscode/extension.js build/vsix/extension/
	cd build/vsix && zip -qX -r ../claude-touchbar.vsix extension.vsixmanifest "[Content_Types].xml" extension
