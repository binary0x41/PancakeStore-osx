BASEDIR = $(shell pwd)
BUILD_DIR = $(BASEDIR)/build
INSTALL_DIR = $(BUILD_DIR)/install
PROJECT = $(BASEDIR)/PancakeStore.xcodeproj
SCHEME = PancakeStore
CONFIGURATION = Release
DERIVED_DATA_PATH = $(BUILD_DIR)
APP_NAME = PancakeStore
DMG_NAME = $(APP_NAME).dmg

all: ipa

# === iOS ===
ipa:
	mkdir -p ./build
	xcodebuild -jobs 8 -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -sdk iphoneos -derivedDataPath $(DERIVED_DATA_PATH) CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO DSTROOT=$(INSTALL_DIR)
	rm -rf ./build/$(APP_NAME).ipa
	rm -rf ./build/Payload
	mkdir -p ./build/Payload
	cp -rv ./build/Build/Products/Release-iphoneos/$(APP_NAME).app ./build/Payload
	cd ./build && zip -r $(APP_NAME).ipa Payload
	mv ./build/$(APP_NAME).ipa ./

# === macOS ===
mac:
	mkdir -p ./build
	xcodebuild -jobs 8 -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -sdk macosx -destination 'platform=macOS' -derivedDataPath $(DERIVED_DATA_PATH)

dmg: mac
	@echo "Creando DMG..."
	rm -rf ./build/dmg_staging
	mkdir -p ./build/dmg_staging
	cp -R ./build/Build/Products/Release/$(APP_NAME).app ./build/dmg_staging/
	ln -s /Applications ./build/dmg_staging/Applications
	rm -f ./$(DMG_NAME)
	hdiutil create -volname "$(APP_NAME)" -srcfolder ./build/dmg_staging -ov -format UDZO ./$(DMG_NAME)
	rm -rf ./build/dmg_staging
	@echo "DMG creado: ./$(DMG_NAME)"

# === CLI (terminal) ===
cli: mac
	cp ./build/Build/Products/Release/$(APP_NAME).app/Contents/MacOS/$(APP_NAME) ./terminal/pancakestore
	@echo "CLI actualizado: ./terminal/pancakestore"

clean:
	rm -rf ./build
	rm -rf ./$(APP_NAME).ipa
	rm -rf ./$(DMG_NAME)
