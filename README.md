# Dimipay Kiosk (2.0)

디미페이 2.0 무인 결제 키오스크

## Docs

- Kiosk API: <https://dev-next.dimipay.io/docs/kiosk>
- Backend: <https://github.com/dimipay/dimipay-back-v2>
- Design Kit: <https://github.com/dimipay/dimipay_design_kit>

## Flutter & GetX

Flutter로 화면을 구성하고 GetX로 상태, 의존성 및 라우팅을 관리합니다. 공통 색상과 타이포그래피는 `dimipay_design_kit`을 사용합니다.

| Directory | Description |
| --- | --- |
| `lib/app/pages/` | 화면과 컨트롤러, 바인딩을 관리합니다. |
| `lib/app/services/` | 기능별 서비스와 데이터 접근 로직을 관리합니다. |
| `lib/app/provider/` | API 통신을 처리합니다. |
| `lib/app/routes/` | 페이지와 라우트를 정의합니다. |
| `lib/app/core/` | 초기화, 테마 및 공통 유틸리티를 관리합니다. |
| `lib/app/widgets/` | 공통 위젯을 관리합니다. |

## Setup

Dart SDK 범위는 `pubspec.yaml`에 지정된 `>=3.2.3 <4.0.0`입니다. 이 범위를 지원하는 Flutter SDK를 사용합니다.

실행 전 `env/.env`에 로깅에 사용하는 `AXIOM_API_TOKEN`과 `AXIOM_DATASET_NAME`을 준비합니다. API 연결과 기기 인증은 `lib/app/provider/`와 `lib/app/services/auth/`를 참고합니다.

> [!NOTE]
> 환경 설정값은 프로젝트 담당자에게 확인합니다. 실제 인증 정보와 비밀값은 저장소에 커밋하지 않습니다.

```sh
flutter pub get
flutter run
```

## Test

`test/widget_test.dart`에 기본 위젯 테스트가 있습니다.

> [!NOTE]
> 실제 결제, 카메라 및 바코드 입력은 연결된 테스트 기기와 테스트 환경에서 별도로 확인해야 합니다.

## Scripts

### Start

| Script | Description |
| --- | --- |
| `flutter pub get` | 의존성을 설치합니다. |
| `flutter run` | 연결된 기기에서 애플리케이션을 실행합니다. |

### Lint

| Script | Description |
| --- | --- |
| `flutter analyze` | Dart 코드를 정적 분석합니다. |
| `dart format .` | Dart 코드 형식을 정리합니다. |

### Code generation

| Script | Description |
| --- | --- |
| `dart run build_runner build --delete-conflicting-outputs` | 모델의 생성 코드를 갱신합니다. |

### Test

| Script | Description |
| --- | --- |
| `flutter test` | 전체 테스트를 실행합니다. |

## Credits

Thanks to all teammates of Dimipay.

- Email: hayward_kim@dimigo.hs.kr
- Phone: +821097063115
