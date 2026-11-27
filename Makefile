all:
	./build-app.sh

# Zip for a GitHub release: make release VERSION=1.0.0
release:
	VERSION=$(VERSION) ./build-app.sh
	mkdir -p dist
	ditto -c -k --keepParent SweepMac.app dist/SweepMac-$(VERSION).zip
	shasum -a 256 dist/SweepMac-$(VERSION).zip

clean:
	rm -rf .build SweepMac.app build dist

.PHONY: all release clean
