# EndlessNet Client UI

## Статистика устройств

«Пинг» и «Потери проб» поступают от Client одним снимком выбранного Direct/Relay.
Потери показывают долю таймаутов и их число среди завершённых шифрованных
round-trip проверок до пира. Повтор одного запроса не является новой проверкой.
При смене пути или канала начинается новая выборка; до результатов видно
«Нет замеров». Это показатель служебных проверок, а не потерь всего трафика.
«Пинг из UI» — отдельный ICMP, который не меняет эти счётчики.
Обычный фоновый опрос не переводит подтверждённое присутствие в «Неизвестно»;
смена контекста/карты и настоящий отказ чтения по-прежнему отзывают подтверждение.

Общий брендбук и библиотека компонентов Admin + Client UI находятся в
[packages/endlessnet_ui](packages/endlessnet_ui/README.md). Это единый producer;
подключение приложений по опубликованному exact Git source выполняется отдельно.
Functional и component design tests библиотеки запускаются раздельно:
`go run ./scripts/ci library` и
`go run ./scripts/ci library --design`.

Windows11 x64: установите единый MSI и запустите EndlessNet из меню «Пуск».
Он содержит Flutter UI, Client как фоновую службу, CLI и необходимые библиотеки.
Графическое приложение запускается командой PowerShell
`& 'C:\Program Files\EndlessNet\EndlessNet.exe'`.
В едином установщике консольный `endlessnet.exe` находится в подпапке `cli`,
которая добавляется в `PATH`; имена GUI и CLI не конфликтуют в Windows.
При добавлении UI к установленному Client сохраняются identity, регистрация и
настройки службы. Общий сервер — `https://endlessnet.ru`, ручные JSON не нужны.
UI обнаруживает текущий runtime через защищённые machine settings и OS-auth pipe;
ключи, маршруты и сеансы остаются у службы. «Войти и подключить компьютер» запускает
существующий Client enrollment, показывает ссылку/ожидание/исход и после подтверждения
однократно отправляет Connect. Уже зарегистрированный клиент управляется кнопками
«Подключить»/«Отключить». После локального применения и подтверждения объявления
адреса показано «Туннель готов». Под каждой записью удалённого устройства
отображается Direct, Relay или «Нет подтверждённого пути». Закрытие UI не
отключает службу.
Если сессия пользователя истекла, «Войти снова» открывает отдельное подтверждение
тем же пользователем. Исходный запрос восстанавливается после закрытия UI;
повторной регистрации устройства не происходит. Успешный вход и фактическое
соединение показаны отдельно. Неизвестный результат обновления доступа Node
требует проверки владельцем сервиса и не исправляется повторным входом.
Технический запуск `--config <absolute path> --runtime-instance <absolute path>`
сохранён для явной конфигурации; обычный запуск без аргументов использует Windows
Known Folder ProgramData и native admin-authority reader. DLL берётся рядом с EXE,
config не переопределяет её или compiled contract digest.

Панель подключения005 использует тот же Client SDK и authenticated channel:
показывает intent, локальное применение, Direct-путь, собственный адрес EndlessNet,
offline-ограничения и ошибки/следующий шаг. Работа приложения второго устройства
проверяется отдельно. Connect/Disconnect выполняются по явному действию с CAS
instance/revision и сроками30s/10s. ACK, stale или timeout приводят к чтению status,
без автоматического повторения команды. Unknown/partial cleanup не считается
успешным отключением. Poll interval/read timeout берутся из existing config.
Возврат окна из background инвалидирует прежний read и запрашивает fresh status;
late ответы прежнего профиля/runtime не меняют экран. Закрытие UI не отправляет
Disconnect и не владеет lifetime daemon. Ключи, grants и OS settings UI не получает.

## Проверки

Flutter 3.47.7, revision `abaf9c523780a608bd46686fd5e53740a07077f8`, Dart 3.13.5.
Зависимости закреплены в [lockfile](app/pubspec.lock), профиль —
[.ci/profile.json](.ci/profile.json).

`endlessnet_client_api` получается из `https://github.com/endless-net/client.git`,
revision `4314a1a5d2b9d4dde1e25a23b38e2c153d0abd8e` опубликованного `api/v0.22.0`,
package path `api/dart`. Manifest и lockfile закрепляют remote Git source без
соседнего checkout или `dependency_overrides`. Разрешение зависимости не означает
реализации IPC, consent или другой runtime-интеграции. Версия Dart package `0.0.0`
принадлежит producer и не заменяет независимый API tag.

```bash
go run ./scripts/ci check
```

Команда проверяет pin SDK, locked dependencies, Dart format и Flutter analyze.
Declared unit tests проверяют controller, generated RPC adapter и widget-панель;
publisher fixtures — границы выпуска/архивов. Используются memory Client/store
и injected browser callback: они не доказывают Windows IPC/disk durability или
установленную Client/UI pair. Integration/E2E не запускаются.

## Native сборки

Каждая команда выполняется на соответствующей ОС:

```bash
go run ./scripts/ci build --target linux-amd64
go run ./scripts/ci build --target darwin-amd64
go run ./scripts/ci build --target darwin-arm64
go run ./scripts/ci build --target windows-amd64
go run ./scripts/ci build --target android-universal
```

Linux baseline — Ubuntu 26.04 с clang, cmake, ninja, pkg-config, GTK3 и C++ headers.
Windows требует Visual Studio Desktop development with C++. Windows PE и Linux ELF проверяются по headers.
Для Android перед сборкой выполните `bash app/native/android/build.sh` на Linux с Android NDK r28c.
Для macOS выберите `darwin-amd64` на Intel или `darwin-arm64` на Apple Silicon.
Сборка проверяет архитектуру через `lipo` и упаковывает приложение `.app`
вместе с библиотеками и ресурсами. Установите службу из архива Client той же
архитектуры командой `bash install.sh` от своего пользователя macOS.
Запустите `endlessnet_client_ui.app`, подтвердите вход в браузере и проверьте
состояние соединения. Приложение использует Unix-сокет службы, проверяет
UID сервера, версию IPC и контракт. Это сборка для прямой установки вне
App Store. Подпись Developer ID и нотариализация в неё не входят.

Выходы находятся в `.artifacts/`: архив, SHA256 и source/tool identity.
Наличие локальных изменений записывается в identity; такой архив нельзя опубликовать.
Web и iOS не входят в матрицу. Сборка не доказывает runtime-поведение ОС.

Tracked plugin registrants используют LF по `.gitattributes`, как Flutter generator.
Это исключает ложный modified status после Windows checkout с `core.autocrlf=true`.
Содержательные изменения исходников по-прежнему блокируют CI build и publisher.

## CI и выпуск

Автономный public workflow не читает Service Kit и приватный workspace.
GitHub-hosted runners собирают Windows amd64, Linux amd64, macOS amd64 и arm64,
а также Android для двух ABI.
Branch, PR и manual validation сохраняют только Actions artifacts.

Push обычного `v0.MINOR.PATCH` после checks и всех native builds публикует четыре
настольных архива, MSI, APK, `checksums.txt`, `source.json` и автоматические notes. Helper сверяет peeled
remote tag с exact source commit. Частичный upload остаётся draft; повтор дополняет
только недостающие идентичные assets. Конфликт bytes, перемещённый tag и отсутствие
target завершаются ошибкой без перезаписи. Новые теги/releases ради проверки не нужны:
publisher тестируется локальными fake GitHub fixtures.

Новая v0-линейка использует hard cutover без обратной совместимости даже между
patch-версиями. Compatibility shims, fallback, dual APIs и local replace запрещены.
SDK producer Client закреплён на отдельной опубликованной exact версии;
использующая его runtime-логика остаётся отдельным этапом. Данные сохраняются прямыми миграциями.
Production signing, auto-update и deployment требуют отдельного этапа.

## UI correlation journal

app/lib/client/windows_correlation_store.dart открывает bounded append-only journal
по явно переданному абсолютному пути в подготовленном приватном per-user каталоге.
Factory не выбирает путь и не создаёт ACL/каталоги. В журнале только UI correlation:
profile/origin, UUID, hostname/mode и первый recovery deadline; device keys, native
grants и server credentials не записываются. Запись завершается после flush.
Recovery bound может только сокращаться при чтении более раннего producer deadline;
увеличение/удаление запрещены, прежние append-only записи сохраняются.
Corrupt/partial/existing-empty file, конфликт UUID/deadline, исчерпание budget или
ошибка lock/IO запрещают работу без truncate/reset/fallback. Lock удерживается
до await store.close(); app обязан дождаться текущей операции перед завершением.
Это Windows adapter; другие ОС не получают неподтверждённую гарантию file locking.

Отдельная native Windows проверка (не базовый unit gate), из app/:

```powershell
dart run test/integration/windows_correlation_store.dart
```

Fixture использует только собственный временный каталог и дочерние Dart-процессы;
проверяет flush acknowledgement, restart, межпроцессный lock, immutable deadline
и отказ при повреждении без сброса файла. Это не power-loss или installed-app
acceptance. Production namespace/ACL и shell подключены ниже; actual configured
installed startup проверяется отдельно.

## Windows pipe transport

app/lib/client/windows_pipe.dart использует public grpc/http2 connector API и
app/native/windows/endlessnet_windows_pipe.dll. Windows CMake собирает DLL и
включает в bundle рядом с exe. Helper атомарно возвращает Win32 error вместе с
ReadFile/WriteFile/GetOverlappedResult/CreateFile; отдельного Dart GetLastError нет.
Дополнительная compile dependency — обычный Windows C++ toolchain сборки Flutter.

WindowsPipeConfig требует trusted instance UUID/SID, absolute local path этой DLL,
connect/write deadlines≤30s и pending write budget≤1MiB. Connector открывает только
локальный named pipe, проверяет owner SID по handle до HTTP2, выполняет SDK
GetRuntimeInfo handshake exact instance/protocol/IPC0/contract digest. Канал
одноразовый, без TCP/role claim/automatic reconnect или mutation retry. Native
isolate отменяет pending I/O до освобождения OVERLAPPED/buffers.

Отдельный Client Windows integration fixture TestWindowsDartUIOwnedPipe принимает
explicit absolute ENDLESSNET_DART_BINARY, ENDLESSNET_UI_PIPE_PROBE (этот app/test/
integration/windows_pipe_probe.dart) и ENDLESSNET_UI_PIPE_LIBRARY. Без explicit
probe этот transport suite skipped, в unit gate не входит. Fixture использует
настоящую pipe OS boundary, synthetic handlers и текущий OS token; не настраивает
production, не создаёт OS users и не подтверждает весь enrollment. Реальный
installed discovery/config, consent/trust и shell lifecycle требуют отдельной
проверки полной установки; source adapters подключены в main.

## Подтверждение сервера

ServerTrustController/ServerTrustPanel читают public identity через Client и
показывают отдельный диалог origin/key IDs/announcement. Принятие доступно только
по явному действию; UI hint administrator не заменяет проверку настоящего OS
caller у Client. Stale dialog/profile/controller не отправляет старую команду.
После TrustServerIdentity обязательна свежая matching identity; lost response
остаётся unknown до ручного read без повторной mutation. Эта операция не
создаёт новую enrollment attempt и сама не доказывает регистрацию Node.
Панель подключается к enrollment component optional controller seam; actual
app composition/config/launcher подключены; actual discovery/native trust
acceptance требуют полной установки.

## UI launch config boundary

lib/app/launch_config.dart определяет собственный UI launch config: schema1,
instance_id/server_sid/control_origin и explicit connect/write/RPC
timeouts, poll interval, journal/pending-write/Failure budgets. Все поля обязательны,
no defaults; nested/unknown/secret keys, duplicate decoded keys и malformed input
отвергаются. Это UI input contract, не Client discovery file или deployment example.
Производственные значения/создание файла относятся к установочному внешнему контуру.

windows_config_reader.dart использует native reader: absolute fixed local path,
pinned directory/file handles, no reparse/UNC/traversal, SYSTEM/Administrators
owner и write grants только им. Reader не создаёт/исправляет ACL и не активирует
сервисы. Missing/busy/untrusted/invalid/component/platform ошибки различаются без
вывода raw config. Worker читает≤64KiB; reader не повышает права процесса.

Client descriptor digest compiled в lib/client/contract_identity.dart. CI
сверяет его с api/client.binpb из actual exact Git SDK cache и manifest/lock.
Конфигурация не может принять другой digest и обойти pairing. Config/reader,
per-user storage и launcher подключены в lib/app/windows_runtime_platform.dart.
Native reader fixture запускается отдельно: dart run
test/integration/windows_config_reader.dart <absolute compiled helper DLL>.
Он не создаёт production config и не доказывает установленную Client/UI pair.

## Windows per-user state и browser launcher

lib/app/windows_user_services.dart выбирает собственный UI journal через Windows
LocalAppData текущего пользователя: EndlessNet/ClientUI/correlation.bin. Native
helper создаёт только эти два каталога и файл UI; protected DACL допускает текущего
пользователя, SYSTEM и Administrators. Существующие ACL/content не исправляются.
Reparse/UNC и доступ других principals отвергаются. Guard удерживает directory и
file handles без delete sharing до close(), включая новый пустой файл. Journal
инициализируется только по native createdEmpty acknowledgement; существующий
пустой/повреждённый файл по-прежнему fail-closed. Закрывать journal перед guard.

Browser launcher — отдельный explicit-action adapter через ShellExecuteExW в
worker isolate, только для проверенного HTTPS URL. Он не подтверждает вход/Node
и не запускается автоматически. Main использует его только для текущего browserAction.

Отдельная проверка в собственном Temp: собрать native/windows через CMake с
-DENDLESSNET_NATIVE_FIXTURE=ON и выполнить из app/ dart run
test/integration/windows_user_state.dart <absolute fixture DLL>. Export с Temp
root отсутствует в обычной DLL (option OFF); production adapter отвергает fixture
DLL. Проверяются DACL/reopen/original UUID, удержание file/directory от rename,
отказ при расширении ACL; browser получает только отрицательные входы без запуска.
Fixture не пишет в настоящий LocalAppData и не меняет настройки Client/ОС.

Enrollment snapshot инвалидирует старое trust observation при изменении
profile/origin/instance/revision, новом server_identity restriction или потере
доступности. In-flight read/confirmation старого поколения не восстанавливает
это observation; новый read не может быть старше известного local snapshot.
UI только инвалидирует кэш, доверие по-прежнему подтверждается Client.

## App session и закрытие окна

lib/app/session.dart последовательно получает config, connection и storage;
после каждого await проверяет отмену запуска. Частичный startup закрывает только
полученные ресурсы, продолжая cleanup при ошибке другого ресурса. Контроллеры
привязываются к config profile; initialize только читает/восстанавливает UUID.
Trust observation загружается отдельным явным действием панели.

Крестик скрывает окно в системный трей Windows. «Открыть» возвращает то же окно
и обновляет состояние службы. «Выйти из интерфейса» завершает UI и убирает
значок, сохраняя службу и туннель. Если трей недоступен, крестик предлагает
подтвердить выход и оставляет окно открытым при отказе.

AppLifecycleListener ждёт close при завершении через Windows WM_CLOSE: dispose controllers,
cancel/terminate pipe, затем завершение journal operation/close и release guard.
Повторный exit разделяет один cleanup; при ошибке exit отменяется с безопасным
сообщением. Асинхронный Flutter exit dispatch сохраняет дочерние lifecycle
observers до своего завершения, команды UI блокируются overlay. Force kill и
power loss этим контрактом не покрываются. Unit/widget fixtures проверяют
startup cancellation, original UUID reopen, late reply, cleanup/error/exit await
без запуска настоящего browser или изменения production config.

При потере канала доступно явное переподключение: закрывается прежняя сессия,
заново читается trusted config и открываются IPC/journal. Восстанавливается тот же
UUID, Enroll не повторяется. До первой попытки можно отдельно перечитать state/
availability без сохранения UUID. После dispose контроллер отклоняет команды
независимо от состояния старых кнопок и keyboard focus.

UI применяет один active waiting deadline к polling/browser/actions: для known
состояния — login/approval/total, для uncertain — минимум сохранённого UI recovery,
producer recovery и total. Исторический recovery не останавливает подтверждённое
обычное ожидание; при новой потере ответа его нельзя продлить. Более ранний
producer bound сохраняется до принятия snapshot, ошибка flush останавливает
automatic polling. Истечение UI budget не объявляет remote rollback или Node denial.

Отдельный `app/test/integration/owner_chain_test.dart` проверяет реальные
controller/panel, native pipe и журнал на Docker owner chain. Его запускает
opt-in Client test `TestWindowsUIAgainstActualOwnerChain`, передавая только Temp
конфигурацию и публичные идентификаторы. Два запуска проверяют unknown outcome и
восстановление исходного UUID до подтверждённой регистрации. Этот entrypoint
не входит в unit profile; VK/browser и discovery являются изолированными fixtures.

Общий брендбук и библиотека компонентов Admin + Client UI находятся в
[packages/endlessnet_ui](packages/endlessnet_ui/README.md). Это единый producer;
Client UI закрепляет опубликованный Git revision библиотеки в
[app/pubspec.lock](app/pubspec.lock), path `packages/endlessnet_ui`.
Начиная с v0.10.3, приложение использует палитру «Фирменная» в светлом и
тёмном режимах. Admin закрепляет версию библиотеки в собственном репозитории.
Functional и component design tests библиотеки запускаются раздельно:
`go run ./scripts/ci library` и
`go run ./scripts/ci library --design`.

Обычный Windows release включает готовый `EndlessNet-v0.MINOR.PATCH-windows-amd64.msi`.
В нём уже задан `https://endlessnet.ru`; ServiceProfile/UiPolicy пользователь
не готовит. Значения по умолчанию встроены в службу Client.
Идентификатор установки и SID пользователя определяются на целевой Windows.
Служба выбирает IPv4 при запуске.

Для ручной сборки того же пакета (WiX 7, CMake, Visual Studio C++, Go 1.27.5 и Flutter):

```powershell
./scripts/build-windows-installer.ps1 -UIBundle <flutter-release-bundle> -ClientBundle <client-runtime-bundle> -Version 0.5.0 -OutputDir <output>
```

Client bundle содержит `client.exe`, драйверные DLL и их лицензии из producer build. UI executable version совпадает с MSI;
для сборки используется `flutter build windows --release --build-name=0.5.0`.
Builder автоматически формирует и проверяет настройки настоящими Client/UI
валидаторами. GitHub workflow делает это при сборке Windows, используя exact
Client release/commit из `.ci/profile.json`; publisher проверяет MSI вместе
с настольными архивами и APK. UI получает активный профиль через локальный Client API. Installation ID, OS owner, SCM settings и state сохраняются при upgrade.
Build и publisher отклоняют pin, не совпадающий с latest stable Client release;
при новом producer release требуется явно обновить pin и пересобрать MSI.
`source.json` и release notes указывают bundled Client tag/commit.
Установщик записывает в политику UI адрес сервера из настроек службы. UUID активного профиля возвращает сама служба.

Публикатор GitHub Release подписывает исходные байты `windows-update.json`
алгоритмом ML-DSA-65 с пустым FIPS204 context. `windows-update.sig` — JSON
конверт version2/algorithm/key_id/signature, где signature — base64 от3309 байт.
Канонический конверт занимает4550 байт, конечный cap4608 допускает whitespace.
Schema2 manifest связывает algorithm=`ml-dsa-65`, key_id=
`ml-dsa-65:` + lowercase SHA256(raw public), repository, версию, commit,
SHA-256 и размер MSI. Манифест ограничен прежними16384 байтами. Проверяется
точный размер подписи; старый Ed25519/schema1 не принимается.
Сборка MSI закрепляет raw1952-байтовый публичный ключ из переменной репозитория
`WINDOWS_UPDATE_PUBLIC_KEY` (3904 строчные hex-цифры). Публикатор получает
соответствующий 32-байтовый ML-DSA seed в hex из секрета `WINDOWS_UPDATE_SEED`
окружения `release` и локально проверяет подпись до публикации.
`release-verify.exe` проверяет алгоритм/schema/key ID и подпись до передачи
manifest PowerShell worker; worker сохраняет проверки версии/размера/hash MSI
и прежний retry/recovery budget. Native updater launcher сам не проверяет
подпись: он запускает этот worker.
Для перехода на новый корень требуется доверенная ручная установка первого MSI
с ML-DSA-65 ключом. Старый ключ не авторизует собственную замену. Внешняя
Authenticode не меняется. Локальные тестовые ключи не являются production root;
их создание и проверки не устанавливают новую переменную/secret GitHub или MSI.

Windows-обновления проверяет отдельный `endlessnet_update_agent.exe` при запуске
и каждую минуту. MSI регистрирует задачу запуска agent при входе владельца
установки с `InteractiveToken` и минимальными правами; пароль не сохраняется.
Открытое, свёрнутое или полностью завершённое окно UI не влияет на обновление.
До входа владельца новые проверки ждут; принятый MSI завершается независимо от UI.
Настройка активности окна и кнопка установки удалены. UI только показывает
сохраняемое состояние agent и службы обновления, включая ошибку и перезагрузку.

Agent читает назначение версии через закреплённый Client SDK с проверенным IPC.
После входа в Windows на чистой установке агент выбирает последний стабильный
выпуск ещё до входа в EndlessNet. Для активного профиля приоритет имеет
назначенная версия. Без политики агент выбирает последний стабильный выпуск.
При недоступности службы или неполном статусе проверка откладывается.
Появление профиля отменяет предложение для чистой установки. Запрос к
`endlessnet-updater` содержит версию, operation ID и непрозрачный контекст.
Служба получает пакет из фиксированного GitHub-репозитория по TLS 1.3, проверяет
Ed25519, размер, SHA-256 и идентичность MSI. После загрузки agent заново
подтверждает актуальность назначения; без подтверждения файлы не заменяются.
Одновременно выполняется один MSI. Бюджет повторов и результат сохраняются
в защищённом `ProgramData/EndlessNet/Client/updates`, а диагностические сведения
agent — отдельно в `LocalAppData/EndlessNet/Client/updates/agent-status.json`.
Данные из пользовательского файла не разрешают привилегированную установку.

Перед заменой файлов worker просит UI, MCP stdio и agent штатно завершиться
и ждёт не более 30 секунд. При отказе завершения установка не начинается.
После MSI новый agent и UI запускаются через зарегистрированные задачи с обычным
пользовательским token владельца; без его сеанса UI откроется при следующем входе.
В сеансе допускается один обычный экземпляр окна; MCP stdio не занимает его mutex.
Сохраняются настройки, регистрация и намерение подключения. Перезапуск службы
Client может кратковременно прервать туннель. Windows принудительно не перезагружается.
При переходе с раннего клиента без подписанного канала нужен один ручной запуск MSI.
Сборка для ветки/PR создаёт MSI для проверки пакета.

Windows shortcut единого установщика использует
`--config <policy.json> --runtime-instance <runtime-instance>`.
В таком policy отсутствует install-time `instance_id`: текущий UUID читается
из отдельного файла через тот же admin-owned native reader. Затем применяется
существующая OS-auth named-pipe проверка. Для явного запуска с заранее известным
instance остаётся исходный `--config <config.json>`; автоматического fallback нет.

## Локальный MCP для Windows

Откройте **MCP** в верхней панели EndlessNet, выберите **Разрешить** и
скопируйте конфигурацию. Для Codex используйте абсолютный `command` и
массив `args` из конфигурации. Заполните путь и `clientId` в команде PowerShell.

```powershell
codex mcp add endlessnet-client-ui -- 'C:\путь\EndlessNet.exe' --mcp-stdio --client 'clientId-из-окна'
```

Codex запускает тот же EXE в режиме stdio. Оставьте EndlessNet запущенным.

Доступны `app_status`, `logs_read`, `client_logs_read`, `connectivity_refresh`,
`connectivity_connect` и `connectivity_disconnect`. Ответ `acknowledged`
означает, что локальная служба приняла вызов. Фактическое состояние
показывается в поле `connectivity` и может обновляться после ответа.

`logs_read` читает события открытого UI. `client_logs_read` запрашивает
журнал службы Client с правами владельца установки. Для следующей страницы
передайте `nextPageToken` как `pageToken` и сохраните `limit` от 1 до 100
(по умолчанию 50). Пустой `nextPageToken` означает конец среза.
Служба хранит историю за последние 24 часа на диске. Первой приходит самая
свежая страница. После перезапуска службы чтение начинают с первой страницы.

Пункт **Журналы** в настройках приложения открывает журналы службы Client и интерфейса.
Вкладки можно обновить, а у журнала службы есть постраничная загрузка.

Доступ выключен по умолчанию. Выданное разрешение действует до отзыва или
замены. При запуске Client UI под тем же пользователем Windows восстанавливается
прежний `clientId`, включая запуск после перезагрузки. После обновления с
процессного разрешения один раз нажмите **Разрешить** и обновите конфигурацию
Codex. Кнопка **Отозвать** закрывает доступ, а **Заменить разрешение**
выдаёт новый `clientId`. После замены обновите аргументы MCP-сервера. Через пять
минут простоя без ожидающих запросов мост освобождает канал. Следующий запрос
восстанавливает канал с действующим разрешением. Мост продолжает принимать
запросы с уникальными ID без общего лимита за время работы.

### Удалённая помощь VNC через MCP

1. Вызовите `vnc_targets {}`, затем `vnc_targets {nodeId}`. Для продолжения передайте `nextPageToken` как `pageToken`.
2. В `vnc_prepare {nodeId, mode}` выберите `view` для просмотра или `control` для управления. Смена режима требует новой попытки.
3. Передайте `attemptId` в `vnc_start` один раз. Если `vnc_prepare` вернул `totpRequired: true`, добавьте свежий личный код `totp`. При `totpRequired: false` опустите поле с кодом. Пользователь целевого компьютера подтверждает режим локально. Следите за `vnc_state {attemptId}`.
4. После ACTIVE и получения кадра `vnc_screenshot {attemptId}` возвращает PNG текущего экрана Windows. Только в control доступны `vnc_pointer` с координатами и действиями как у rdp_pointer (знак delta задаёт направление одного шага), `vnc_key` с RFB keysym и действием tap/down/up, `vnc_text` с text до 48 кодовых единиц UTF-16. Каждый вызов требует `attemptId`.
5. Завершите через `vnc_close {attemptId}`. При closureUnconfirmed уточните результат через vnc_state. Закрытие канала или отзыв разрешения останавливает локальный обмен.

### RDP для ИИ через MCP

Включённый MCP также разрешает RDP через текущий профиль установленного Client:

1. `rdp_targets {}` возвращает `nodeId` и имя машин; следующую страницу читают
   с `pageToken`. `rdp_targets {nodeId}` возвращает разрешённые RDP-порты.
2. `rdp_prepare {nodeId, port}` возвращает `attemptId` и признак `totpRequired`.
3. Вызовите `rdp_start {attemptId, username, password}` для входа в локальную
   учётную запись Windows через NLA. Добавьте свежий личный код `totp` только
   при `totpRequired: true`. Если ответ потерян, проверьте `rdp_state`.
   Повторно запустить ту же попытку нельзя.
4. `rdp_state {attemptId}` возвращает фазу, причину, срок и `localStopped`.
   Если есть `pendingFingerprint`, SHA-256 сначала независимо сверяют на
   целевой машине или у администратора. Затем `rdp_trust {attemptId, fingerprint}`
   подтверждает точное значение. Пароль не передаётся цели до проверки сертификата.
5. После `REMOTE_ACCESS_PHASE_ACTIVE` инструмент `rdp_screenshot {attemptId}`
   возвращает PNG image content и размеры. `rdp_pointer {attemptId, x, y, action}`
   принимает координаты пикселей изображения и действия `move/click/down/up/scroll`.
   Для кнопок доступны `left/right/middle`, для scroll нужен ненулевой `delta`
   от -255 до 255 (положительный — вверх). `rdp_key {attemptId, scanCode}`
   нажимает и отпускает Windows scan code; `action: down/up` и `extended: true`
   позволяют сочетания клавиш. Удержанные модификаторы нужно отпустить.
   `rdp_text {attemptId, text}` вводит Unicode, включая русский текст,
   без локального буфера обмена; максимум 256 UTF-16 units за вызов.
6. `rdp_close {attemptId}` немедленно прекращает локальный обмен. Фаза STOPPED
   подтверждает завершение; `closureUnconfirmed` требует чтения состояния.

Попытку читает и использует только создавший её MCP-канал. Отзыв/замена
разрешения, завершение канала (включая его idle-отключение), смена профиля или
закрытие UI останавливают управление. Для новой попытки сервер заново проверяет
условие TOTP в настройках пространства.
До восьми попыток хранятся в памяти UI. Действуют обычные права и сроки RDP.
PNG ограничен 5 MiB, локальный MCP-frame — 8 MiB с учётом base64. Изображения,
ввод, пароли и TOTP не записываются в журнал и не сохраняются после закрытия.
Входящие аргументы и скриншоты доступны MCP-клиенту в рамках его разрешения.


Native login использует Client API `api/v0.25.0` по exact consumer pin в
manifest/lock/compiled metadata. Поддерживается обычная сессия зарегистрированного
пользователя. Recovery прежней identity и перенос старого локального журнала не
выполняются. Работающий Client и bundled installer обновляются отдельно после
выпуска runtime; API pin сам по себе их не переключает.


## Новая попытка входа

Если вход истёк до регистрации компьютера, раздел учётной записи предоставляет
действие «Начать новую попытку входа». Оно перечитывает прежний исход и создаёт
новый запрос только по нажатию пользователя, сохраняя профиль и ключи устройства.
При неизвестном результате или уже начавшейся регистрации остаётся проверка
исходной попытки. Переустановка и удаление состояния для повторного входа не нужны.
После подтверждённой регистрации приложение запрашивает подключение и показывает
фактический результат службы.
