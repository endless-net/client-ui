import 'dart:math';

import 'package:endlessnet_client_api/client_api.dart' as api;

abstract interface class FileTransferClient {
  Future<api.Status> status(Duration timeout);
  Future<api.FileDelivery> getFile(
    api.GetFileTransferRequest request,
    Duration timeout,
  );
  Future<api.ListFileTransfersResponse> listFileTransfers(
    api.ListFileTransfersRequest request,
    Duration timeout,
  );
  Future<api.FileDelivery> sendFile(
    api.StartFileTransferRequest request,
    Duration timeout,
  );
  Future<api.FileDelivery> acceptFile(
    api.AcceptFileTransferRequest request,
    Duration timeout,
  );
  Future<api.FileDelivery> cancelFile(
    api.CancelFileTransferRequest request,
    Duration timeout,
  );
}

String newFileCommandId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 15 | 64;
  bytes[8] = bytes[8] & 63 | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

abstract interface class SharedFolderClient {
  Future<api.SharedFileResult> operateOnFile(
    api.StartSharedFileOperationRequest request,
    Duration timeout,
  );
  Future<api.SharedFileResult> sharedFileResult(
    api.GetSharedFileResultRequest request,
    Duration timeout,
  );
  Future<api.ListSharedFolderEntriesResponse> browseFolder(
    api.ListSharedFolderEntriesRequest request,
    Duration timeout,
  );
  Future<api.Status> status(Duration timeout);
  Future<api.ListSharedFolderGrantsResponse> listFolders(
    api.ListSharedFolderGrantsRequest request,
    Duration timeout,
  );
  Future<api.SharedFolderGrant> setFolder(
    api.SetSharedFolderGrantRequest request,
    Duration timeout,
  );
  Future<api.SharedFolderGrant> revokeFolder(
    api.RevokeSharedFolderGrantRequest request,
    Duration timeout,
  );
}
