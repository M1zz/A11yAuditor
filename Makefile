.PHONY: project cli app test demo clean

CLI := Kit/.build/release/a11y-audit

## Generate A11yAuditor.xcodeproj (needs `brew install xcodegen`)
project:
	xcodegen generate --spec project.yml

## Build the command-line tool → Kit/.build/release/a11y-audit
cli:
	swift build -c release --package-path Kit

## Build the Mac app → build/Build/Products/Release/A11yAuditor.app
app: project
	xcodebuild -project A11yAuditor.xcodeproj -scheme A11yAuditor -configuration Release -derivedDataPath build build
	@echo "→ open build/Build/Products/Release/A11yAuditor.app"

## Unit tests for the rule engine, parsers and renderers (macOS, no simulator needed)
test:
	swift test --package-path Kit

## End-to-end: audit the intentionally broken demo app
demo: project cli
	$(CLI) --project A11yAuditor.xcodeproj --scheme A11yDemo --max-screens 12 --out a11y-report/demo
	open a11y-report/demo/report.html

clean:
	rm -rf build Kit/.build a11y-report A11yAuditor.xcodeproj
