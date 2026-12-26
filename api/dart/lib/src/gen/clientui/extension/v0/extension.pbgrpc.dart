// This is a generated file - do not edit.
//
// Generated from clientui/extension/v0/extension.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:grpc/service_api.dart' as $grpc;
import 'package:protobuf/protobuf.dart' as $pb;

import 'extension.pb.dart' as $0;

export 'extension.pb.dart';

/// One authenticated process per channel. Hello first, then a server-issued
/// launch. Close all associated bindings on disconnect. Never accept a command
/// to run an arbitrary binary or to grant a network permission.
@$pb.GrpcServiceName('clientui.extension.v0.ExtensionService')
class ExtensionServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  ExtensionServiceClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseStream<$0.ExtensionSessionResponse> extensionSession(
    $async.Stream<$0.ExtensionSessionRequest> request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(_$extensionSession, request, options: options);
  }

  // method descriptors

  static final _$extensionSession = $grpc.ClientMethod<
          $0.ExtensionSessionRequest, $0.ExtensionSessionResponse>(
      '/clientui.extension.v0.ExtensionService/ExtensionSession',
      ($0.ExtensionSessionRequest value) => value.writeToBuffer(),
      $0.ExtensionSessionResponse.fromBuffer);
}

@$pb.GrpcServiceName('clientui.extension.v0.ExtensionService')
abstract class ExtensionServiceBase extends $grpc.Service {
  $core.String get $name => 'clientui.extension.v0.ExtensionService';

  ExtensionServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.ExtensionSessionRequest,
            $0.ExtensionSessionResponse>(
        'ExtensionSession',
        extensionSession,
        true,
        true,
        ($core.List<$core.int> value) =>
            $0.ExtensionSessionRequest.fromBuffer(value),
        ($0.ExtensionSessionResponse value) => value.writeToBuffer()));
  }

  $async.Stream<$0.ExtensionSessionResponse> extensionSession(
      $grpc.ServiceCall call,
      $async.Stream<$0.ExtensionSessionRequest> request);
}
