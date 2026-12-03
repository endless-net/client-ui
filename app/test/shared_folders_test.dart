import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/file_transfer_client.dart';
import 'package:endlessnet_client_ui/dashboard/shared_folders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:endlessnet_client_ui/client/call_failure.dart';
import 'package:grpc/grpc.dart' as grpc;

class _Folders implements SharedFolderClient {
  final snapshot = api.Status(
    activeProfileId: 'profile',
    metadata: api.SnapshotMetadata(instanceId: 'instance'),
  );
  api.SharedFolderGrant? current;
  api.SetSharedFolderGrantRequest? lastSet;
  api.RevokeSharedFolderGrantRequest? lastRevoke;
  bool owned = true;
  api.StartSharedFileOperationRequest? saved;
  @override
  Future<api.SharedFileResult> operateOnFile(
    api.StartSharedFileOperationRequest request,
    Duration _,
  ) async {
    saved = request;
    throw StateError('Ответ потерян');
  }

  @override
  Future<api.SharedFileResult> sharedFileResult(
    api.GetSharedFileResultRequest request,
    Duration _,
  ) async {
    if (request.operationId != saved?.operationId) {
      throw StateError('Другая операция');
    }
    return api.SharedFileResult(
      operationId: request.operationId,
      completed: true,
      outcomeConfirmed: true,
    );
  }

  final pages = <api.ListSharedFolderEntriesRequest>[];
  Object browseError = ClientCallFailure.fromGrpc(
    const grpc.GrpcError.unavailable(),
    1024,
  );
  @override
  Future<api.ListSharedFolderEntriesResponse> browseFolder(
    api.ListSharedFolderEntriesRequest r,
    Duration t,
  ) async {
    pages.add(r);
    if (r.directory.components.isEmpty) {
      return api.ListSharedFolderEntriesResponse(
        entries: [
          api.SharedFolderEntry(name: 'Проект', directory: true),
          api.SharedFolderEntry(name: 'Смета'),
        ],
      );
    }
    throw browseError;
  }

  _Folders() {
    snapshot.metadata.revision += 1;
  }
  @override
  Future<api.Status> status(Duration t) async => snapshot;
  @override
  Future<api.ListSharedFolderGrantsResponse> listFolders(
    api.ListSharedFolderGrantsRequest r,
    Duration t,
  ) async {
    owned = r.view == api.SharedFolderView.SHARED_FOLDER_VIEW_OWNED;
    return api.ListSharedFolderGrantsResponse(grants: [?current]);
  }

  @override
  Future<api.SharedFolderGrant> setFolder(
    api.SetSharedFolderGrantRequest r,
    Duration t,
  ) async {
    lastSet = r;
    current = api.SharedFolderGrant(
      grantId: r.grantId,
      folderId: r.folderId,
      displayName: 'Материалы',
      mode: r.mode,
      recipient: r.recipient,
      owner: api.FileRecipient(userId: 'owner'),
      revision: r.expectedRevision + 1,
      appliedRevision: r.expectedRevision,
    );
    return current!;
  }

  @override
  Future<api.SharedFolderGrant> revokeFolder(
    api.RevokeSharedFolderGrantRequest r,
    Duration t,
  ) async {
    lastRevoke = r;
    current!.revision += 1;
    current!.ensureRevokedAt();
    return current!;
  }
}

void main() {
  testWidgets(
    'write grant binds rename and confirmed delete to the selected file',
    (tester) async {
      final client = _Folders();
      final grant = api.SharedFolderGrant(
        grantId: 'grant',
        folderId: 'root',
        displayName: 'Материалы',
        mode: api.FolderAccessMode.FOLDER_ACCESS_MODE_READ_WRITE,
      );
      grant.revision += 1;
      grant.appliedRevision = grant.revision;
      client.current = grant;
      await tester.pumpWidget(
        MaterialApp(
          home: SharedFolders(
            client: client,
            chooseSource: () async => r'C:\files\Отчёт.txt',
            status: client.snapshot,
            timeout: const Duration(seconds: 1),
            peers: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Доступные мне'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Посмотреть содержимое'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Добавить файл'));
      await tester.pumpAndSettle();
      expect(client.saved!.write.localSource, r'C:\files\Отчёт.txt');
      expect(client.saved!.write.replace, isFalse);
      expect(client.saved!.path.components, ['Отчёт.txt']);
      expect(find.text('Файл добавлен'), findsOneWidget);
      Future<void> select(String choice) async {
        await tester.tap(find.byTooltip('Изменить файл'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
      }

      await select('Заменить содержимое');
      expect(client.saved!.write.replace, isTrue);
      expect(client.saved!.path.components, ['Смета']);
      expect(find.text('Содержимое заменено'), findsOneWidget);
      await select('Переименовать');
      await tester.enterText(find.byType(TextField), 'Расчёты/Итог');
      await tester.tap(find.text('Переименовать'));
      await tester.pumpAndSettle();
      expect(client.saved!.path.components, ['Смета']);
      expect(client.saved!.rename.destination.components, ['Расчёты', 'Итог']);
      expect(find.text('Файл переименован'), findsOneWidget);
      final rename = client.saved!.operationId;
      await select('Удалить');
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(client.saved!.operationId, rename);
      await select('Удалить');
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(client.saved!.hasDelete(), isTrue);
      expect(client.saved!.operationId, isNot(rename));
      expect(client.saved!.grantRevision, grant.revision);
      expect(find.text('Файл удалён'), findsOneWidget);
    },
  );

  testWidgets('recipient opens a child directory and loses access on refresh', (
    tester,
  ) async {
    final client = _Folders();
    final grant = api.SharedFolderGrant(
      grantId: 'grant',
      folderId: 'root',
      displayName: 'Материалы',
      mode: api.FolderAccessMode.FOLDER_ACCESS_MODE_READ,
    );
    grant.revision += 1;
    grant.appliedRevision = grant.revision;
    client.current = grant;
    await tester.pumpWidget(
      MaterialApp(
        home: SharedFolders(
          client: client,
          chooseDestination: () async => r'C:\copies\budget',
          status: client.snapshot,
          timeout: const Duration(seconds: 1),
          peers: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Доступные мне'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Посмотреть содержимое'));
    await tester.pumpAndSettle();
    expect(client.pages.single.grantRevision, grant.revision);
    expect(find.byTooltip('Изменить файл'), findsNothing);
    expect(find.text('Добавить файл'), findsNothing);
    await tester.tap(find.byTooltip('Сохранить копию'));
    await tester.pumpAndSettle();
    expect(client.saved!.path.components, ['Смета']);
    expect(client.saved!.read.localDestination, r'C:\copies\budget');
    expect(client.saved!.grantRevision, grant.revision);
    expect(find.text('Копия сохранена'), findsOneWidget);
    await tester.tap(find.text('Проект'));
    await tester.pumpAndSettle();
    expect(client.pages.last.directory.components, ['Проект']);
    expect(find.textContaining('Временно недоступна'), findsOneWidget);
    expect(find.text('Смета'), findsNothing);
    client.browseError = ClientCallFailure.fromGrpc(
      const grpc.GrpcError.permissionDenied(),
      1024,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Обновить').last);
    await tester.pumpAndSettle();
    expect(find.text('Доступ к папке запрещён.'), findsOneWidget);
    expect(find.byType(ListTile).hitTestable(), findsNothing);
  });
  testWidgets(
    'owner selects a directory, changes the mode, then waits for revoke acknowledgement',
    (tester) async {
      final client = _Folders();
      await tester.pumpWidget(
        MaterialApp(
          home: SharedFolders(
            client: client,
            status: client.snapshot,
            timeout: const Duration(seconds: 1),
            peers: const [],
            chooseFolder: () async => r'C:\docs',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Открыть папку'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'recipient');
      await tester.pump();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      final first = client.lastSet!;
      expect(first.localFolder, r'C:\docs');
      expect(first.recipient.userId, 'recipient');
      expect(first.mode, api.FolderAccessMode.FOLDER_ACCESS_MODE_READ);
      await tester.tap(find.text('Изменить права'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<api.FolderAccessMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Чтение и запись').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(client.lastSet!.grantId, first.grantId);
      expect(client.lastSet!.folderId, first.folderId);
      expect(client.lastSet!.localFolder, isEmpty);
      expect(client.lastSet!.expectedRevision.toInt(), 1);
      expect(
        client.lastSet!.mode,
        api.FolderAccessMode.FOLDER_ACCESS_MODE_READ_WRITE,
      );
      await tester.tap(find.text('Отозвать доступ'));
      await tester.pumpAndSettle();
      expect(client.lastRevoke!.expectedRevision.toInt(), 2);
      expect(
        find.textContaining('Отзыв ожидает подтверждения'),
        findsOneWidget,
      );
      client.current!.appliedRevision = client.current!.revision;
      await tester.tap(find.byTooltip('Обновить'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Доступ отозван'), findsOneWidget);
      await tester.tap(find.text('Доступные мне'));
      await tester.pumpAndSettle();
      expect(client.owned, isFalse);
      expect(find.text('Открыть папку'), findsNothing);
    },
  );
}
