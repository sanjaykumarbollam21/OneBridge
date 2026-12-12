.PHONY: verify lint test-hub test-mobile test-android-junit test-desktop build-android-debug

PYTHON ?= $(shell if [ -x .venv/Scripts/python.exe ]; then echo .venv/Scripts/python.exe; elif [ -x .venv/bin/python ]; then echo .venv/bin/python; else echo python3; fi)

verify: check-no-onedrive lint test-hub test-mobile test-android-junit test-desktop

check-no-onedrive:
	@which flutter | grep -qi "OneDrive" && { echo "ERROR: Flutter CLI is inside OneDrive. Move SDK to C:\\src\\flutter or a local path."; exit 1; } || true

lint:
	$(PYTHON) -m ruff check hub/ tests/ migrations/
	$(PYTHON) -m flake8 hub/ tests/ migrations/ --select=E9,F63,F7,F82 --exclude=.git,.venv,.venv-1,__pycache__,build,dist,node_modules --show-source --statistics

test-hub:
	$(PYTHON) -m pytest tests/ -q

test-mobile:
	cd onebridge_mobile && flutter analyze --no-pub && flutter test --no-pub

test-android-junit:
	cd onebridge_mobile/android && (if [ -f gradlew ]; then chmod +x gradlew && ./gradlew :app:testDebugUnitTest --no-daemon; else ./gradlew.bat :app:testDebugUnitTest --no-daemon; fi)

build-android-debug:
	cd onebridge_mobile && flutter build apk --debug

test-desktop:
	find onebridge_desktop -name '*.js' -not -path '*/node_modules/*' -not -path '*/dist/*' -not -path '*/build/*' -print0 | xargs -0 -n1 node --check
	cd onebridge_desktop && npm test
