// This is a generated file - do not edit.
//
// Generated from clientui/extension/v0/extension.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

class ViewPhase extends $pb.ProtobufEnum {
  static const ViewPhase VIEW_PHASE_UNSPECIFIED =
      ViewPhase._(0, _omitEnumNames ? '' : 'VIEW_PHASE_UNSPECIFIED');
  static const ViewPhase VIEW_PHASE_LOADING =
      ViewPhase._(1, _omitEnumNames ? '' : 'VIEW_PHASE_LOADING');
  static const ViewPhase VIEW_PHASE_READY =
      ViewPhase._(2, _omitEnumNames ? '' : 'VIEW_PHASE_READY');
  static const ViewPhase VIEW_PHASE_FAILED =
      ViewPhase._(3, _omitEnumNames ? '' : 'VIEW_PHASE_FAILED');

  static const $core.List<ViewPhase> values = <ViewPhase>[
    VIEW_PHASE_UNSPECIFIED,
    VIEW_PHASE_LOADING,
    VIEW_PHASE_READY,
    VIEW_PHASE_FAILED,
  ];

  static final $core.List<ViewPhase?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static ViewPhase? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ViewPhase._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
