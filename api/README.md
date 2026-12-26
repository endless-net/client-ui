# UI Extension API · кандидат 028

[Схема](proto/clientui/extension/v0/extension.proto) принадлежит Client UI.
Манифест пакета описан AppManifest в формате Protobuf JSON. Перед запуском
проверить подпись, путь внутри защищённой установки, хеши и версии контрактов.
Go-функция ParseManifest проверяет структуру, известные разрешения и ссылки.
Она не проверяет подпись и не выдаёт сетевое право.

ExtensionSession — локальный двунаправленный RPC. Оболочка проверяет личность
процесса и его Hello, создаёт привязку в Core только для действия устройства
и передаёт Launch. В каждом направлении sequence положителен и строго растёт.
Отклонять повтор Hello, чужой launch_id или view_id, событие закрытого вида
и несогласованный способ отображения. Через табличный виджет можно инициировать
новый выбор цели. Возобновить доступ по истории нельзя. Во время подтверждения
доступа приложению не передают ввод. Потеря канала закрывает связанные запуски.
Содержимое ввода и кадры не журналируются.

Go SDK использует сгенерированный Connect handler и клиент. Dart SDK предоставляет
сгенерированный gRPC клиент и базовый класс сервера. Для взаимодействия с Dart
используется gRPC wire по HTTP/2 через локальный защищённый транспорт.
Поддержка транспорта в работающей оболочке отдельно не проверена.

## Сборка

Версии инструментов и контрольные суммы определены в [toolchain.json](toolchain.json).
Из каталога api выполнить

```bash
(cd tooling/dart && dart pub get --enforce-lockfile)
buf format --diff --exit-code
buf lint
buf generate
buf build --as-file-descriptor-set -o extension.binpb
goimports -w .
sha256sum --check generated.sha256
go vet ./...
go test -short ./...
(cd dart && dart pub get --enforce-lockfile && dart analyze --fatal-infos && dart test)
```
