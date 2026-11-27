all:
	./build-app.sh

# Disk image and zip for a GitHub release: make release VERSION=1.0.0
release:
	VERSION=$(VERSION) ./build-app.sh
	mkdir -p dist
	ditto -c -k --keepParent SweepMac.app dist/SweepMac-$(VERSION).zip
	./make-dmg.sh $(VERSION)
	cd dist && shasum -a 256 SweepMac-$(VERSION).dmg SweepMac-$(VERSION).zip

clean:
	rm -rf .build SweepMac.app build dist

.PHONY: all release clean
