# Crashlytics 켜기 (Xcode·콘솔에서 직접 할 일)

코드(`Virdie/iOS/CrashReport.swift`)는 이미 들어가 있고, 패키지를 연결하기 전에는 아무 일도 하지 않습니다.
아래 순서대로 하면 TestFlight·App Store 빌드에서만 오류 보고가 켜집니다 (개발 빌드는 꺼짐).

1. **패키지 연결** — Xcode → 프로젝트 → `Virdie` 타깃 → General → Frameworks, Libraries…
   → `+` → `firebase-ios-sdk` 의 **FirebaseCrashlytics** 추가 (위젯·워치 타깃에는 추가하지 않음)
2. **dSYM 업로드 스크립트** — `Virdie` 타깃 → Build Phases → `+` → New Run Script Phase,
   맨 마지막에 두고 아래 내용 입력
   ```sh
   "${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
   ```
   Input Files 에 다음 5줄 추가
   ```
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/${PRODUCT_NAME}
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Info.plist
   $(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/GoogleService-Info.plist
   $(TARGET_BUILD_DIR)/$(EXECUTABLE_PATH)
   ```
   - Build Settings → Debug Information Format 이 Release 에서 **DWARF with dSYM File** 인지 확인
   - 스크립트가 sandbox 오류로 실패하면 Build Settings → User Script Sandboxing 을 No 로
   - 경로·입력 파일은 Firebase 공식 문서(Crashlytics → iOS 시작하기)와 한 번 대조해 주세요
3. **콘솔** — Firebase 콘솔 → Crashlytics → 시작하기. 첫 보고가 들어와야 대시보드가 열림
   (Release 로 빌드한 앱을 켜고, 한 번 끈 뒤 다시 켜면 전송)
4. **App Store 개인정보 라벨** — App Store Connect → 앱 개인정보 → "진단 → 충돌 데이터"(앱 기능·분석 목적, 사용자와 연결 안 함) 추가

## 무엇을 보내나
- 앱이 죽었을 때의 스택(기기 모델·OS 버전 포함, Crashlytics 기본값)
- 같이 기록하기 동기화 묶음(batch)이 서버에서 거절됐을 때의 오류 (`where: sync.push`)
- 이름·위치·스코어·로그인 uid 는 보내지 않음 (`setUserID` 를 쓰지 않음)
