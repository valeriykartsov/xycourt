# XYCourt · первый запуск на Mac

Стартовый проект для iPhone, SwiftUI, iOS 17+. В нём одна комбинация из прототипа v8. Приложение читает локальный JSON, вычисляет состояние площадки после каждого шага и показывает его на полном корте. Ползунок запоминает выбранный шаг демо через AppStorage.

Это каркас для разработки. Жесты, линии, анимация, журнал, плейбук, сохранение документов и экспорт есть в HTML-референсе. Их реализация в Swift предстоит. Доска использует IBM Plex Mono и палитры v8. Меню «Оформление» переключает светлую и тёмную темы и пять акцентов на время сеанса. Сервер, Docker, API-ключи и менеджер зависимостей для запуска не нужны.

## Открыть и проверить

1. Распакуй архив в постоянную папку разработки. Открой XYCourt.xcodeproj в полном Xcode с установленным iOS Simulator. Выбери схему XYCourt и доступный iPhone с iOS 17 или новее.
2. Нажми ⌘R. В «Выходе из прессинга» передвинь ползунок на 1/6, затем на 2/6. На втором шаге появится подпись «Групповое действие», мяч перейдёт от №1 к №4. На 4/6 мяч у №3. Перезапусти приложение и проверь выбранный шаг.
3. Нажми ⌘U. В схеме подключены два XCTest для групповых действий. Результат стартовой проверки записан в BACKLOG.md.
4. Для реального iPhone в Signing & Capabilities выбери свою Team и замени временный com.example.XYCourt уникальным идентификатором. Для начала удобно использовать симулятор.
5. В локальном Codex открой ту же папку, где лежат AGENTS.md и XYCourt.xcodeproj. Вставь первый запрос из CODEX-START.md. Граница каждой следующей задачи — выбранный тобой проверяемый результат.

## Терминал

Из корня проекта выполняй по одной команде.

~~~sh
xcode-select -p
xcodebuild -version
xcodebuild -list -project XYCourt.xcodeproj
xcodebuild -showdestinations -project XYCourt.xcodeproj -scheme XYCourt
xcodebuild -project XYCourt.xcodeproj -scheme XYCourt -destination 'generic/platform=iOS Simulator' build
~~~

Для тестов подставь ID доступного симулятора из showdestinations.

~~~sh
xcodebuild -project XYCourt.xcodeproj -scheme XYCourt -destination 'platform=iOS Simulator,id=YOUR-UDID' test
~~~

Если выбран CommandLineTools, в Xcode → Settings → Locations выбери установленный Xcode. Если устройств нет, установи среду iOS в Settings → Components. При ошибке сохрани полный текст первой ошибки и команду для разбора в Codex.

## Зафиксировать исходную версию

Если это отдельная новая папка вне существующего репозитория, выполни git init. Затем проверь состав первого коммита.

~~~sh
git status --short
git add .gitignore AGENTS.md README.md CODEX-START.md PRODUCT.md XYCourt.xcodeproj XYCourt XYCourtTests docs reference Licenses
git diff --cached --stat
git commit -m "Start XYCourt iOS project with v8 reference"
~~~

## Первая практика руками

Поставь breakpoint в `Frame.applying` на `return next` и перезапусти приложение. В первом вызове сравни `self.owner` и `next.owner` в Variables. В консоли LLDB попробуй `po next.players[4]`. Убери breakpoint и выбери 2/6. Ползунок выбирает уже вычисленный кадр.

Проверь гипотезу «порядок участников группы не влияет на результат». В PressBreak.json переставь внутри первой группы пас в начало массива. Запусти тесты, сравни кадр 2/6 и посмотри git diff. Верни исходный порядок вручную. Так ты проверишь, что одновременность задана моделью данных.

Учебные HTML храни в локальной папке `learning/`, которую Git игнорирует. Начинай имя файла с двухзначного номера задачи из `BACKLOG.md` и добавляй короткое описание через дефис. Например, `learning/01-press-break-step.html` показывает первые два кадра «Выхода из прессинга».
