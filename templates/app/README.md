![앱 캐릭터](assets/character.png)

# 새 앱 이름

이 폴더를 루트의 `<app-id>/`로 복사하세요. app.json의 id·이름·아이콘을 바꾸고 assets/character.png에 그림을 추가하세요. 소개와 이미지 링크도 변경하세요.

루트 README.md와 apps.json에 앱을 등록하세요. 최신 버전은 첫 배포 전 null입니다. 피드는 `https://blog.aidaon.com/releases/<app-id>/update/<channel>/win32/x64/RELEASES`입니다.

설치 파일은 git에 넣지 않고 publish.ps1로 GitHub 릴리스에 업로드합니다. 현재 Windows x64와 stable/beta를 지원합니다.
