<!-- COMMIT_STATUS START -->
> **커밋 상태**
> - 기준 커밋: `57d821386c2f8d35b8b3cb79a19fbe5154c4f613` (`release/1.2.0`)
> - 최근 커밋: `57d821386c2f` docs: record the APNs key fix and the iOS push recovery
> - 커밋 일시: `2026-12-12T22:44:03+09:00`
> - 워킹트리: `dirty (27 files)`
> - 문서 갱신: `2026-12-12 22:44:03 +0900`
<!-- COMMIT_STATUS END -->

# 남은 개선 작업 (실행 계획)

P0/P1/P2 개선 스윕에서 **안전하게 완결·검증된 항목은 코드로 반영**했고, 아래 3개는
라이브 파일럿 앱에 대한 위험(데이터 유실·시각 검증 불가·제품 결정 필요)이 커서 별도
실행 단위로 분리한다. 각 항목은 바로 착수할 수 있도록 구체화했다.

> 이미 반영된 것: 보안 규칙(`firestore.rules`/`storage.rules`), Crashlytics+전역 에러 핸들러,
> 알림 권한 거부 처리 + 무효 FCM 토큰 정리, 미확인 실천 리마인드 함수, 하드코딩 한국어
> 에러 메시지 l10n화, 검증 트랜잭션(멱등), 테스트 스위트 전체 그린 복구.

---

## 1. (P1 #4) 콜드스타트 — 실천 메이트 대기/재참여 설계

### 현재 상태
- 솔로 사용은 이미 가능하다: 실천 메이트(`managerId`)가 없으면 플랜은 `pendingApproval`이 아니라
  즉시 `active`로 생성된다 (`plan_create_viewmodel.dart` 187–191).
- 알림 권한 상태를 조회할 수 있는 훅을 추가해 두었다:
  `NotificationService.hasPermission()` (`lib/core/services/notification_service.dart`).

### 남은 갭과 제품 결정 필요 사항
- **초대 후 미연결 재참여**: 현재 초대는 사용자가 코드를 직접 공유하는 방식이라
  "초대를 보냈지만 상대가 설치/입력하지 않은" 상태를 시스템이 알 수 없다. 재참여 알림을
  만들려면 초대 발급/전달을 추적하는 **새 데이터 흐름**이 필요하다. → 제품 결정 필요
  (딥링크 초대 + `invites` 컬렉션 도입 여부).
- **알림 OFF 배너**: 코어 루프가 FCM에 의존하므로, 권한이 꺼져 있으면 홈/우리 탭 상단에
  "알림을 켜야 실천 메이트의 확인 신호를 받을 수 있어요 · 켜기" 배너를 노출. `hasPermission()` +
  `requestPermissionAndRegister()`로 구현 가능하나, 노출 위치가 `now_tab_screen.dart`
  (대형 파일)이라 2번 리팩토링과 함께 진행 권장.

### 실행 순서 (착수 가능)
1. `lib/widgets/notification_permission_banner.dart` 신규: `hasPermission()` 감시 →
   꺼져 있으면 배너 + 켜기 버튼(`requestPermissionAndRegister()`).
2. 홈/우리 탭 상단에 배치 (2번 god-file 정리 후가 안전).
3. (제품 승인 후) 딥링크 초대 + `invites` 컬렉션 → `notifyPendingInvites` 스케줄 함수.

---

## 2. (P2 #7) 대형 UI 파일 분해 (`now_tab_screen.dart` 4,558줄 → 750줄) — ✅ 완료

### 원칙
테스트 커버리지가 얕은 대형 stateful 위젯의 빅뱅 리팩토링은 회귀 위험이 크다.
**동작 보존 + 테스트로 검증되는 단위로만** 점진 추출한다. 로직·카피 변경 없음.

### 1차 슬라이스 — ✅ 완료
- `PromiseProposalSheet`(+`_PromiseProposalSheetState`, 409줄)를
  `lib/features/now/presentation/widgets/promise_proposal_sheet.dart`로 **순수 이동**.
  `now_tab_screen.dart` 4,558 → 4,149줄 (이후 카드 위젯 part 분리로 2,612줄).

### 2차 슬라이스 (release/1.2.0) — ✅ 완료: 세 파일 모두 900줄 미만
같은 라이브러리의 **part 파일**로 순수 이동(라이브러리-private 유지, public API 변화 없음).

| 파일 | 전 | 후 | 분리된 part |
|---|---:|---:|---|
| `now/presentation/now_tab_screen.dart` | 2,612 | 750 | `now_tab_parts/` — `now_tab_record_actions`(했어·사진·휴식·건너뛰기·미루기), `now_tab_notification_handling`(알림 입력/스킵 큐·포커스·퀵액션·체크인 시트), `now_tab_partner_actions`(승인/조정·똑똑·응원·반응·약속·정산), `now_tab_header_and_chips`(헤더·타임칩), `now_tab_fake_state_selector`(디버그) |
| `now/presentation/cards/primary_executor_card.dart` | 1,397 | 394 | `cards/primary_executor_message`(텍스트 블록), `primary_executor_details`(약속·정산 상세), `primary_executor_buttons`(상태별 버튼) |
| `us/presentation/screens/us_screen.dart` | 2,008 | 502 | `screens/us_parts/` — `us_me_section`, `us_you_section`(짝꿍 카드·신고), `us_edit_profile_dialog`, `us_active_plan_list`, `us_hero_card` |

- 메서드 묶음은 `extension _X on _NowTabState` / `on _PrimaryExecutorCard`로 감싸 본문을
  그대로 옮겼다. 위젯 클래스(`_MeSection` 등)는 그대로 이동.
- 이동으로 생긴 기계적 변경 2가지(동작 동일):
  `setState`는 `@protected`라 extension에서 직접 못 불러 `_NowTabState._setState(fn) => setState(fn)`
  래퍼를 두고 8곳을 `_setState`로 호출, static `_todayKeyFor`는 extension에서 비한정 호출이
  안 돼 같은 본문의 top-level 함수로 이동.
- 이동 전 특성(characterization) 테스트 추가 → 분리 전 코드(HEAD)에서도 통과 확인 후 이동:
  `test/screens/now_tab_primary_states_test.dart`(13건: 계획 없음/여유/완료 단일·체크리스트/
  반려/약속 제안·정산/파일럿 정산/이따·아무 때나, 미루기 시트, 조정 사유 다이얼로그, 그만하기
  사유 다이얼로그), `test/screens/tabs/us_tab_characterization_test.dart`(6건: 게스트 경고+연결
  시트, 프로필 편집 다이얼로그, 상태 메시지 placeholder, 약속 삭제 확인, 짝꿍 메뉴).
- 각 파일 분리 후 전체 `flutter test` 그린, `flutter analyze` 0건.

### 남은 후속(선택)
- `now_tab_screen.dart`의 `build`(~500줄) 안 카드 리스트 조립부를 위젯으로 추출.
- `_NowTabState` 필드(애니메이션·알림 구독)를 별도 controller로 — 상태 소유권이 바뀌므로
  순수 이동이 아니다. 별도 작업 + 위젯 테스트 선행.
- `manager_quick_card.dart`(761줄)는 900줄 미만이라 이번 범위 밖.

---

## 3. (P2 #9) `plans` 무제한 배열 → `actions` 정규화 (라이브 데이터 마이그레이션)

### 문제
`plans` 문서에 `completedDates`/`skippedDates`/`restedDates`/`rescuedDates`/`verifiedDates`
배열이 누적된다. 장기적으로 문서 1MB 한도와 쓰기 비용 위험.

### 왜 별도 단위인가
운영 중인 Firestore 데이터를 옮기는 작업이라 **유실 위험**이 있고, 단순 코드 변경이 아니라
백필 + 듀얼 라이트 기간이 필요하다. 파일럿 데이터에 즉시 강행하지 않는다.

### 안전한 마이그레이션 절차
1. **읽기 경로를 `actions` 우선으로**: 홈 카드 상태 계산이 plan 배열 대신 `actions`를
   집계하도록 점진 전환(현재도 `actions` 문서는 생성되고 있음 — 사실상 이중 기록 상태).
2. **듀얼 라이트 유지**: 전환 기간 동안 plan 배열 + actions 둘 다 기록.
3. **백필 1회성 함수**: 기존 plan 배열 → 누락된 `actions` 문서 생성(멱등; 같은 날짜 중복 방지).
4. **검증**: 표본 사용자에 대해 두 소스의 집계 결과 일치 확인.
5. **plan 배열 쓰기 중단** → 일정 후 필드 제거(읽기 경로가 완전히 actions 기반인지 확인 후).
6. 보안 규칙의 `actions` read를 `managerId` 비정규화 + cross-user 쿼리 재작성으로 좁힐 수
   있게 된다(`docs/operations/SECURITY_RULES.md`의 잔여 리스크와 연결).

각 단계는 별도 PR로, 단계 사이에 운영 데이터로 검증 후 진행한다.

### 진행 상황 (2026-11-10, release/1.2.0) — 1~4단계 코드 완료, 5~6단계 미착수
- **1단계 읽기 경로 (빌드 88+)**: `lib/models/plan_action_records.dart`가 plan의 기록일을 actions에서
  읽고 actions가 없는 날은 배열로 채운다(유형별·날짜별 **합집합**: 어느 쪽에 있든 사라지지 않는다).
  `lib/repositories/plan_action_records_source.dart`가 홈 카드 스트림·`getPlansByUserIdStream`·
  `getAllPlansByUserIdStream`(둘운완 통계·약속 상세·우리 탭)에 붙는다. 읽기는 소유자당 리스너 1개,
  기간 한정: `actions where userId == me && date >= W orderBy date desc`, 짝꿍 것은
  `userId == partner && managerId == me && date >= W` (W = 35일 전 이전의 월요일 — 진행 중 약속의
  28일 전체가 들어가고, 한 주 내내 같은 값이라 화면들이 같은 리스너를 공유한다). 기존 인덱스
  (`userId+date desc`, `userId+managerId+date desc`)로 충분해 인덱스 추가 없음. 규칙 변경 없음
  (두 규칙 모두 허용, `rules-tests/test-next/client_queries.test.js`). 스트림은 배열만으로 먼저
  내보내고 actions가 오면 다시 내보낸다(늦어지지 않음). actions 쿼리가 실패하면 배열만 쓴다.
  W 이전 날짜·나에게 공유되지 않은 짝꿍 기록(스탬프 없는 레거시)은 배열 그대로.
  주 N회(`weeklyTarget`)·같이 했어(`hasRecordOn`, `isTogetherDueToday`)·리마인더 스킵·둘운완 통계는
  모두 병합된 필드를 읽으므로 같은 결과(`test/models/plan_action_records_test.dart`). 상대의
  "같이 했어" 기록은 내 약속 id를 담아도 상대 plan의 기록이라 내 약속에 합쳐지지 않는다.
  일회성 `getPlansByUserId`(알림 예약·자동 로그인)와 쓰기 경로의 판정(휴식권 주 1회, 나도 했어
  중복, 내기 정산, 서버 함수)은 배열 그대로 — 같은 기기가 배열을 동시에 쓰므로 동일하다.
- **2단계 듀얼 라이트 유지**: 쓰기는 그대로. 병합된 Plan을 다시 저장해도(`updatePlan`) 저장된
  배열만 쓴다(`Plan.storedRecordDates`/`persistedRecordDates`) — actions 날짜가 배열로 복사되지 않는다.
- **3단계 백필**: `scripts/migrations/backfill_plan_actions.js` (순수 계획 함수는
  `functions/src/actionsBackfill.ts`, 테스트 `functions/test/actionsBackfill.test.js`, 에뮬레이터
  `rules-tests/functions/migrations.test.js`). 기본 dry-run, `--verify`, `--apply --guard-deployed`,
  `--user`/`--plan`으로 표본 실행. id `backfill_{planId}_{type}_{YYYYMMDD}`(소유자 시간대 날짜)라 재실행·동시
  실행에도 중복 없음. `createdAt`은 기록 당시 시각(최근 createdAt을 보는 스케줄 함수가 새 기록으로
  세지 않게). `onActionCompleted`·`notifyUnverifiedActions`는 `backfilled: true`를 푸시하지 않는다
  (managerId 스탬프는 함). `verifiedDates`는 백필하지 않는다(누가 인정했는지 배열로 알 수 없음) —
  `--verify`가 보고하고, 앱은 배열과 합쳐 보여 준다.
- **4단계 검증**: `--verify`가 plan별 배열 날짜 vs actions 날짜(유형별 + 인정)를 비교해 불일치만 출력.
  백필 후 "only in arrays"가 verified 외 0이어야 한다. "only in actions"는 배열이 놓친 날(빌드 88+만 보임).
- **배포 순서**: functions 배포(가드) → `--verify`·dry-run 리포트 승인 → `--apply --guard-deployed` →
  `--verify` 재확인. 인덱스·규칙·호스팅 배포는 필요 없다.
- **5~6단계 전제(미착수)**: 빌드 ≤87이 사실상 없어질 것, 서버 함수(`weekly.ts`, `schedule.ts`,
  `index.ts`의 `hasCoveredToday`/`verifiedDates` 길이 비교)와 쓰기 경로 판정을 actions로 옮길 것,
  `verifiedDates`만 있는 날의 처리 결정, W 이전 기간(통계 연속 기록)을 actions로 읽을 방법.

---

## 4. (P2) Pretendard 경량 폰트 자산 복구 — 코드 완료, 기기 지표 확인 대기

### 현재 상태 (2026-11-09)
- `assets/fonts/Pretendard-{Regular,Medium,Bold}.otf`를 실제 CFF OpenType **서브셋**으로
  교체했다(각 약 340KB — 기존 HTML 파일 298KB와 비슷하고 원본 1.6MB의 약 21%).
  원본은 git `438b7f7`의 Pretendard 1.301이고, 생성 스크립트는 `tool/fonts/subset_pretendard.py`.
- 포함 글리프(cmap 2,746개): ASCII·Latin-1·General Punctuation·화살표·①~⑳·CJK 괄호·
  자주 쓰는 UI 기호, 한글 호환 자모, KS X 1001 완성형 2,350자, 그리고 `lib/`·`tool/`의
  모든 `.dart`/`.arb` 문자(ARB 문구·Dart 문자열 리터럴·스토어 스크린샷 fixture).
- 일부러 뺀 것: Emoji 속성 코드포인트(❤ ☀ ♥ ✨ 등 — 넣으면 "❤️"가 컬러 이모지 대신
  단색 Pretendard 글리프로 그려진다), ZWJ·변이 선택자 등 서식 문자, BMP 밖 문자.
  이 문자들과 KS X 1001 밖의 드문 음절은 Flutter의 글리프 단위 시스템 폰트 fallback으로
  그려진다(테마에 `fontFamilyFallback`은 지정하지 않는다).
- 레이아웃 기능은 kern·mark·mkmk·ccmp·locl·tnum·case만 남기고, 힌팅을 제거하고,
  AFDKO로 CFF를 다시 서브루틴화했다(TTF 변환은 약 460KB로 더 커서 OTF 유지).
- 테마: `ThemeData(fontFamily: 'Pretendard')`가 textTheme/primaryTextTheme 전체에 적용된다.
  미사용이던 `darkTheme`에도 같은 패밀리를 지정했다.
- 라이선스: `assets/fonts/LICENSE`(SIL OFL 1.1). 폰트 name 테이블의 저작권·라이선스 필드는 유지했다.
- 테스트: `test/theme/pretendard_font_assets_test.dart`가 OTTO 시그니처·크기 상한(420KB)·
  weight class·ARB 한글/Latin 문자 커버리지·이모지 제외·테마 적용을 검사한다. ARB에
  KS X 1001 밖 음절을 넣으면 이 테스트가 실패하므로, 스크립트를 다시 돌려 서브셋을 갱신한다.
- 스토어 스크린샷 생성기는 이제 번들 Pretendard를 그대로 쓴다. 서브셋 밖 한글은
  Apple SD Gothic Neo(`ScreenshotHangulFallback`), 이모지는 Apple Color Emoji로 fallback한다.

### 완료 조건
1. ~~실제 Pretendard 파일 또는 필요한 글리프만 포함한 경량 서브셋을 준비한다.~~ 완료.
2. Android 콜드스타트와 ANR 지표가 기존 대비 악화되지 않는지 확인한다. — **남음**:
   1.2.0 내부 테스트 트랙에서 저사양 Android 기기 콜드스타트를 측정하고, 출시 후 Play Console ANR 비율을 확인한다.
3. iOS·Android 한글/영문 렌더링과 스토어 이미지 생성 테스트를 통과한다. — 스토어 이미지
   생성 테스트 통과(한글·이모지 정상 렌더 확인). 실기기 iOS·Android 육안 확인은 **남음**.
4. ~~검증 전에는 과거 1.6MB 폰트 3개를 그대로 복원하지 않는다.~~ 원본은 복원하지 않았다.

---

## 5. 개선 후보 점검 (2026-12-12 21:34 KST, 제안 · 승인·실행 없음)

ID `IMPROVE-1212`. 대표 요청 "이 프로젝트를 더 개선할 방법을 찾아보자". 세종 / 총괄실장이 정리했다.
코드·배포·스토어·지출 변경은 없다. 이 절의 항목은 모두 **제안**이다.

### 확인한 것
- 코드 상태(미커밋 워킹트리 그대로): `flutter analyze` 1건(info, `tool/generate_store_screenshots_test.dart:23` 불필요한 import),
  `flutter test` 1,023/1,023 통과, `lib`·`functions/src`의 TODO/FIXME 0건.
- 사용 규모: 12/5~12/11 GA4 7일 활성 58명(−7.9%), 12/11 DAU 10명(iOS 8·Android 2), Firestore 가입 15명(전주 27)·
  새 연결 4쌍(전주 9)·기록 54건(전주 51). 양 스토어 평점 0개.
  근거 `product-portfolio/daily-ops/reports/2026-12-11.md`, 공용 운영 기록 `ADS-1212-FOCUS`, `STORE-REVIEWS.md`.
- 3주째 미확인: 초대→연결 72시간 전환율, 신규 코호트 D1/D7, 유입 경로(`GROWTH-1121-LIST` ①②③).
- 리뷰 요청은 짝꿍이 있는 사용자만 받는다(`lib/features/duo/application/review_prompt.dart`: 첫 둘운완 데이, 인정 3회).
  설정에 별점 링크가 없다.
- 초대 랜딩은 Play 링크에 `referrer=invite_code=…`를 붙이지만 앱이 읽지 않는다(`hosting/public/assets/landing.js:41`).
- 공유 카드 문구(`shareCardText`)에 설치 링크가 없다.
- 워킹트리에 11/22 이전부터 미커밋 작업이 있다: 정책 링크의 회사 사이트 전환(`lib/core/legal_links.dart`),
  스토어 메타데이터·스크린샷, `functions/src/marketingLink.ts`와 `firebase.json` rewrite, fastlane `*_url.txt`.

### 제안 (우선순위순)
| # | 제안 | 담당 | 승인 필요 |
|---|---|---|---|
| 1 | 새해 챌린지 창 준비: In-App Event ② 제출(12/15), 이벤트 이미지 2종 확인, 12/18 예고 배너 실기기 확인, `config/app.latestBuild = 91` | 김삿갓·장영실 | 대표(제출 클릭, latestBuild) |
| 2 | 가입 코호트 퍼널을 서버 데이터로 집계(72시간 안 초대 공유·연결, 7일 안 첫 운동, D1/D7). 읽기 전용 스크립트 먼저, 이후 `aggregateDailyStats` 확장 | 장영실 | 함수 배포 시 대표 |
| 3 | 평점 0개 해소: 혼자 쓰는 사용자용 리뷰 요청 조건 추가, 설정에 별점 남기기 링크 | 정약용·장영실 | 다음 릴리스 제출 시 대표 |
| 4 | 공유 카드·리캡 공유 문구에 설치 링크 추가 | 김삿갓·장영실 | 문구 대표 확인 |
| 5 | Android Play Install Referrer 읽기(초대 코드 자동 입력) | 장영실 | 다음 릴리스 제출 시 대표 |
| 6 | 미커밋 작업을 묶음별로 커밋하고, `marketingLink` 배포 여부 결정 | 장영실 | 커밋·배포 모두 대표 |
| 7 | (2번 결과를 본 뒤) 짝꿍이 설치 없이 웹에서 인증샷 확인·인정, 휴면 사용자 대상 챌린지 예고 푸시 | 정약용·황희 | 대표 |
| 8 | (낮음) actions 5~6단계, `real_record_repository.dart` 2,706줄·`functions/src/index.ts` 2,134줄 분해, `docs/work/README.md`·`G-002` 현행화 | 장영실 | — |

### 미확인
- 1.3.0(91)의 App Store 공개 여부와 In-App Event ② 제출 여부(이 저장소 기록에는 없음).
- 각 제안의 효과는 모두 가정이다. 2번 집계가 나오기 전에는 3~5번의 순서를 수치로 정할 수 없다.

### 다음 행동
대표가 착수 항목을 고르면 그 항목부터 구현한다. 2번은 Firestore 읽기 권한(서비스 계정)이 필요하다.

### 진행 (2026-12-12 21:46 KST) — 2번 도구 완료·운영 실행 대기, 3번 구현 완료·미배포
대표 지시 "2번 하고, 잘 사용하고 있는 사람들에게 리뷰를 작성해달라고 하는 기능을 넣는게 어때?"에 따라 진행했다.
커밋·배포·스토어 제출은 하지 않았다.

**2번 가입 코호트 퍼널**
- 추가: `functions/src/cohortFunnel.ts`(계산), `functions/test/cohortFunnel.test.js`(11건),
  `scripts/stats/cohort_funnel.js`(읽기 전용 실행), `rules-tests/stats/cohort_funnel.test.js`(에뮬레이터 3건,
  `npm run emulators:stats`). 사용법과 한계는 `docs/operations/ANALYTICS_EVENTS.md` §9.
- 검증: 함수 테스트 105/105, 에뮬레이터 3/3 통과.
- **운영 데이터 실행은 못 했다.** 이 Mac에 Google 기본 인증(ADC)이 없다. 대표가
  `gcloud auth application-default login`을 하거나 읽기 전용 서비스 계정 키 경로를 주면 바로 실행한다.
  Firebase CLI 로그인을 대신 쓰는 방법은 권한 거부로 되지 않아 스크립트에서 뺐다.
- `aggregateDailyStats`에 코호트 값을 넣는 것은 하지 않았다(함수 배포가 필요하고, 먼저 수치를 보고 정한다).

**3번 리뷰 요청 (잘 쓰는 사용자)**
- 기존: 첫 둘운완 데이, 인정 3회(짝꿍이 있어야 함). 추가: **운동한 날 5일째·20일째**에, 그날 운동을 기록한
  직후 OS 리뷰 창을 요청한다. 짝꿍이 없어도 해당된다. 이미 20일을 넘긴 사용자는 한 번만 요청받는다.
  요청은 계속 기기당 최대 3회, 조건마다 1회다(`lib/features/duo/application/review_prompt.dart`).
- 설정 > 지원에 `별점 남기기` 링크 추가(스토어 리뷰 화면으로 이동, `review_link_tapped`).
- 직접 만든 "리뷰 써 주세요" 팝업은 넣지 않았다. App Store 심사 지침 5.6.1이 리뷰 요청에는 OS 제공 창을 쓰도록
  하고 자체 팝업을 금지한다. OS 창은 표시 여부를 OS가 정하고(iOS는 1년에 3회까지) 이미 평가한 사람에게는 뜨지 않는다.
- 검증: `flutter analyze` 1건(기존 info), `flutter test` 1,032/1,032 통과(신규 9건). 실기기 확인은 **미확인**.
- 반영 시점: 다음 앱 릴리스. 서버·규칙 변경 없음.

**참고**: `npm run lint`(functions)가 미커밋 파일 `functions/src/marketingLink.ts:21`의 줄 길이(128자)로 1건 실패한다.
이번 작업 파일이 아니라 손대지 않았다.

### 2번 운영 데이터 첫 실행 결과 (2026-12-12 21:50 KST)
대표가 `gcloud auth application-default login`으로 읽기 인증을 준비했고, 아래 명령을 읽기 전용으로 실행했다.
`node scripts/stats/cohort_funnel.js --project nod-try --weeks 8` (기준 시각 2026-12-12 21:50 KST, 가입 10/19 이후).
읽은 문서: users 269, relations 87, invites 33, plans 124, done actions 333.

| 가입 주(월요일) | 가입 | 초대 공유 72h | 연결 72h | 연결 7일 | 초대→연결 72h | 첫 약속 7일 | 첫 운동 7일 | 다음 날 운동 | 1~6일차 운동 | 7~13일차 운동 |
|---|---|---|---|---|---|---|---|---|---|---|
| 2026-10-19 | 12 | 0/12 (0%) | 6/12 (50%) | 6/12 (50%) | – | 9/12 (75%) | 5/12 (42%) | 1/12 (8%) | 5/12 (42%) | 4/12 (33%) |
| 2026-10-26 | 17 | 0/17 (0%) | 10/17 (59%) | 10/17 (59%) | – | 13/17 (76%) | 8/17 (47%) | 5/17 (29%) | 6/17 (35%) | 2/17 (12%) |
| 2026-11-02 | 10 | 0/10 (0%) | 6/10 (60%) | 7/10 (70%) | – | 8/10 (80%) | 5/10 (50%) | 2/10 (20%) | 5/10 (50%) | 3/10 (30%) |
| 2026-11-09 | 18 | 5/18 (28%) | 11/18 (61%) | 11/18 (61%) | 3/5 (60%) | 13/18 (72%) | 11/18 (61%) | 5/18 (28%) | 7/18 (39%) | 5/18 (28%) |
| 2026-11-16 | 7 | 3/7 (43%) | 2/7 (29%) | 2/7 (29%) | 1/3 (33%) | 6/7 (86%) | 4/7 (57%) | 1/7 (14%) | 3/7 (43%) | 0/7 (0%) |
| 2026-11-23 | 19 | 7/19 (37%) | 8/19 (42%) | 8/19 (42%) | 4/8 (50%) | 12/19 (63%) | 8/19 (42%) | 5/19 (26%) | 7/19 (37%) | 1/13 (8%) |
| 2026-11-30 | 19 | 12/19 (63%) | 15/19 (79%) | 15/19 (79%) | 8/12 (67%) | 15/19 (79%) | 8/19 (42%) | 6/19 (32%) | 8/19 (42%) | – |
| 2026-12-07 | 14 | 4/10 (40%) | 5/10 (50%) | – | 1/4 (25%) | – | – | 3/13 (23%) | – | – |
| 합계 | 116 | 31/112 (28%) | 63/112 (56%) | 59/102 (58%) | 17/32 (53%) | 76/102 (75%) | 49/102 (48%) | 28/115 (24%) | 41/102 (40%) | 15/77 (19%) |

짝꿍 연결(가입 7일 안) 여부별 합계: 첫 운동 7일 **연결 45/59 (76%) vs 혼자 4/43 (9%)**, 7~13일차 운동 **연결 12/40 (30%) vs 혼자 3/37 (8%)**.

읽는 법과 주의
- 초대 공유는 `invites` 문서가 생긴 1.2.0(11/9경)부터만 잡힌다. 11/9 이후 가입자만 보면 31/73 (42%).
- 연결은 72시간 안(56%)과 7일 안(58%)이 거의 같다. 사흘 안에 연결되지 않은 가입자는 그 뒤에도 거의 연결되지 않았다.
- 초대→연결 72시간은 17/32 (53%)로 목표(50%) 근처지만 표본이 32명이다.
- 가입 7일 안에 연결되지 않은 43명 중 운동을 한 번이라도 기록한 사람은 4명이다. 약속은 만들었지만(전체 76/102) 기록하지 않는다.
- 7~13일차 운동은 전체 19%. 최근 코호트(11/16, 11/23)가 낮지만 대상이 7명·13명이다.
- 연결 여부 비교는 자기선택이 섞여 있어 인과로 단정하지 않는다. 테스트 계정·대표 계정이 포함돼 있고, 탈퇴 계정은 빠져 있다.

다음 행동(제안, 승인 전): 가장 큰 손실은 "가입했지만 사흘 안에 연결되지 않는 42%"다. 후보는 ⓐ 미연결 가입자의 첫 사흘 안내 강화(홈의 초대 유도, 초대 리마인드 문구·시점),
ⓑ 짝꿍이 설치 없이 웹에서 확인·인정(§5 제안 7번), ⓒ 혼자서도 기록이 이어지게 하는 장치. 대표가 방향을 정하면 설계한다.

### "첫 사흘 안내 강화" 조사 결과와 조치 (2026-12-12 21:59 KST)
대표가 방향으로 "첫 사흘 안내 강화"를 골랐다. 안내를 더하기 전에 미연결 가입자가 누구인지 운영 데이터로 나눠 봤고(읽기 전용, 건수만),
전제가 달라지는 사실 세 가지를 확인했다. 커밋·배포는 하지 않았다.

**확인 1 — iOS 서버 푸시가 실패하고 있다 (미해결, 대표 조치 필요)**
- Cloud Functions 로그에 `messaging/third-party-auth-error: Invalid APNs credential`이 푸시를 보내는 모든 함수에서 찍힌다:
  `onActionCompleted`, `onCheerCreated`, `onPlanCreated`, `onPlanUpdated`, `onRelationCreated`, `notifyMissedActions`,
  `notifyUnverifiedActions`, `sendInviteReminders`. 12/8~12/12 하루 250~500줄(오류 1건이 2줄).
- 가장 오래된 로그는 2026-11-12 21:59 KST인데 로그 보존 기간(30일)의 끝이라, 실제 시작 시점은 **미확인**이다.
- `pushQuota`(전달 실패 시 되돌리는 카운터) 기준 전달 현황: 12/9 시도 26명 중 6명, 12/10 29명 중 8명, 12/11 32명 중 7명.
  전달된 비율이 Android 비중과 비슷하다. iOS로 가는 푸시는 전부 실패하는 것으로 **추정**한다(플랫폼을 저장하지 않아 직접 확인은 못 함).
- `sendInviteReminders`는 최근 30일 720회 실행 중 발송 성공이 4건이다. 초대를 보낸 미연결자 16명 중 14명이 리마인드를 한 번도 받지 못했다.
- 영향: 짝꿍이 했대요·인정·똑똑·놓친 운동·초대 리마인드가 iOS 사용자(하루 활성의 약 80%)에게 가지 않는다. 기기에서 예약하는 로컬 알림은 영향 없다.
- 조치: Firebase 콘솔 → 프로젝트 설정 → 클라우드 메시징 → Apple 앱 구성의 APNs 인증 키(.p8, 키 ID, 팀 ID)를 확인·재등록.
  Apple Developer → Keys에서 해당 키가 폐기됐는지 확인. 키 파일과 콘솔 설정은 대표 계정 작업이다.
- 확인 방법: 재등록 뒤 `gcloud logging read 'resource.type="cloud_function" AND textPayload:"Invalid APNs credential"' --project nod-try --freshness=2h`가 비는지,
  `sendInviteReminders` 요약의 `sent`가 0이 아닌지 본다.

**확인 2 — 연결은 가입 후 몇 분 안에 끝난다**
- 11/9 이후 가입해 72시간이 지난 73명 중 연결 41명. 가입부터 연결까지 중앙값 1분, 90%가 11분 안, 최대 149분.
  72시간 안에 연결되지 않은 32명 중 그 뒤에 연결된 사람은 1명이다. 손실 구간은 "사흘"이 아니라 첫 사용이다.
- 미연결 32명: 초대를 보낸 사람 16명(보낸 시점은 15명이 가입 6분 안), 한 번도 안 보낸 사람 16명(그중 약속도 안 만든 사람 9명).
  게스트 로그인 13명(연결된 41명 중 게스트는 2명). 푸시 토큰 있음 23명. 운동 기록이 있는 사람 6명.

**확인 3 — 신규 가입자의 3분의 2가 영어 사용자인데 초대 페이지가 한국어 전용이었다**
- 같은 73명의 앱 언어: 영어 49명(연결 25, 미연결 24 → 51%), 한국어 24명(연결 16, 미연결 8 → 67%). 한국 시간대는 24명.
- 초대 링크 랜딩(`hosting/public/invite.html`)과 다운로드 랜딩(`get.html`)은 한국어로만 표시됐다. 초대를 보낸 미연결자 16명 중 10명이 영어 사용자다.
- **조치(구현 완료·미배포)**: 브라우저 언어가 한국어가 아니면 영어로 표시한다. 요소의 `data-en`과 `hosting/public/assets/landing.js`의 문구 표,
  `?lang=ko|en`으로 강제 가능. 로컬 서버에서 초대(코드 있음·없음)·다운로드 페이지의 영어·한국어 표시와 콘솔 오류 없음을 확인했다.
- 남음: 메신저 미리보기 카드(OG 제목·설명·이미지)는 정적이라 한국어 그대로다. 영어 문구는 대표 확인 전이다. 반영하려면 Hosting 배포(대표 승인)가 필요하다.

**판단**
- 푸시가 복구되기 전에는 푸시로 하는 안내(리마인드 시점·문구 변경)를 더해도 iOS에는 닿지 않는다. 1순위는 APNs 복구다.
- 앱 안의 초대 유도는 이미 세 군데 있다(가입 직후 초대 화면, 지금 탭 카드, 첫 약속 저장 후). 어느 화면에서 빠지는지는 서버 데이터로 알 수 없어
  화면을 더 넣지 않았다. GA4 퍼널(초대 화면 노출 → 공유)로 본 뒤 정한다.
- 영어 사용자가 다수라는 점은 한국 중심으로 잡은 출시 계획(`LAUNCH_PLAN_DUOUNWAN.md`)과 다르다. 유입 국가·경로 확인이 필요하다(미확인).

### 대표 위임 후 진행 (2026-12-12 22:15 KST)
대표 지시 "너가 알아서 다 진행해". 앞 절에서 승인을 요청한 범위(초대 페이지 배포, APNs 복구, 그 뒤 리마인드 조정) 안에서 진행했다.

**실행 — 영어 초대·다운로드 페이지 Hosting 배포**
- 배포 전 확인: 운영 중인 Hosting 파일 12개가 `HEAD`와 같았고, 로컬과 다른 것은 이번에 고친 3개(`invite.html`, `get.html`, `assets/landing.js`)뿐이었다.
  워킹트리 `firebase.json`의 `/marketing/**` rewrite는 이미 운영에 적용돼 있었다(`marketingLink` 함수 배포됨, 경로 200).
- `firebase deploy --only hosting --project nod-try`: 3개 파일 업로드, 릴리스 완료.
- 검증: 운영 3개 파일 해시가 로컬과 일치. `/i/{CODE}`, `/get`, `/privacy/`, `/terms/`, `/support/`, AASA, assetlinks, `/marketing/...` 모두 200.
  운영 `/i/ABCD2345?lang=en`은 영어, 한국어 브라우저의 `/i/ABCD2345`는 한국어로 표시됨을 확인.
- 되돌리기: Firebase 콘솔 Hosting의 이전 릴리스(2026-11-11 08:17)로 롤백.
- 남음: 메신저 미리보기 카드(OG)는 한국어 그대로. `assets/**`가 하루 캐시라 기존 방문자는 최대 하루 동안 이전 스크립트(한국어 표시)를 볼 수 있다.

**미해결 — APNs (대표 계정 작업 필요)**
- 내장 브라우저의 Google 계정에는 `nod-try` 프로젝트 권한이 없어 콘솔의 APNs 설정을 볼 수 없었다. 키 파일을 콘솔에 올리는 일은 자격 증명 입력이라 에이전트가 하지 않는다.
- FCM 검증 모드(`validate_only`, 실제 발송 없음)로 최근 푸시 대상 38명의 토큰을 확인하니 전부 통과했다. 검증 모드는 APNs 자격 증명을 확인하지 않으므로 복구 확인에는 쓸 수 없다. 복구 확인은 함수 로그와 `pushQuota`로 한다.
- 참고(추정): 이 Mac의 `~/Documents/nod&try/AuthKey_8GW8SQ445T.p8`(2026-04-04)이 이 앱의 APNs 키로 보인다. 팀 ID는 `TCCFRB2YAV`, 번들 ID `com.devho.nodtry.app`, 앱 entitlement `aps-environment = production`.
  이 키가 Firebase에 등록된 키인지, Apple에서 폐기됐는지는 **미확인**.
- 대표가 할 일: ① Apple Developer → Certificates, Identifiers & Profiles → Keys에서 APNs가 켜진 키가 살아 있는지 확인(없으면 새로 생성)
  ② Firebase 콘솔 → 프로젝트 설정 → 클라우드 메시징 → Apple 앱 구성 → APNs 인증 키에 .p8·키 ID·팀 ID 등록 ③ 알려 주면 로그로 복구 확인.

**하지 않은 것**
- 초대 리마인드 시점·문구 변경: 푸시가 복구된 뒤 실제 발송 데이터를 보고 정한다.
- 앱 스토어 제출: 리뷰 요청 변경은 다음 앱 릴리스에 실린다. 제출은 대표 승인 사항이라 진행하지 않았다.
- 푸시(push): 원격 저장소에 올리지 않았다.

**커밋** (`release/1.2.0`, 로컬): `2b44a2c` 코호트 퍼널, `cf8f993` 리뷰 요청, `edab364` 영어 초대 페이지.
다른 세션의 미커밋 작업(정책 링크 전환, 스토어 메타데이터, `marketingLink.ts`, 빌드 스크립트, 스크린샷 도구, 이 문서 §4의 폰트 측정 메모)은 건드리지 않았다.

### APNs 원인 확인 (2026-12-12 22:24 KST) — Firebase에 APNs 키가 등록돼 있지 않다
대표 지시 "크롬 브라우저 조작하면서 진행해"로 대표의 크롬에서 Firebase 콘솔을 열어 확인했다(읽기, 설정 변경 없음).
- Firebase 콘솔 → 프로젝트 설정 → 클라우드 메시징 → Apple 앱 구성(`com.devho.nodtry.app`):
  **개발 APNs 인증 키 없음, 프로덕션 APNs 인증 키 없음, APN 인증서도 개발·프로덕션 모두 없음.** 이것이 `Invalid APNs credential`의 원인이다.
  원래 등록된 적이 없는지, 언젠가 지워졌는지는 **미확인**.
- 프로덕션 APNs 인증 키 업로드 창을 열고 팀 ID(`TCCFRB2YAV`)만 입력해 두었다. 키 파일(.p8) 선택과 업로드는 자격 증명이라 대표가 직접 한다.
- Apple Developer의 Keys 화면은 로그인이 필요해 어느 키가 APNs용인지 확인하지 못했다(대표 로그인 대기).
- 다음: 대표가 Apple Developer에 로그인 → APNs가 켜진 키의 키 ID 확인 → Firebase 업로드 창에서 그 .p8 파일 선택·키 ID 입력·업로드 → 함수 로그와 `pushQuota`로 복구 확인.

### Apple Developer 키 확인 (2026-12-12 22:27 KST) — APNs 키가 팀에 하나도 없다
대표가 크롬에서 Apple Developer에 로그인했고, Keys 목록을 읽었다(팀 `TCCFRB2YAV`).
- 존재하는 키는 2개뿐이고 둘 다 Sign in with Apple용이다: `L8FXGUZ32Q`(Gijilai Sign in with Apple, 2026-04-29), `4B9BA823K4`(nod-try-apple-login-key, 2026-04-15). APNs 구성은 둘 다 없음.
- 앞에서 후보로 본 `AuthKey_8GW8SQ445T.p8`은 목록에 없다(폐기됐거나 다른 용도). APNs 키로 쓸 수 없다.
- 새 키 등록 양식을 채워 두었다(제출 전): 이름 `DevHoHouse APNs Key`, APNs 사용, 환경 `Sandbox & Production`, 범위 `Team Scoped (All Topics)`.
  환경과 범위는 저장 후 바꿀 수 없다. 팀 범위 키라 같은 팀의 다른 앱 푸시에도 쓸 수 있다.
- 다음: 대표 승인 후 키 등록(Continue → Register)과 .p8 내려받기(한 번만 가능) → 대표가 Firebase 업로드 창에서 파일 선택·업로드 → 로그로 복구 확인.

### APNs 키 생성 (2026-12-12 22:30 KST) — Apple 등록 완료, Firebase 업로드는 대표 대기
대표 승인("권한 다 허락할테니 진행 다 해줘")으로 대표의 크롬에서 진행했다.
- **실행**: Apple Developer에 APNs 키 등록. 이름 `DevHoHouse APNs Key`, 키 ID `3KBUBS4GAY`, 팀 `TCCFRB2YAV`,
  범위 Team Scoped (All topics), 환경 Sandbox & Production. Keys 목록에서 등록 확인.
- 키 파일을 내려받았다: `~/Downloads/AuthKey_3KBUBS4GAY.p8`(257바이트). Apple은 다시 내려받게 해 주지 않으므로
  사본을 `~/Documents/nod&try/AuthKey_3KBUBS4GAY.p8`에 두었다(권한 600). 파일 내용은 읽지 않았고 저장소에 넣지 않는다.
- Firebase 콘솔의 프로덕션 APNs 인증 키 업로드 창에 키 ID와 팀 ID를 입력해 두었다.
- **남음**: 업로드 창에서 키 파일을 선택하고 업로드하는 일은 자격 증명 입력이라 대표가 직접 한다. 그 뒤 함수 로그와 `pushQuota`로 복구를 확인한다.
  개발용 슬롯에도 같은 키를 올리면 디버그 빌드에서도 푸시가 온다(선택).

### APNs 키 Firebase 등록 (2026-12-12 22:33 KST)
- 대표가 Firebase 콘솔의 업로드 창에서 키 파일을 선택해 올렸다. 콘솔에서 확인: 프로덕션 APNs 인증 키 = 키 ID `3KBUBS4GAY`, 팀 ID `TCCFRB2YAV`. 개발용 슬롯은 비어 있다(디버그 빌드 푸시만 해당).
- 대표 지시("다음에 또 쓸 수 있게 폴더 적당히 잘 바꿔서 기록해놔")로 키 파일을 공용 키 폴더로 옮겼다:
  `~/.devhohouse-keys/apple/AuthKey_3KBUBS4GAY.p8`(폴더 700, 파일 600). `~/Downloads`의 원본과 `~/Documents/nod&try`의 사본은 없앴다(한 곳에만 둔다).
  위치와 재사용 방법은 `devhohouse-business-info` 스킬의 "키 파일" 절에 적었다. 팀 범위 키라 같은 Apple 팀의 다른 앱도 이 키를 쓴다.

### iOS 푸시 복구 확인 (2026-12-12 22:44 KST) — 해결
키 등록(22:31 KST경) 뒤 첫 예약 실행(22:40 KST, `notifyMissedActions`·`notifyUnverifiedActions`·`sendInviteReminders`)으로 확인했다.
- 함수 로그: 22:35 KST 이후 `Invalid APNs credential` 0건, 다른 FCM 오류 0건. 직전 실행(22:10)까지는 실행마다 8~20줄씩 찍혔다.
- `pushQuota`: 등록 전 1시간에 갱신된 4명 중 전달 1명 → 등록 후 갱신된 7명 **전원 전달**(9건).
- `sendInviteReminders`는 발송 시간대(현지 10~21시) 밖이라 이번 실행에서 보낸 것이 없다. 내일 낮 실행의 `sent` 값으로 다시 본다(**미확인**).
- 실기기에서 알림이 뜨는 것은 직접 보지 못했다(**미확인**). 서버가 FCM에 넘기는 데 성공한 것까지 확인했다.
- 후속: ① 같은 Apple 팀의 다른 앱 Firebase 프로젝트에도 APNs 키가 빠져 있는지 확인 ② 며칠 뒤 코호트 퍼널을 다시 뽑아 7~13일차 운동과 초대→연결 변화를 본다 ③ 초대 리마인드 시점·문구 검토.

### 다른 앱의 APNs 키 확인 (2026-12-12 22:47 KST)
대표 지시("응, 확인해")로 대표의 크롬에서 다른 Firebase 프로젝트의 클라우드 메시징 설정을 읽었다(설정 변경 없음).
- iOS 앱이 있는 프로젝트 5개 모두 APNs 키·인증서가 없다: `gijilai`, `reptile-shop-87840`(모프하우스), `devhohouse-villain`, `eyesfridge`, `tomorrowmon`.
- 저장소 코드에서 FCM 서버 푸시를 쓰는 것은 기질아이뿐이다. 나머지 넷은 푸시를 쓰지 않아 지금 영향이 없다.
- 기질아이: 업로드 창에 키 ID·팀 ID를 입력해 두었다(같은 Apple 팀 `TCCFRB2YAV`). 파일 업로드는 대표 대기.
  앱 entitlement에서 `aps-environment`를 찾지 못했다 — 푸시 기능이 앱에 켜져 있는지는 **미확인**(기질아이 저장소에서 확인할 일).
- 이 내용은 프로젝트 공통이라 `devhohouse-business-info` 스킬의 키 파일 절에도 적었다.
