APP_NAME := Brim
CONFIG ?= release

.PHONY: help build test app run dmg icon clean

help:
	@echo "make build   Compile the Swift package ($(CONFIG))"
	@echo "make test    Run the unit tests"
	@echo "make app     Assemble and sign dist/$(APP_NAME).app"
	@echo "make run     Build the app, then (re)launch it"
	@echo "make dmg     Package dist/$(APP_NAME).app into a disk image"
	@echo "make icon    Regenerate Resources/AppIcon.icns"
	@echo "make clean   Remove build products"

build:
	swift build -c $(CONFIG)

test:
	swift test

app:
	CONFIG=$(CONFIG) ./Scripts/build-app.sh

run: app
	-@pkill -x $(APP_NAME) 2>/dev/null; sleep 0.4
	open dist/$(APP_NAME).app

dmg: app
	./Scripts/make-dmg.sh

icon:
	swift Scripts/make-icon.swift Resources/AppIcon.icns

clean:
	rm -rf .build dist
