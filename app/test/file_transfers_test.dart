import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/file_transfer_client.dart';
import 'package:endlessnet_client_ui/dashboard/file_transfers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Files implements FileTransferClient {
  final snapshot = api.Status(
    activeProfileId: 'profile',
    nodeId: 'recipient',
    metadata: api.SnapshotMetadata(instanceId: 'instance'),
  );
  final item = api.FileDelivery(
    operationId: 'operation',
    displayName: 'report.txt',
    sender: api.FileRecipient(userId: 'alice', nodeId: 'sender'),
    recipient: api.FileRecipient(userId: 'bob', nodeId: 'recipient'),
    state: api.FileDeliveryState.FILE_DELIVERY_STATE_AWAITING_ACCEPTANCE,
  );
  api.AcceptFileTransferRequest? accepted;
  bool loseAcceptReply = false;
  int receiptReads = 0;
  @override
  Future<api.FileDelivery> getFile(
    api.GetFileTransferRequest request,
    Duration timeout,
  ) async {
    if (request.operationId != item.operationId) {
      throw StateError('wrong operation');
    }
    receiptReads++;
    return item;
  }

  _Files() {
    snapshot.metadata.revision = snapshot.metadata.revision + 1;
  }
  @override
  Future<api.Status> status(Duration timeout) async => snapshot;
  @override
  Future<api.ListFileTransfersResponse> listFileTransfers(
    api.ListFileTransfersRequest request,
    Duration timeout,
  ) async => api.ListFileTransfersResponse(transfers: [item]);
  @override
  Future<api.FileDelivery> acceptFile(
    api.AcceptFileTransferRequest request,
    Duration timeout,
  ) async {
    accepted = request;
    item.state = api.FileDeliveryState.FILE_DELIVERY_STATE_ACCEPTED;
    if (loseAcceptReply) {
      throw StateError('reply lost');
    }
    return item;
  }

  @override
  Future<api.FileDelivery> cancelFile(
    api.CancelFileTransferRequest request,
    Duration timeout,
  ) async => item..state = api.FileDeliveryState.FILE_DELIVERY_STATE_CANCELLED;
  @override
  Future<api.FileDelivery> sendFile(
    api.StartFileTransferRequest request,
    Duration timeout,
  ) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'sender sees an unconfirmed delivery until the same operation is confirmed',
    (tester) async {
      final client = _Files();
      client.snapshot.nodeId = 'sender';
      client.item.state = api.FileDeliveryState.FILE_DELIVERY_STATE_UNCONFIRMED;
      await tester.pumpWidget(
        MaterialApp(
          home: FileTransfers(
            client: client,
            status: client.snapshot,
            timeout: const Duration(seconds: 1),
            peers: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Доставка не подтверждена'), findsOneWidget);
      expect(find.text('Принять и сохранить'), findsNothing);
      client.item.state = api.FileDeliveryState.FILE_DELIVERY_STATE_DELIVERED;
      await tester.tap(find.byTooltip('Обновить'));
      await tester.pumpAndSettle();
      expect(find.text('Доставлено'), findsOneWidget);
      expect(find.text('Доставка не подтверждена'), findsNothing);
      expect(client.accepted, isNull);
    },
  );
  testWidgets(
    'acceptance requires a selected destination and is distinct from delivery',
    (tester) async {
      final client = _Files();
      String? destination;
      await tester.pumpWidget(
        MaterialApp(
          home: FileTransfers(
            client: client,
            status: client.snapshot,
            timeout: const Duration(seconds: 1),
            peers: const [],
            selectDestination: () async => destination,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ожидает решения адресата'), findsOneWidget);
      expect(client.accepted, isNull);
      await tester.tap(find.text('Принять и сохранить'));
      await tester.pumpAndSettle();
      expect(client.accepted, isNull);
      destination = r'C:\Users\bob\report.txt';
      client.loseAcceptReply = true;
      await tester.tap(find.text('Принять и сохранить'));
      await tester.pumpAndSettle();
      expect(client.accepted?.localDestination, destination);
      expect(client.receiptReads, 1);
      expect(client.accepted?.operationId, 'operation');
      expect(client.accepted?.mutation.expectedInstanceId, 'instance');
      expect(find.text('Принято к сохранению'), findsOneWidget);
      expect(find.text('Доставлено'), findsNothing);
    },
  );
  testWidgets('declining an incoming file does not ask for a destination', (
    tester,
  ) async {
    final client = _Files();
    await tester.pumpWidget(
      MaterialApp(
        home: FileTransfers(
          client: client,
          status: client.snapshot,
          timeout: const Duration(seconds: 1),
          peers: const [],
          selectDestination: () => throw StateError('unexpected picker'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отклонить'));
    await tester.pumpAndSettle();
    expect(find.text('Отменено'), findsOneWidget);
    expect(client.accepted, isNull);
  });
}
