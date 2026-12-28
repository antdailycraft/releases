# 앱 다운로드

공식 앱 설치 파일과 업데이트 정보를 제공합니다.

| 앱 | 소개·설치 | 설치 파일 |
| --- | --- | --- |
| 메모빈 | [메모빈 안내](memobin/README.md) | [GitHub 릴리스](https://github.com/antdailycraft/releases/releases) |

메모빈 최신 정식 버전은 [0.11.4](https://github.com/antdailycraft/releases/releases/tag/memobin-v0.11.4)입니다 (2026-12-28). 정식 버전은 stable, 테스트 버전은 beta 채널로 제공합니다. 알파는 Google Drive 전용이며 이 허브에 게시하지 않습니다.

전체 앱 목록: [apps.json](apps.json). 새 앱 추가: [templates/app](templates/app/README.md).

## 배포 담당자

PowerShell, git, 로그인된 GitHub CLI(`gh auth login`)가 필요합니다. 토큰은 파일에 저장하지 않습니다.

```powershell
./scripts/publish.ps1 -App memobin -Version 0.12.0 -Channel stable -MakeDir C:/build/out/make -Notes C:/build/notes.md -DryRun
./scripts/publish.ps1 -App memobin -Version 0.13.0-beta.1 -Channel beta -MakeDir C:/build/out/make -DryRun
```

검증 후 `-DryRun`을 빼면 릴리스 생성·자산 업로드, 피드·노트·앱 목록 갱신, main 커밋·푸시를 실행합니다. DryRun은 로컬 파일과 원격 상태를 변경하지 않습니다. make 경로에는 RELEASES 하나와 같은 폴더의 설치 EXE·참조 nupkg가 있어야 합니다. 패키지 버전과 SHA1·크기를 검사합니다.

설치 파일과 nupkg는 GitHub 릴리스 자산으로만 올립니다. 태그는 `<app>-v<버전>`이며 beta는 프리릴리스입니다. 업로드 도중 실패하면 draft 릴리스를 확인하여 정리한 뒤 재실행하세요. 공개 후 git 단계가 실패하면 태그를 다시 만들지 말고 피드·노트·목록 커밋을 복구하세요.

피드 주소: `https://blog.aidaon.com/releases/<app>/update/<stable|beta>/win32/x64/RELEASES`. Squirrel 클라이언트에는 마지막 `RELEASES`를 제외한 디렉터리 주소를 지정합니다. 첫 릴리스 전에는 피드가 존재하지 않습니다.
