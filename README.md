# A11y Auditor

iOS 앱을 시뮬레이터에서 **자동으로 돌아다니며** 화면마다 접근성 위반을 찾아 리포트하는 Mac 도구입니다.
Mac 앱(SwiftUI)과 CLI(`a11y-audit`) 두 가지로 쓸 수 있고, CI에서 PR을 막는 용도로도 쓸 수 있습니다.

```
┌──────────── Mac ─────────────┐        ┌────────── iOS Simulator ──────────┐
│ A11y Auditor.app / a11y-audit│        │ AuditRunnerUITests (XCUITest)      │
│  1. 앱 빌드 & 설치 (simctl)   │ ─────▶ │  · 대상 앱을 bundle ID로 실행       │
│  2. 크롤러 러너 빌드(캐시)     │ config │  · 화면 DFS 탐색 (탭 → 새 화면 → 복귀) │
│  3. xcodebuild test-without-  │  JSON  │  · 화면마다 performAccessibilityAudit│
│     building 실행             │        │    + 자체 규칙 + 스크린샷             │
│  4. report.json → HTML / MD   │ ◀───── │  · report.json 점진 저장             │
└──────────────────────────────┘        └───────────────────────────────────┘
```

대상 앱의 프로젝트를 **수정하지 않습니다.** 별도의 UI 테스트 러너가 `XCUIApplication(bundleIdentifier:)`로 설치된 앱을 조종합니다.

## 무엇을 잡나

| 출처 | 항목 | 기본 심각도 |
|---|---|---|
| Xcode `performAccessibilityAudit` | 색 대비(contrast) | 🔴 Critical |
| | 요소 설명 부족(sufficientElementDescription) | 🔴 Critical |
| | 히트 영역(hitRegion) | 🟠 Warning |
| | Dynamic Type 미지원 / 텍스트 잘림 | 🟠 Warning |
| | 요소 감지 불가, 잘못된 trait | 🟠 / 🔵 |
| A11y Auditor 자체 규칙 | VoiceOver 라벨 없음 (버튼·스위치·슬라이더 등) | 🔴 Critical |
| | placeholder만 있는 텍스트 필드 | 🟠 Warning |
| | 44×44 pt 미만 터치 영역 (설정 가능) | 🟠 Warning |
| | 사람이 읽을 수 없는 라벨 (`ic_close`, `chevron.left`, `closeButton`, `icon.png`) | 🟠 Warning |
| | trait 중복 라벨 (`"닫기 버튼"`, `"Close button"`) | 🔵 Info |
| | 같은 화면에서 라벨이 겹치는 컨트롤 (`"Edit"` × 2) | 🔵 Info |

같은 요소에 대해 Xcode 감사와 자체 규칙이 동시에 걸리면 Xcode 쪽 결과만 남깁니다(프레임 IoU 기준 중복 제거).
탭 바처럼 여러 화면에 공통으로 나오는 문제는 **Unique issues** 뷰에서 한 번만 집계됩니다.

## 요구 사항

- macOS 14+, **Xcode 15+** (performAccessibilityAudit API)
- **iOS 17+ 시뮬레이터** 1개 이상
- XcodeGen: `brew install xcodegen`

## 빠른 시작

```bash
make project        # A11yAuditor.xcodeproj 생성
make test           # 규칙 엔진·파서·렌더러 단위 테스트
make demo           # 일부러 접근성을 망가뜨린 데모 앱을 감사하고 리포트 열기
```

`make demo`가 통과하면 설치는 끝입니다. 데모 앱(`Samples/A11yDemo`)의 `VIOLATION` 주석이 리포트에 잡히는지 비교해 보세요.

### Mac 앱

```bash
make app && open build/Build/Products/Release/A11yAuditor.app
```

1. **Source**에서 Xcode 프로젝트 / 빌드된 `.app` / 이미 설치된 bundle ID 중 선택
2. 시뮬레이터, 탐색 한도(화면 수·깊이·시간), 탭 금지 키워드, launch arguments 설정
3. **Start Audit** (⌘↩) → 진행 로그 → 완료되면 화면별 스크린샷 위에 위반 영역이 박스로 표시됩니다
4. 툴바의 **Open HTML Report**로 공유용 리포트 열기

리포트는 `~/Library/Application Support/A11yAuditor/Runs/`에 쌓이고 사이드바에서 다시 열 수 있습니다.

### CLI

```bash
make cli
CLI=Kit/.build/release/a11y-audit

# 프로젝트를 빌드해서 감사
$CLI --project ~/Dev/MyApp/MyApp.xcodeproj --scheme MyApp

# 워크스페이스 + 로그인 우회 플래그 + 한국어 UI
$CLI --workspace MyApp.xcworkspace --scheme MyApp \
     --launch-arg -UITestSkipLogin --launch-arg -AppleLanguages --launch-arg "(ko)"

# 대상 사람 기준으로 검사 고르기: blind, low-vision, color-vision, motor
$CLI --project MyApp.xcodeproj --scheme MyApp --for blind,motor

# 이미 시뮬레이터에 설치된 앱, 빠르게 대비·라벨만
$CLI --bundle-id com.example.MyApp --audits contrast,sufficientElementDescription --max-screens 10

# CI: critical이 하나라도 있으면 exit 2, 스크린샷 내장 단일 HTML
$CLI --project MyApp.xcodeproj --scheme MyApp --no-signing --embed-screenshots --fail-on critical --out a11y-report

$CLI --list-devices
$CLI --help
```

결과물 (`--out` 디렉터리):

```
report.html     # 공유용 리포트 (스크린샷 오버레이, 심각도 필터, 수정 가이드)
report.md       # PR / CI Job Summary 용
report.json     # 원본 데이터 (스키마: Kit/Sources/AuditModel/Models.swift)
screens/*.png   # 화면별 스크린샷
config.json     # 이번 실행에 쓴 크롤러 설정
Runner.xcresult # XCUITest 결과 번들 (디버깅용)
```

GitHub Actions 예시는 `.github/workflows/a11y-audit.yml`에 있습니다.

## 크롤러 동작 방식

- **화면 식별**: 스냅샷의 요소(타입·identifier·라벨, 숫자는 `#`로 정규화) 집합의 Jaccard 유사도 ≥ 0.75면 같은 화면으로 봅니다. 시계·배지 숫자 때문에 같은 화면이 여러 번 잡히지 않습니다.
- **탐색 순서**: 본문의 버튼/셀/링크 → 내비게이션·탭 바 버튼. 리스트 셀은 화면당 앞의 3개만 (같은 템플릿 상세 화면 폭증 방지).
- **복귀**: 알림창 취소 → 내비게이션 Back → 시트 스와이프 다운 → 그래도 안 되면 **앱 재실행 후 경로 재생**.
- **안전장치**: `delete, logout, purchase, 삭제, 로그아웃, 탈퇴, 결제, 구독…` 등이 라벨/identifier에 들어간 요소는 탭하지 않습니다(`--deny`, `--deny-add`로 조정). 그래도 **실제 계정·결제와 연결된 빌드로 돌리지 마세요.** 테스트 계정 + 목 서버 빌드를 권장합니다.
- **권한 알림**: 기본은 "허용"을 눌러 더 많은 화면에 도달합니다(`--alerts deny`).
- **중간 저장**: 화면 하나 감사할 때마다 `report.json`을 다시 씁니다. 시간 초과·크래시가 나도 거기까지의 결과는 남고, `a11y-audit --render <dir>`로 HTML을 다시 만들 수 있습니다.

## 체크리스트 리포트

리포트 맨 위에 **잘된 부분**과 **미비한 부분**이 나오고, 그 아래에 접근성 검토 체크리스트(색과 대비 · Dynamic Type · 보조 기술) 항목별 판정이 붙습니다.

| 판정 | 뜻 |
|---|---|
| 잘됨 | 자동 검사로 확인했고 문제가 없음 |
| 문제 없음 | 자동으로 본 범위에서는 문제가 없음. 사람이 한 번 더 확인해야 함 |
| 미비 | 문제를 찾음. 근거(화면, 요소)가 함께 나옴 |
| 직접 확인 | 자동으로 판정할 수 없음. 확인 방법이 함께 나옴 |
| 검사 안 함 | 이번 실행에서 꺼져 있었거나 화면에 닿지 못함 |

기본 검사 외에 두 가지를 더 돌립니다.

- **다크 모드**: 화면마다 시뮬레이터를 다크 모드로 바꿔 대비 검사를 다시 합니다 (`--no-dark`로 끔).
- **가장 큰 글자**: 크롤이 끝나면 앱을 가장 큰 접근성 글자 크기로 다시 켜서 글자 잘림을 봅니다 (`--no-large-text`로 끔).

리포트 언어는 시스템 언어를 따르고, `--lang en|ko`로 바꿀 수 있습니다.

## 로그인·온보딩이 있는 앱

크롤러는 로그인 폼을 채우지 않습니다. 앱 쪽에 UI 테스트용 분기를 하나 두는 것이 가장 확실합니다.

```swift
// App 진입점
if ProcessInfo.processInfo.arguments.contains("-UITestSkipLogin") {
    session.signInWithFixtureUser()   // 목 계정으로 바로 메인 화면
}
```

그리고 `--launch-arg -UITestSkipLogin`으로 실행하면 됩니다.

### 검사 모드 신호

크롤러는 앱을 켤 때 **항상** 실행 인자 `-A11yAuditorCrawl`과 환경 변수 `A11Y_AUDITOR_CRAWL=1`을 넘깁니다. 앱이 이 신호를 보고 온보딩, 리뷰 요청, 의견 요청, 팁 같은 실행 시 안내창을 건너뛰면 크롤러가 곧바로 메인 화면부터 검사합니다.

```swift
enum A11yAuditMode {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-A11yAuditorCrawl")
}

// 온보딩
.fullScreenCover(isPresented: .constant(needsOnboarding && !A11yAuditMode.isOn)) { … }
// 실행 시 안내창을 띄우는 곳
guard !A11yAuditMode.isOn else { return }
```

앱마다 안내창을 띄우는 곳이 다르므로, 대상 앱의 코드를 읽고 이런 분기를 넣는 일은 AI에게 맡기기 좋은 사전 작업입니다. 앱 데이터는 바꾸지 않고 이번 실행에만 적용됩니다.

## 한계 (꼭 읽어주세요)

- 자동 감사는 **일부만** 잡습니다. 읽기 순서, 의미 있는 그룹핑, 커스텀 액션, 제스처 대체 수단, 포커스 이동은 VoiceOver로 직접 확인해야 합니다.
- 대비 검사는 Xcode 감사에 의존합니다(자체 픽셀 분석 없음). 다크 모드·고대비 모드는 시뮬레이터 설정을 바꾸고 따로 돌려야 합니다.
- 시스템 바(내비게이션/탭/툴바) 안의 버튼은 iOS가 히트 영역을 넓혀주므로 자체 44pt 규칙에서 제외했습니다. Xcode의 hitRegion 감사는 그대로 적용됩니다.
- 게임(SpriteKit/Metal), 웹뷰 내부, 캔버스 그리기 UI는 접근성 트리가 없으면 탐색·감사가 거의 안 됩니다.
- Dynamic Type 감사는 글자 크기를 여러 단계로 바꿔보므로 느립니다. 빠르게 돌릴 때는 `--audits`에서 빼세요.

## 구조

```
Kit/                         Swift Package
  Sources/AuditModel/        리포트 스키마, 크롤러 설정, 자체 규칙, 화면 시그니처 (iOS + macOS)
  Sources/AuditKit/          simctl·xcodebuild 오케스트레이션, HTML/Markdown 렌더러 (macOS)
  Sources/a11y-audit/        CLI
  Tests/                     단위 테스트 (make test)
Runner/
  AuditRunnerUITests/        크롤러 + 감사 (XCUITest)
  AuditHost/                 UI 테스트 번들용 빈 호스트 앱
MacApp/                      SwiftUI Mac 앱
Samples/A11yDemo/            일부러 망가뜨린 데모 앱
project.yml                  XcodeGen 스펙
```

새 규칙은 `Kit/Sources/AuditModel/AccessibilityRules.swift`에 추가하면 Mac/CLI/러너 모두에 반영되고, 시뮬레이터 없이 `make test`로 검증할 수 있습니다.
