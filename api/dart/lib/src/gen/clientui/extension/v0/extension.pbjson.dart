// This is a generated file - do not edit.
//
// Generated from clientui/extension/v0/extension.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use viewPhaseDescriptor instead')
const ViewPhase$json = {
  '1': 'ViewPhase',
  '2': [
    {'1': 'VIEW_PHASE_UNSPECIFIED', '2': 0},
    {'1': 'VIEW_PHASE_LOADING', '2': 1},
    {'1': 'VIEW_PHASE_READY', '2': 2},
    {'1': 'VIEW_PHASE_FAILED', '2': 3},
  ],
};

/// Descriptor for `ViewPhase`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List viewPhaseDescriptor = $convert.base64Decode(
    'CglWaWV3UGhhc2USGgoWVklFV19QSEFTRV9VTlNQRUNJRklFRBAAEhYKElZJRVdfUEhBU0VfTE'
    '9BRElORxABEhQKEFZJRVdfUEhBU0VfUkVBRFkQAhIVChFWSUVXX1BIQVNFX0ZBSUxFRBAD');

@$core.Deprecated('Use appManifestDescriptor instead')
const AppManifest$json = {
  '1': 'AppManifest',
  '2': [
    {'1': 'app_id', '3': 1, '4': 1, '5': 9, '10': 'appId'},
    {'1': 'version', '3': 2, '4': 1, '5': 9, '10': 'version'},
    {'1': 'entry', '3': 3, '4': 1, '5': 9, '10': 'entry'},
    {
      '1': 'contracts',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Contracts',
      '10': 'contracts'
    },
    {'1': 'permissions', '3': 5, '4': 3, '5': 9, '10': 'permissions'},
    {
      '1': 'actions',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.clientui.extension.v0.DeviceAction',
      '10': 'actions'
    },
    {
      '1': 'widgets',
      '3': 7,
      '4': 3,
      '5': 11,
      '6': '.clientui.extension.v0.Widget',
      '10': 'widgets'
    },
    {
      '1': 'pages',
      '3': 8,
      '4': 3,
      '5': 11,
      '6': '.clientui.extension.v0.Page',
      '10': 'pages'
    },
    {
      '1': 'settings',
      '3': 9,
      '4': 3,
      '5': 11,
      '6': '.clientui.extension.v0.Page',
      '10': 'settings'
    },
  ],
};

/// Descriptor for `AppManifest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List appManifestDescriptor = $convert.base64Decode(
    'CgtBcHBNYW5pZmVzdBIVCgZhcHBfaWQYASABKAlSBWFwcElkEhgKB3ZlcnNpb24YAiABKAlSB3'
    'ZlcnNpb24SFAoFZW50cnkYAyABKAlSBWVudHJ5Ej4KCWNvbnRyYWN0cxgEIAEoCzIgLmNsaWVu'
    'dHVpLmV4dGVuc2lvbi52MC5Db250cmFjdHNSCWNvbnRyYWN0cxIgCgtwZXJtaXNzaW9ucxgFIA'
    'MoCVILcGVybWlzc2lvbnMSPQoHYWN0aW9ucxgGIAMoCzIjLmNsaWVudHVpLmV4dGVuc2lvbi52'
    'MC5EZXZpY2VBY3Rpb25SB2FjdGlvbnMSNwoHd2lkZ2V0cxgHIAMoCzIdLmNsaWVudHVpLmV4dG'
    'Vuc2lvbi52MC5XaWRnZXRSB3dpZGdldHMSMQoFcGFnZXMYCCADKAsyGy5jbGllbnR1aS5leHRl'
    'bnNpb24udjAuUGFnZVIFcGFnZXMSNwoIc2V0dGluZ3MYCSADKAsyGy5jbGllbnR1aS5leHRlbn'
    'Npb24udjAuUGFnZVIIc2V0dGluZ3M=');

@$core.Deprecated('Use contractsDescriptor instead')
const Contracts$json = {
  '1': 'Contracts',
  '2': [
    {'1': 'core', '3': 1, '4': 1, '5': 9, '10': 'core'},
    {'1': 'ui', '3': 2, '4': 1, '5': 9, '10': 'ui'},
  ],
};

/// Descriptor for `Contracts`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List contractsDescriptor = $convert.base64Decode(
    'CglDb250cmFjdHMSEgoEY29yZRgBIAEoCVIEY29yZRIOCgJ1aRgCIAEoCVICdWk=');

@$core.Deprecated('Use deviceActionDescriptor instead')
const DeviceAction$json = {
  '1': 'DeviceAction',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'slot', '3': 2, '4': 1, '5': 9, '10': 'slot'},
    {'1': 'kind', '3': 3, '4': 1, '5': 9, '10': 'kind'},
    {'1': 'label_key', '3': 4, '4': 1, '5': 9, '10': 'labelKey'},
    {'1': 'presentations', '3': 5, '4': 3, '5': 9, '10': 'presentations'},
  ],
};

/// Descriptor for `DeviceAction`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deviceActionDescriptor = $convert.base64Decode(
    'CgxEZXZpY2VBY3Rpb24SDgoCaWQYASABKAlSAmlkEhIKBHNsb3QYAiABKAlSBHNsb3QSEgoEa2'
    'luZBgDIAEoCVIEa2luZBIbCglsYWJlbF9rZXkYBCABKAlSCGxhYmVsS2V5EiQKDXByZXNlbnRh'
    'dGlvbnMYBSADKAlSDXByZXNlbnRhdGlvbnM=');

@$core.Deprecated('Use widgetDescriptor instead')
const Widget$json = {
  '1': 'Widget',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'template', '3': 2, '4': 1, '5': 9, '10': 'template'},
    {'1': 'action', '3': 3, '4': 1, '5': 9, '10': 'action'},
  ],
};

/// Descriptor for `Widget`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List widgetDescriptor = $convert.base64Decode(
    'CgZXaWRnZXQSDgoCaWQYASABKAlSAmlkEhoKCHRlbXBsYXRlGAIgASgJUgh0ZW1wbGF0ZRIWCg'
    'ZhY3Rpb24YAyABKAlSBmFjdGlvbg==');

@$core.Deprecated('Use pageDescriptor instead')
const Page$json = {
  '1': 'Page',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'label_key', '3': 2, '4': 1, '5': 9, '10': 'labelKey'},
  ],
};

/// Descriptor for `Page`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pageDescriptor = $convert.base64Decode(
    'CgRQYWdlEg4KAmlkGAEgASgJUgJpZBIbCglsYWJlbF9rZXkYAiABKAlSCGxhYmVsS2V5');

@$core.Deprecated('Use viewRefDescriptor instead')
const ViewRef$json = {
  '1': 'ViewRef',
  '2': [
    {'1': 'launch_id', '3': 1, '4': 1, '5': 9, '10': 'launchId'},
    {'1': 'view_id', '3': 2, '4': 1, '5': 9, '10': 'viewId'},
  ],
};

/// Descriptor for `ViewRef`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List viewRefDescriptor = $convert.base64Decode(
    'CgdWaWV3UmVmEhsKCWxhdW5jaF9pZBgBIAEoCVIIbGF1bmNoSWQSFwoHdmlld19pZBgCIAEoCV'
    'IGdmlld0lk');

@$core.Deprecated('Use extensionSessionRequestDescriptor instead')
const ExtensionSessionRequest$json = {
  '1': 'ExtensionSessionRequest',
  '2': [
    {'1': 'sequence', '3': 1, '4': 1, '5': 4, '10': 'sequence'},
    {
      '1': 'hello',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Hello',
      '9': 0,
      '10': 'hello'
    },
    {
      '1': 'present',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Present',
      '9': 0,
      '10': 'present'
    },
    {
      '1': 'state',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewState',
      '9': 0,
      '10': 'state'
    },
    {
      '1': 'widget',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.WidgetModel',
      '9': 0,
      '10': 'widget'
    },
    {
      '1': 'closed',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewClosed',
      '9': 0,
      '10': 'closed'
    },
  ],
  '8': [
    {'1': 'event'},
  ],
};

/// Descriptor for `ExtensionSessionRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List extensionSessionRequestDescriptor = $convert.base64Decode(
    'ChdFeHRlbnNpb25TZXNzaW9uUmVxdWVzdBIaCghzZXF1ZW5jZRgBIAEoBFIIc2VxdWVuY2USNA'
    'oFaGVsbG8YAiABKAsyHC5jbGllbnR1aS5leHRlbnNpb24udjAuSGVsbG9IAFIFaGVsbG8SOgoH'
    'cHJlc2VudBgDIAEoCzIeLmNsaWVudHVpLmV4dGVuc2lvbi52MC5QcmVzZW50SABSB3ByZXNlbn'
    'QSOAoFc3RhdGUYBCABKAsyIC5jbGllbnR1aS5leHRlbnNpb24udjAuVmlld1N0YXRlSABSBXN0'
    'YXRlEjwKBndpZGdldBgFIAEoCzIiLmNsaWVudHVpLmV4dGVuc2lvbi52MC5XaWRnZXRNb2RlbE'
    'gAUgZ3aWRnZXQSOwoGY2xvc2VkGAYgASgLMiEuY2xpZW50dWkuZXh0ZW5zaW9uLnYwLlZpZXdD'
    'bG9zZWRIAFIGY2xvc2VkQgcKBWV2ZW50');

@$core.Deprecated('Use extensionSessionResponseDescriptor instead')
const ExtensionSessionResponse$json = {
  '1': 'ExtensionSessionResponse',
  '2': [
    {'1': 'sequence', '3': 1, '4': 1, '5': 4, '10': 'sequence'},
    {
      '1': 'launch',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Launch',
      '9': 0,
      '10': 'launch'
    },
    {
      '1': 'changed',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewChanged',
      '9': 0,
      '10': 'changed'
    },
    {
      '1': 'input',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Input',
      '9': 0,
      '10': 'input'
    },
    {
      '1': 'refresh',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.RefreshWidget',
      '9': 0,
      '10': 'refresh'
    },
    {
      '1': 'close',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.CloseView',
      '9': 0,
      '10': 'close'
    },
  ],
  '8': [
    {'1': 'event'},
  ],
};

/// Descriptor for `ExtensionSessionResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List extensionSessionResponseDescriptor = $convert.base64Decode(
    'ChhFeHRlbnNpb25TZXNzaW9uUmVzcG9uc2USGgoIc2VxdWVuY2UYASABKARSCHNlcXVlbmNlEj'
    'cKBmxhdW5jaBgCIAEoCzIdLmNsaWVudHVpLmV4dGVuc2lvbi52MC5MYXVuY2hIAFIGbGF1bmNo'
    'Ej4KB2NoYW5nZWQYAyABKAsyIi5jbGllbnR1aS5leHRlbnNpb24udjAuVmlld0NoYW5nZWRIAF'
    'IHY2hhbmdlZBI0CgVpbnB1dBgEIAEoCzIcLmNsaWVudHVpLmV4dGVuc2lvbi52MC5JbnB1dEgA'
    'UgVpbnB1dBJACgdyZWZyZXNoGAUgASgLMiQuY2xpZW50dWkuZXh0ZW5zaW9uLnYwLlJlZnJlc2'
    'hXaWRnZXRIAFIHcmVmcmVzaBI4CgVjbG9zZRgGIAEoCzIgLmNsaWVudHVpLmV4dGVuc2lvbi52'
    'MC5DbG9zZVZpZXdIAFIFY2xvc2VCBwoFZXZlbnQ=');

@$core.Deprecated('Use helloDescriptor instead')
const Hello$json = {
  '1': 'Hello',
  '2': [
    {'1': 'app_id', '3': 1, '4': 1, '5': 9, '10': 'appId'},
    {'1': 'version', '3': 2, '4': 1, '5': 9, '10': 'version'},
    {
      '1': 'contracts',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Contracts',
      '10': 'contracts'
    },
  ],
};

/// Descriptor for `Hello`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List helloDescriptor = $convert.base64Decode(
    'CgVIZWxsbxIVCgZhcHBfaWQYASABKAlSBWFwcElkEhgKB3ZlcnNpb24YAiABKAlSB3ZlcnNpb2'
    '4SPgoJY29udHJhY3RzGAMgASgLMiAuY2xpZW50dWkuZXh0ZW5zaW9uLnYwLkNvbnRyYWN0c1IJ'
    'Y29udHJhY3Rz');

@$core.Deprecated('Use launchDescriptor instead')
const Launch$json = {
  '1': 'Launch',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {'1': 'locale', '3': 2, '4': 1, '5': 9, '10': 'locale'},
    {'1': 'presentation', '3': 3, '4': 1, '5': 9, '10': 'presentation'},
    {
      '1': 'device',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.DeviceContext',
      '9': 0,
      '10': 'device'
    },
    {'1': 'page_id', '3': 5, '4': 1, '5': 9, '9': 0, '10': 'pageId'},
    {'1': 'settings_id', '3': 6, '4': 1, '5': 9, '9': 0, '10': 'settingsId'},
    {'1': 'widget_id', '3': 7, '4': 1, '5': 9, '9': 0, '10': 'widgetId'},
  ],
  '8': [
    {'1': 'context'},
  ],
};

/// Descriptor for `Launch`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List launchDescriptor = $convert.base64Decode(
    'CgZMYXVuY2gSMgoEdmlldxgBIAEoCzIeLmNsaWVudHVpLmV4dGVuc2lvbi52MC5WaWV3UmVmUg'
    'R2aWV3EhYKBmxvY2FsZRgCIAEoCVIGbG9jYWxlEiIKDHByZXNlbnRhdGlvbhgDIAEoCVIMcHJl'
    'c2VudGF0aW9uEj4KBmRldmljZRgEIAEoCzIkLmNsaWVudHVpLmV4dGVuc2lvbi52MC5EZXZpY2'
    'VDb250ZXh0SABSBmRldmljZRIZCgdwYWdlX2lkGAUgASgJSABSBnBhZ2VJZBIhCgtzZXR0aW5n'
    'c19pZBgGIAEoCUgAUgpzZXR0aW5nc0lkEh0KCXdpZGdldF9pZBgHIAEoCUgAUgh3aWRnZXRJZE'
    'IJCgdjb250ZXh0');

@$core.Deprecated('Use deviceContextDescriptor instead')
const DeviceContext$json = {
  '1': 'DeviceContext',
  '2': [
    {'1': 'action_id', '3': 1, '4': 1, '5': 9, '10': 'actionId'},
    {'1': 'profile_ref', '3': 2, '4': 1, '5': 9, '10': 'profileRef'},
    {'1': 'network_ref', '3': 3, '4': 1, '5': 9, '10': 'networkRef'},
    {'1': 'node_ref', '3': 4, '4': 1, '5': 9, '10': 'nodeRef'},
    {'1': 'resource_ref', '3': 5, '4': 1, '5': 9, '10': 'resourceRef'},
  ],
};

/// Descriptor for `DeviceContext`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deviceContextDescriptor = $convert.base64Decode(
    'Cg1EZXZpY2VDb250ZXh0EhsKCWFjdGlvbl9pZBgBIAEoCVIIYWN0aW9uSWQSHwoLcHJvZmlsZV'
    '9yZWYYAiABKAlSCnByb2ZpbGVSZWYSHwoLbmV0d29ya19yZWYYAyABKAlSCm5ldHdvcmtSZWYS'
    'GQoIbm9kZV9yZWYYBCABKAlSB25vZGVSZWYSIQoMcmVzb3VyY2VfcmVmGAUgASgJUgtyZXNvdX'
    'JjZVJlZg==');

@$core.Deprecated('Use presentDescriptor instead')
const Present$json = {
  '1': 'Present',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {'1': 'title', '3': 2, '4': 1, '5': 9, '10': 'title'},
    {
      '1': 'tab_surface_ref',
      '3': 3,
      '4': 1,
      '5': 12,
      '9': 0,
      '10': 'tabSurfaceRef'
    },
    {'1': 'window_ref', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'windowRef'},
  ],
  '8': [
    {'1': 'presentation'},
  ],
};

/// Descriptor for `Present`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List presentDescriptor = $convert.base64Decode(
    'CgdQcmVzZW50EjIKBHZpZXcYASABKAsyHi5jbGllbnR1aS5leHRlbnNpb24udjAuVmlld1JlZl'
    'IEdmlldxIUCgV0aXRsZRgCIAEoCVIFdGl0bGUSKAoPdGFiX3N1cmZhY2VfcmVmGAMgASgMSABS'
    'DXRhYlN1cmZhY2VSZWYSHwoKd2luZG93X3JlZhgEIAEoCUgAUgl3aW5kb3dSZWZCDgoMcHJlc2'
    'VudGF0aW9u');

@$core.Deprecated('Use viewChangedDescriptor instead')
const ViewChanged$json = {
  '1': 'ViewChanged',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {'1': 'width_px', '3': 2, '4': 1, '5': 13, '10': 'widthPx'},
    {'1': 'height_px', '3': 3, '4': 1, '5': 13, '10': 'heightPx'},
    {'1': 'scale', '3': 4, '4': 1, '5': 1, '10': 'scale'},
    {'1': 'focused', '3': 5, '4': 1, '5': 8, '10': 'focused'},
    {'1': 'visible', '3': 6, '4': 1, '5': 8, '10': 'visible'},
  ],
};

/// Descriptor for `ViewChanged`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List viewChangedDescriptor = $convert.base64Decode(
    'CgtWaWV3Q2hhbmdlZBIyCgR2aWV3GAEgASgLMh4uY2xpZW50dWkuZXh0ZW5zaW9uLnYwLlZpZX'
    'dSZWZSBHZpZXcSGQoId2lkdGhfcHgYAiABKA1SB3dpZHRoUHgSGwoJaGVpZ2h0X3B4GAMgASgN'
    'UghoZWlnaHRQeBIUCgVzY2FsZRgEIAEoAVIFc2NhbGUSGAoHZm9jdXNlZBgFIAEoCFIHZm9jdX'
    'NlZBIYCgd2aXNpYmxlGAYgASgIUgd2aXNpYmxl');

@$core.Deprecated('Use inputDescriptor instead')
const Input$json = {
  '1': 'Input',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {
      '1': 'key',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Key',
      '9': 0,
      '10': 'key'
    },
    {
      '1': 'pointer',
      '3': 3,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.Pointer',
      '9': 0,
      '10': 'pointer'
    },
    {'1': 'text', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'text'},
  ],
  '8': [
    {'1': 'event'},
  ],
};

/// Descriptor for `Input`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inputDescriptor = $convert.base64Decode(
    'CgVJbnB1dBIyCgR2aWV3GAEgASgLMh4uY2xpZW50dWkuZXh0ZW5zaW9uLnYwLlZpZXdSZWZSBH'
    'ZpZXcSLgoDa2V5GAIgASgLMhouY2xpZW50dWkuZXh0ZW5zaW9uLnYwLktleUgAUgNrZXkSOgoH'
    'cG9pbnRlchgDIAEoCzIeLmNsaWVudHVpLmV4dGVuc2lvbi52MC5Qb2ludGVySABSB3BvaW50ZX'
    'ISFAoEdGV4dBgEIAEoCUgAUgR0ZXh0QgcKBWV2ZW50');

@$core.Deprecated('Use keyDescriptor instead')
const Key$json = {
  '1': 'Key',
  '2': [
    {'1': 'scan_code', '3': 1, '4': 1, '5': 13, '10': 'scanCode'},
    {'1': 'pressed', '3': 2, '4': 1, '5': 8, '10': 'pressed'},
    {'1': 'extended', '3': 3, '4': 1, '5': 8, '10': 'extended'},
  ],
};

/// Descriptor for `Key`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List keyDescriptor = $convert.base64Decode(
    'CgNLZXkSGwoJc2Nhbl9jb2RlGAEgASgNUghzY2FuQ29kZRIYCgdwcmVzc2VkGAIgASgIUgdwcm'
    'Vzc2VkEhoKCGV4dGVuZGVkGAMgASgIUghleHRlbmRlZA==');

@$core.Deprecated('Use pointerDescriptor instead')
const Pointer$json = {
  '1': 'Pointer',
  '2': [
    {'1': 'x_px', '3': 1, '4': 1, '5': 17, '10': 'xPx'},
    {'1': 'y_px', '3': 2, '4': 1, '5': 17, '10': 'yPx'},
    {'1': 'buttons', '3': 3, '4': 1, '5': 13, '10': 'buttons'},
    {'1': 'wheel_x', '3': 4, '4': 1, '5': 17, '10': 'wheelX'},
    {'1': 'wheel_y', '3': 5, '4': 1, '5': 17, '10': 'wheelY'},
  ],
};

/// Descriptor for `Pointer`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pointerDescriptor = $convert.base64Decode(
    'CgdQb2ludGVyEhEKBHhfcHgYASABKBFSA3hQeBIRCgR5X3B4GAIgASgRUgN5UHgSGAoHYnV0dG'
    '9ucxgDIAEoDVIHYnV0dG9ucxIXCgd3aGVlbF94GAQgASgRUgZ3aGVlbFgSFwoHd2hlZWxfeRgF'
    'IAEoEVIGd2hlZWxZ');

@$core.Deprecated('Use viewStateDescriptor instead')
const ViewState$json = {
  '1': 'ViewState',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {
      '1': 'phase',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.clientui.extension.v0.ViewPhase',
      '10': 'phase'
    },
    {'1': 'reason_key', '3': 3, '4': 1, '5': 9, '10': 'reasonKey'},
  ],
};

/// Descriptor for `ViewState`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List viewStateDescriptor = $convert.base64Decode(
    'CglWaWV3U3RhdGUSMgoEdmlldxgBIAEoCzIeLmNsaWVudHVpLmV4dGVuc2lvbi52MC5WaWV3Um'
    'VmUgR2aWV3EjYKBXBoYXNlGAIgASgOMiAuY2xpZW50dWkuZXh0ZW5zaW9uLnYwLlZpZXdQaGFz'
    'ZVIFcGhhc2USHQoKcmVhc29uX2tleRgDIAEoCVIJcmVhc29uS2V5');

@$core.Deprecated('Use refreshWidgetDescriptor instead')
const RefreshWidget$json = {
  '1': 'RefreshWidget',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {'1': 'instance_id', '3': 2, '4': 1, '5': 9, '10': 'instanceId'},
    {'1': 'scope_ref', '3': 3, '4': 1, '5': 9, '10': 'scopeRef'},
  ],
};

/// Descriptor for `RefreshWidget`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List refreshWidgetDescriptor = $convert.base64Decode(
    'Cg1SZWZyZXNoV2lkZ2V0EjIKBHZpZXcYASABKAsyHi5jbGllbnR1aS5leHRlbnNpb24udjAuVm'
    'lld1JlZlIEdmlldxIfCgtpbnN0YW5jZV9pZBgCIAEoCVIKaW5zdGFuY2VJZBIbCglzY29wZV9y'
    'ZWYYAyABKAlSCHNjb3BlUmVm');

@$core.Deprecated('Use widgetModelDescriptor instead')
const WidgetModel$json = {
  '1': 'WidgetModel',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
    {'1': 'instance_id', '3': 2, '4': 1, '5': 9, '10': 'instanceId'},
    {'1': 'revision', '3': 3, '4': 1, '5': 4, '10': 'revision'},
    {
      '1': 'rows',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.clientui.extension.v0.WidgetRow',
      '10': 'rows'
    },
  ],
};

/// Descriptor for `WidgetModel`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List widgetModelDescriptor = $convert.base64Decode(
    'CgtXaWRnZXRNb2RlbBIyCgR2aWV3GAEgASgLMh4uY2xpZW50dWkuZXh0ZW5zaW9uLnYwLlZpZX'
    'dSZWZSBHZpZXcSHwoLaW5zdGFuY2VfaWQYAiABKAlSCmluc3RhbmNlSWQSGgoIcmV2aXNpb24Y'
    'AyABKARSCHJldmlzaW9uEjQKBHJvd3MYBCADKAsyIC5jbGllbnR1aS5leHRlbnNpb24udjAuV2'
    'lkZ2V0Um93UgRyb3dz');

@$core.Deprecated('Use widgetRowDescriptor instead')
const WidgetRow$json = {
  '1': 'WidgetRow',
  '2': [
    {'1': 'text', '3': 1, '4': 1, '5': 9, '10': 'text'},
    {'1': 'icon_key', '3': 2, '4': 1, '5': 9, '10': 'iconKey'},
    {'1': 'target_ref', '3': 3, '4': 1, '5': 9, '10': 'targetRef'},
    {'1': 'action_id', '3': 4, '4': 1, '5': 9, '10': 'actionId'},
  ],
};

/// Descriptor for `WidgetRow`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List widgetRowDescriptor = $convert.base64Decode(
    'CglXaWRnZXRSb3cSEgoEdGV4dBgBIAEoCVIEdGV4dBIZCghpY29uX2tleRgCIAEoCVIHaWNvbk'
    'tleRIdCgp0YXJnZXRfcmVmGAMgASgJUgl0YXJnZXRSZWYSGwoJYWN0aW9uX2lkGAQgASgJUghh'
    'Y3Rpb25JZA==');

@$core.Deprecated('Use closeViewDescriptor instead')
const CloseView$json = {
  '1': 'CloseView',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
  ],
};

/// Descriptor for `CloseView`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List closeViewDescriptor = $convert.base64Decode(
    'CglDbG9zZVZpZXcSMgoEdmlldxgBIAEoCzIeLmNsaWVudHVpLmV4dGVuc2lvbi52MC5WaWV3Um'
    'VmUgR2aWV3');

@$core.Deprecated('Use viewClosedDescriptor instead')
const ViewClosed$json = {
  '1': 'ViewClosed',
  '2': [
    {
      '1': 'view',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.clientui.extension.v0.ViewRef',
      '10': 'view'
    },
  ],
};

/// Descriptor for `ViewClosed`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List viewClosedDescriptor = $convert.base64Decode(
    'CgpWaWV3Q2xvc2VkEjIKBHZpZXcYASABKAsyHi5jbGllbnR1aS5leHRlbnNpb24udjAuVmlld1'
    'JlZlIEdmlldw==');
