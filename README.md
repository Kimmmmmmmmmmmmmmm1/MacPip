# MacPip

[![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-000000?style=flat-square&logo=apple&logoColor=white)](https://github.com/Kimmmmmmmmmmmmmmm1/MacPip)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Sponsor MacPip Pro](https://img.shields.io/badge/Sponsor%20MacPip%20Pro-%245%20One--Time-EA4AAA?style=flat-square&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/Kimmmmmmmmmmmmmmm1)

Dock 아이콘 없이 동작하는(`LSUIElement`) macOS 메뉴 막대 유틸리티입니다.  
자주 잠깐 확인하는 창을 화면 좌/우 바깥쪽 모서리에 미니 아이콘으로 숨겨두고, 필요할 때 부드럽게 꺼내 쓸 수 있습니다.

---

## 주요 기능

- **드래그 & 드롭 숨기기 (`⌘ + Shift`)**: 활성화된 창을 `⌘ + Shift`로 작게 줄인 뒤 좌·우 6구역(상/중/하) 오버레이에 놓아 숨깁니다. (`ESC`로 취소)
- **미니 앱 아이콘 플로팅 표시**: 숨긴 뒤에는 배경 박스 없이 최상위(`NSWindow.Level.floating`)에 미니 앱 아이콘만 표시됩니다. (실제 창은 hide/minimize 처리되어 화면 경계에 남지 않습니다.)
- **호버 / 클릭으로 부드럽게 꺼내기**: 미니 아이콘에 잠깐 머무르거나 클릭하면 창이 부드럽게 슬라이드 인되며 최상단으로 올라옵니다. 우클릭 시 스택 목록과 복원 메뉴를 제공합니다.
- **클릭 시 유지 / 이탈 시 숨김**: 마우스만 올려서 꺼낸 창은 커서가 벗어나면 자동 숨겨지며, 창 안쪽을 클릭해 활성화하면 다른 창을 클릭하거나 다른 앱으로 전환할 때까지 계속 열려 있습니다.
- **스택 지원 (`⌘ + 방향키`) + 전환 HUD & 햅틱**: 같은 구역에 여러 창을 넣으면 스택으로 묶이며, 꺼낸 창이 포커스된 상태에서 `⌘ + ←/↑` 또는 `⌘ + →/↓`로 전환할 때 하단 HUD와 트랙패드 햅틱 피드백을 제공합니다.
- **다중 모니터 외곽 모서리 제한**: 다른 모니터와 맞닿지 않은 바깥쪽 모서리에만 숨김/꺼내기 구역을 활성화합니다. (2모니터: 좌/우 외곽만 허용, 3모니터 이상: 가운데 모니터 제외)
- **편의 기능**: 로그인 시 자동 실행(`SMAppService`), 일시 중지/재개, 호버·숨김 지연, 화면 여백, 애니메이션 속도, 미니 아이콘 크기·투명도, 수면 해제/모니터 연결 해제 자동 복구, 네이티브 온보딩 창.

---

## MacPip Pro

GitHub Sponsors로 **$5 일회성 후원**해 주시면 평생 사용할 수 있는 **오프라인 Pro 라이선스 키(`MACPIP-...`)**를 발급해 드립니다.

[![Sponsor on GitHub](https://img.shields.io/badge/Get%20MacPip%20Pro-%245%20via%20GitHub%20Sponsors-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/Kimmmmmmmmmmmmmmm1)

### 무료 vs Pro 비교

| 기능 | 무료 (Free) | Pro ($5 일회성) |
| --- | :---: | :---: |
| 좌·우 6구역 드롭 숨기기 & 미니 아이콘 | ✅ | ✅ |
| 스택 & 전환 HUD / 햅틱 피드백 | ✅ | ✅ |
| 다중 모니터 외곽 모서리 제한 | ✅ | ✅ |
| 일시 중지 / 로그인 시 자동 실행 / 세부 설정 | ✅ | ✅ |
| **단축키 자유 매핑** (수정자 조합 · 일반 키 · 스택 전환 키) | 기본값 고정 (`⇧+⌘`, `⌘+방향키`) | ✅ |
| **앱별 슬롯 기억 / 원클릭 자동 수납** | — | ✅ |
| **미니 아이콘 스타일 & 스택 배지 커스텀** (아이콘 / 알약 탭 / 미니멀 도트) | 아이콘 + 강조색 배지 고정 | ✅ |
| **앱별 제외 목록** (특정 앱에서 단축키 자동 무시) | — | ✅ |

### Pro 라이선스 활성화 방법

1. 위 버튼으로 **GitHub Sponsors**에서 일회성 `$5` 후원을 완료합니다.
2. 전달받은 `MACPIP-...` 라이선스 키를 복사합니다.
3. **메뉴 막대 `MacPip` 아이콘 → `설정` 탭 → `MacPip Pro` 카드**에 붙여넣고 **`인증`**을 누릅니다.
   - Ed25519(`CryptoKit`) 기반 오프라인 서명 검증으로 인터넷 연결 없이 동작합니다.

---

## 빌드 및 테스트

요구 사항: macOS 14.0+, Swift 6.0+

```bash
# 단위 테스트 실행
swift test

# 앱 아이콘 생성 포함 Release 번들 빌드 및 코드 서명
./scripts/build-app.sh
open build/MacPip.app
```

> 로컬에 `Apple Development` 코드 서명 인증서가 있으면 자동으로 해당 인증서를 사용해 재빌드 후에도 손쉬운 사용 권한이 유지됩니다. (`CODESIGN_IDENTITY` 환경변수로 직접 지정 가능하며, 없으면 ad-hoc 서명으로 폴백합니다.)

## 권한 설정

처음 실행 시 온보딩 창의 안내에 따라 **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용**에서 `MacPip`을 허용해야 합니다.

- `AXUIElement` 기반 창 위치/크기 제어 및 숨김/복원
- 전역 단축키 감지 (기본 `⌘ + Shift`, `⌘ + 방향키`, `ESC`)
- 숨긴 창이 있을 때만 활성화되는 전역 마우스/클릭 감지
