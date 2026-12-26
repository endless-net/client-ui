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

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'extension.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'extension.pbenum.dart';

/// Signed package metadata, decoded as strict protobuf JSON before execution.
/// Reject unknown capabilities, incompatible contracts and duplicate IDs.
class AppManifest extends $pb.GeneratedMessage {
  factory AppManifest({
    $core.String? appId,
    $core.String? version,
    $core.String? entry,
    Contracts? contracts,
    $core.Iterable<$core.String>? permissions,
    $core.Iterable<DeviceAction>? actions,
    $core.Iterable<Widget>? widgets,
    $core.Iterable<Page>? pages,
    $core.Iterable<Page>? settings,
  }) {
    final result = create();
    if (appId != null) result.appId = appId;
    if (version != null) result.version = version;
    if (entry != null) result.entry = entry;
    if (contracts != null) result.contracts = contracts;
    if (permissions != null) result.permissions.addAll(permissions);
    if (actions != null) result.actions.addAll(actions);
    if (widgets != null) result.widgets.addAll(widgets);
    if (pages != null) result.pages.addAll(pages);
    if (settings != null) result.settings.addAll(settings);
    return result;
  }

  AppManifest._();

  factory AppManifest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory AppManifest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'AppManifest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'appId')
    ..aOS(2, _omitFieldNames ? '' : 'version')
    ..aOS(3, _omitFieldNames ? '' : 'entry')
    ..aOM<Contracts>(4, _omitFieldNames ? '' : 'contracts',
        subBuilder: Contracts.create)
    ..pPS(5, _omitFieldNames ? '' : 'permissions')
    ..pPM<DeviceAction>(6, _omitFieldNames ? '' : 'actions',
        subBuilder: DeviceAction.create)
    ..pPM<Widget>(7, _omitFieldNames ? '' : 'widgets',
        subBuilder: Widget.create)
    ..pPM<Page>(8, _omitFieldNames ? '' : 'pages', subBuilder: Page.create)
    ..pPM<Page>(9, _omitFieldNames ? '' : 'settings', subBuilder: Page.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AppManifest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  AppManifest copyWith(void Function(AppManifest) updates) =>
      super.copyWith((message) => updates(message as AppManifest))
          as AppManifest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AppManifest create() => AppManifest._();
  @$core.override
  AppManifest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static AppManifest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<AppManifest>(create);
  static AppManifest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get appId => $_getSZ(0);
  @$pb.TagNumber(1)
  set appId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAppId() => $_has(0);
  @$pb.TagNumber(1)
  void clearAppId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get version => $_getSZ(1);
  @$pb.TagNumber(2)
  set version($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasVersion() => $_has(1);
  @$pb.TagNumber(2)
  void clearVersion() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get entry => $_getSZ(2);
  @$pb.TagNumber(3)
  set entry($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasEntry() => $_has(2);
  @$pb.TagNumber(3)
  void clearEntry() => $_clearField(3);

  @$pb.TagNumber(4)
  Contracts get contracts => $_getN(3);
  @$pb.TagNumber(4)
  set contracts(Contracts value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasContracts() => $_has(3);
  @$pb.TagNumber(4)
  void clearContracts() => $_clearField(4);
  @$pb.TagNumber(4)
  Contracts ensureContracts() => $_ensure(3);

  @$pb.TagNumber(5)
  $pb.PbList<$core.String> get permissions => $_getList(4);

  @$pb.TagNumber(6)
  $pb.PbList<DeviceAction> get actions => $_getList(5);

  @$pb.TagNumber(7)
  $pb.PbList<Widget> get widgets => $_getList(6);

  @$pb.TagNumber(8)
  $pb.PbList<Page> get pages => $_getList(7);

  @$pb.TagNumber(9)
  $pb.PbList<Page> get settings => $_getList(8);
}

class Contracts extends $pb.GeneratedMessage {
  factory Contracts({
    $core.String? core,
    $core.String? ui,
  }) {
    final result = create();
    if (core != null) result.core = core;
    if (ui != null) result.ui = ui;
    return result;
  }

  Contracts._();

  factory Contracts.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Contracts.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Contracts',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'core')
    ..aOS(2, _omitFieldNames ? '' : 'ui')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Contracts clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Contracts copyWith(void Function(Contracts) updates) =>
      super.copyWith((message) => updates(message as Contracts)) as Contracts;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Contracts create() => Contracts._();
  @$core.override
  Contracts createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Contracts getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Contracts>(create);
  static Contracts? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get core => $_getSZ(0);
  @$pb.TagNumber(1)
  set core($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCore() => $_has(0);
  @$pb.TagNumber(1)
  void clearCore() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get ui => $_getSZ(1);
  @$pb.TagNumber(2)
  set ui($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasUi() => $_has(1);
  @$pb.TagNumber(2)
  void clearUi() => $_clearField(2);
}

class DeviceAction extends $pb.GeneratedMessage {
  factory DeviceAction({
    $core.String? id,
    $core.String? slot,
    $core.String? kind,
    $core.String? labelKey,
    $core.Iterable<$core.String>? presentations,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (slot != null) result.slot = slot;
    if (kind != null) result.kind = kind;
    if (labelKey != null) result.labelKey = labelKey;
    if (presentations != null) result.presentations.addAll(presentations);
    return result;
  }

  DeviceAction._();

  factory DeviceAction.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeviceAction.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeviceAction',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'slot')
    ..aOS(3, _omitFieldNames ? '' : 'kind')
    ..aOS(4, _omitFieldNames ? '' : 'labelKey')
    ..pPS(5, _omitFieldNames ? '' : 'presentations')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceAction clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceAction copyWith(void Function(DeviceAction) updates) =>
      super.copyWith((message) => updates(message as DeviceAction))
          as DeviceAction;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeviceAction create() => DeviceAction._();
  @$core.override
  DeviceAction createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeviceAction getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeviceAction>(create);
  static DeviceAction? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get slot => $_getSZ(1);
  @$pb.TagNumber(2)
  set slot($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSlot() => $_has(1);
  @$pb.TagNumber(2)
  void clearSlot() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get kind => $_getSZ(2);
  @$pb.TagNumber(3)
  set kind($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasKind() => $_has(2);
  @$pb.TagNumber(3)
  void clearKind() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get labelKey => $_getSZ(3);
  @$pb.TagNumber(4)
  set labelKey($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasLabelKey() => $_has(3);
  @$pb.TagNumber(4)
  void clearLabelKey() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbList<$core.String> get presentations => $_getList(4);
}

class Widget extends $pb.GeneratedMessage {
  factory Widget({
    $core.String? id,
    $core.String? template,
    $core.String? action,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (template != null) result.template = template;
    if (action != null) result.action = action;
    return result;
  }

  Widget._();

  factory Widget.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Widget.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Widget',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'template')
    ..aOS(3, _omitFieldNames ? '' : 'action')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Widget clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Widget copyWith(void Function(Widget) updates) =>
      super.copyWith((message) => updates(message as Widget)) as Widget;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Widget create() => Widget._();
  @$core.override
  Widget createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Widget getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Widget>(create);
  static Widget? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get template => $_getSZ(1);
  @$pb.TagNumber(2)
  set template($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTemplate() => $_has(1);
  @$pb.TagNumber(2)
  void clearTemplate() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get action => $_getSZ(2);
  @$pb.TagNumber(3)
  set action($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAction() => $_has(2);
  @$pb.TagNumber(3)
  void clearAction() => $_clearField(3);
}

class Page extends $pb.GeneratedMessage {
  factory Page({
    $core.String? id,
    $core.String? labelKey,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (labelKey != null) result.labelKey = labelKey;
    return result;
  }

  Page._();

  factory Page.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Page.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Page',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'labelKey')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Page clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Page copyWith(void Function(Page) updates) =>
      super.copyWith((message) => updates(message as Page)) as Page;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Page create() => Page._();
  @$core.override
  Page createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Page getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Page>(create);
  static Page? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get labelKey => $_getSZ(1);
  @$pb.TagNumber(2)
  set labelKey($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLabelKey() => $_has(1);
  @$pb.TagNumber(2)
  void clearLabelKey() => $_clearField(2);
}

/// Sequence increases independently per direction. A closed view cannot be
/// reused. Check the authenticated connection before resolving any ID.
class ViewRef extends $pb.GeneratedMessage {
  factory ViewRef({
    $core.String? launchId,
    $core.String? viewId,
  }) {
    final result = create();
    if (launchId != null) result.launchId = launchId;
    if (viewId != null) result.viewId = viewId;
    return result;
  }

  ViewRef._();

  factory ViewRef.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ViewRef.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ViewRef',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'launchId')
    ..aOS(2, _omitFieldNames ? '' : 'viewId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewRef clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewRef copyWith(void Function(ViewRef) updates) =>
      super.copyWith((message) => updates(message as ViewRef)) as ViewRef;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ViewRef create() => ViewRef._();
  @$core.override
  ViewRef createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ViewRef getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ViewRef>(create);
  static ViewRef? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get launchId => $_getSZ(0);
  @$pb.TagNumber(1)
  set launchId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasLaunchId() => $_has(0);
  @$pb.TagNumber(1)
  void clearLaunchId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get viewId => $_getSZ(1);
  @$pb.TagNumber(2)
  set viewId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasViewId() => $_has(1);
  @$pb.TagNumber(2)
  void clearViewId() => $_clearField(2);
}

enum ExtensionSessionRequest_Event {
  hello,
  present,
  state,
  widget,
  closed,
  notSet
}

class ExtensionSessionRequest extends $pb.GeneratedMessage {
  factory ExtensionSessionRequest({
    $fixnum.Int64? sequence,
    Hello? hello,
    Present? present,
    ViewState? state,
    WidgetModel? widget,
    ViewClosed? closed,
  }) {
    final result = create();
    if (sequence != null) result.sequence = sequence;
    if (hello != null) result.hello = hello;
    if (present != null) result.present = present;
    if (state != null) result.state = state;
    if (widget != null) result.widget = widget;
    if (closed != null) result.closed = closed;
    return result;
  }

  ExtensionSessionRequest._();

  factory ExtensionSessionRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ExtensionSessionRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, ExtensionSessionRequest_Event>
      _ExtensionSessionRequest_EventByTag = {
    2: ExtensionSessionRequest_Event.hello,
    3: ExtensionSessionRequest_Event.present,
    4: ExtensionSessionRequest_Event.state,
    5: ExtensionSessionRequest_Event.widget,
    6: ExtensionSessionRequest_Event.closed,
    0: ExtensionSessionRequest_Event.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionSessionRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..oo(0, [2, 3, 4, 5, 6])
    ..a<$fixnum.Int64>(
        1, _omitFieldNames ? '' : 'sequence', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOM<Hello>(2, _omitFieldNames ? '' : 'hello', subBuilder: Hello.create)
    ..aOM<Present>(3, _omitFieldNames ? '' : 'present',
        subBuilder: Present.create)
    ..aOM<ViewState>(4, _omitFieldNames ? '' : 'state',
        subBuilder: ViewState.create)
    ..aOM<WidgetModel>(5, _omitFieldNames ? '' : 'widget',
        subBuilder: WidgetModel.create)
    ..aOM<ViewClosed>(6, _omitFieldNames ? '' : 'closed',
        subBuilder: ViewClosed.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionSessionRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionSessionRequest copyWith(
          void Function(ExtensionSessionRequest) updates) =>
      super.copyWith((message) => updates(message as ExtensionSessionRequest))
          as ExtensionSessionRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ExtensionSessionRequest create() => ExtensionSessionRequest._();
  @$core.override
  ExtensionSessionRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ExtensionSessionRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionSessionRequest>(create);
  static ExtensionSessionRequest? _defaultInstance;

  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  ExtensionSessionRequest_Event whichEvent() =>
      _ExtensionSessionRequest_EventByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  void clearEvent() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $fixnum.Int64 get sequence => $_getI64(0);
  @$pb.TagNumber(1)
  set sequence($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSequence() => $_has(0);
  @$pb.TagNumber(1)
  void clearSequence() => $_clearField(1);

  @$pb.TagNumber(2)
  Hello get hello => $_getN(1);
  @$pb.TagNumber(2)
  set hello(Hello value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasHello() => $_has(1);
  @$pb.TagNumber(2)
  void clearHello() => $_clearField(2);
  @$pb.TagNumber(2)
  Hello ensureHello() => $_ensure(1);

  @$pb.TagNumber(3)
  Present get present => $_getN(2);
  @$pb.TagNumber(3)
  set present(Present value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasPresent() => $_has(2);
  @$pb.TagNumber(3)
  void clearPresent() => $_clearField(3);
  @$pb.TagNumber(3)
  Present ensurePresent() => $_ensure(2);

  @$pb.TagNumber(4)
  ViewState get state => $_getN(3);
  @$pb.TagNumber(4)
  set state(ViewState value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasState() => $_has(3);
  @$pb.TagNumber(4)
  void clearState() => $_clearField(4);
  @$pb.TagNumber(4)
  ViewState ensureState() => $_ensure(3);

  @$pb.TagNumber(5)
  WidgetModel get widget => $_getN(4);
  @$pb.TagNumber(5)
  set widget(WidgetModel value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasWidget() => $_has(4);
  @$pb.TagNumber(5)
  void clearWidget() => $_clearField(5);
  @$pb.TagNumber(5)
  WidgetModel ensureWidget() => $_ensure(4);

  @$pb.TagNumber(6)
  ViewClosed get closed => $_getN(5);
  @$pb.TagNumber(6)
  set closed(ViewClosed value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasClosed() => $_has(5);
  @$pb.TagNumber(6)
  void clearClosed() => $_clearField(6);
  @$pb.TagNumber(6)
  ViewClosed ensureClosed() => $_ensure(5);
}

enum ExtensionSessionResponse_Event {
  launch,
  changed,
  input,
  refresh,
  close,
  notSet
}

class ExtensionSessionResponse extends $pb.GeneratedMessage {
  factory ExtensionSessionResponse({
    $fixnum.Int64? sequence,
    Launch? launch,
    ViewChanged? changed,
    Input? input,
    RefreshWidget? refresh,
    CloseView? close,
  }) {
    final result = create();
    if (sequence != null) result.sequence = sequence;
    if (launch != null) result.launch = launch;
    if (changed != null) result.changed = changed;
    if (input != null) result.input = input;
    if (refresh != null) result.refresh = refresh;
    if (close != null) result.close = close;
    return result;
  }

  ExtensionSessionResponse._();

  factory ExtensionSessionResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ExtensionSessionResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, ExtensionSessionResponse_Event>
      _ExtensionSessionResponse_EventByTag = {
    2: ExtensionSessionResponse_Event.launch,
    3: ExtensionSessionResponse_Event.changed,
    4: ExtensionSessionResponse_Event.input,
    5: ExtensionSessionResponse_Event.refresh,
    6: ExtensionSessionResponse_Event.close,
    0: ExtensionSessionResponse_Event.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExtensionSessionResponse',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..oo(0, [2, 3, 4, 5, 6])
    ..a<$fixnum.Int64>(
        1, _omitFieldNames ? '' : 'sequence', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOM<Launch>(2, _omitFieldNames ? '' : 'launch', subBuilder: Launch.create)
    ..aOM<ViewChanged>(3, _omitFieldNames ? '' : 'changed',
        subBuilder: ViewChanged.create)
    ..aOM<Input>(4, _omitFieldNames ? '' : 'input', subBuilder: Input.create)
    ..aOM<RefreshWidget>(5, _omitFieldNames ? '' : 'refresh',
        subBuilder: RefreshWidget.create)
    ..aOM<CloseView>(6, _omitFieldNames ? '' : 'close',
        subBuilder: CloseView.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionSessionResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExtensionSessionResponse copyWith(
          void Function(ExtensionSessionResponse) updates) =>
      super.copyWith((message) => updates(message as ExtensionSessionResponse))
          as ExtensionSessionResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ExtensionSessionResponse create() => ExtensionSessionResponse._();
  @$core.override
  ExtensionSessionResponse createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ExtensionSessionResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ExtensionSessionResponse>(create);
  static ExtensionSessionResponse? _defaultInstance;

  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  ExtensionSessionResponse_Event whichEvent() =>
      _ExtensionSessionResponse_EventByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  void clearEvent() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $fixnum.Int64 get sequence => $_getI64(0);
  @$pb.TagNumber(1)
  set sequence($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSequence() => $_has(0);
  @$pb.TagNumber(1)
  void clearSequence() => $_clearField(1);

  @$pb.TagNumber(2)
  Launch get launch => $_getN(1);
  @$pb.TagNumber(2)
  set launch(Launch value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasLaunch() => $_has(1);
  @$pb.TagNumber(2)
  void clearLaunch() => $_clearField(2);
  @$pb.TagNumber(2)
  Launch ensureLaunch() => $_ensure(1);

  @$pb.TagNumber(3)
  ViewChanged get changed => $_getN(2);
  @$pb.TagNumber(3)
  set changed(ViewChanged value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasChanged() => $_has(2);
  @$pb.TagNumber(3)
  void clearChanged() => $_clearField(3);
  @$pb.TagNumber(3)
  ViewChanged ensureChanged() => $_ensure(2);

  @$pb.TagNumber(4)
  Input get input => $_getN(3);
  @$pb.TagNumber(4)
  set input(Input value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasInput() => $_has(3);
  @$pb.TagNumber(4)
  void clearInput() => $_clearField(4);
  @$pb.TagNumber(4)
  Input ensureInput() => $_ensure(3);

  @$pb.TagNumber(5)
  RefreshWidget get refresh => $_getN(4);
  @$pb.TagNumber(5)
  set refresh(RefreshWidget value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasRefresh() => $_has(4);
  @$pb.TagNumber(5)
  void clearRefresh() => $_clearField(5);
  @$pb.TagNumber(5)
  RefreshWidget ensureRefresh() => $_ensure(4);

  @$pb.TagNumber(6)
  CloseView get close => $_getN(5);
  @$pb.TagNumber(6)
  set close(CloseView value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasClose() => $_has(5);
  @$pb.TagNumber(6)
  void clearClose() => $_clearField(6);
  @$pb.TagNumber(6)
  CloseView ensureClose() => $_ensure(5);
}

class Hello extends $pb.GeneratedMessage {
  factory Hello({
    $core.String? appId,
    $core.String? version,
    Contracts? contracts,
  }) {
    final result = create();
    if (appId != null) result.appId = appId;
    if (version != null) result.version = version;
    if (contracts != null) result.contracts = contracts;
    return result;
  }

  Hello._();

  factory Hello.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Hello.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Hello',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'appId')
    ..aOS(2, _omitFieldNames ? '' : 'version')
    ..aOM<Contracts>(3, _omitFieldNames ? '' : 'contracts',
        subBuilder: Contracts.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Hello clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Hello copyWith(void Function(Hello) updates) =>
      super.copyWith((message) => updates(message as Hello)) as Hello;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Hello create() => Hello._();
  @$core.override
  Hello createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Hello getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Hello>(create);
  static Hello? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get appId => $_getSZ(0);
  @$pb.TagNumber(1)
  set appId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAppId() => $_has(0);
  @$pb.TagNumber(1)
  void clearAppId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get version => $_getSZ(1);
  @$pb.TagNumber(2)
  set version($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasVersion() => $_has(1);
  @$pb.TagNumber(2)
  void clearVersion() => $_clearField(2);

  @$pb.TagNumber(3)
  Contracts get contracts => $_getN(2);
  @$pb.TagNumber(3)
  set contracts(Contracts value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasContracts() => $_has(2);
  @$pb.TagNumber(3)
  void clearContracts() => $_clearField(3);
  @$pb.TagNumber(3)
  Contracts ensureContracts() => $_ensure(2);
}

enum Launch_Context { device, pageId, settingsId, widgetId, notSet }

class Launch extends $pb.GeneratedMessage {
  factory Launch({
    ViewRef? view,
    $core.String? locale,
    $core.String? presentation,
    DeviceContext? device,
    $core.String? pageId,
    $core.String? settingsId,
    $core.String? widgetId,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (locale != null) result.locale = locale;
    if (presentation != null) result.presentation = presentation;
    if (device != null) result.device = device;
    if (pageId != null) result.pageId = pageId;
    if (settingsId != null) result.settingsId = settingsId;
    if (widgetId != null) result.widgetId = widgetId;
    return result;
  }

  Launch._();

  factory Launch.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Launch.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, Launch_Context> _Launch_ContextByTag = {
    4: Launch_Context.device,
    5: Launch_Context.pageId,
    6: Launch_Context.settingsId,
    7: Launch_Context.widgetId,
    0: Launch_Context.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Launch',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..oo(0, [4, 5, 6, 7])
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aOS(2, _omitFieldNames ? '' : 'locale')
    ..aOS(3, _omitFieldNames ? '' : 'presentation')
    ..aOM<DeviceContext>(4, _omitFieldNames ? '' : 'device',
        subBuilder: DeviceContext.create)
    ..aOS(5, _omitFieldNames ? '' : 'pageId')
    ..aOS(6, _omitFieldNames ? '' : 'settingsId')
    ..aOS(7, _omitFieldNames ? '' : 'widgetId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Launch clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Launch copyWith(void Function(Launch) updates) =>
      super.copyWith((message) => updates(message as Launch)) as Launch;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Launch create() => Launch._();
  @$core.override
  Launch createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Launch getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Launch>(create);
  static Launch? _defaultInstance;

  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  @$pb.TagNumber(7)
  Launch_Context whichContext() => _Launch_ContextByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(4)
  @$pb.TagNumber(5)
  @$pb.TagNumber(6)
  @$pb.TagNumber(7)
  void clearContext() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.String get locale => $_getSZ(1);
  @$pb.TagNumber(2)
  set locale($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLocale() => $_has(1);
  @$pb.TagNumber(2)
  void clearLocale() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get presentation => $_getSZ(2);
  @$pb.TagNumber(3)
  set presentation($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPresentation() => $_has(2);
  @$pb.TagNumber(3)
  void clearPresentation() => $_clearField(3);

  @$pb.TagNumber(4)
  DeviceContext get device => $_getN(3);
  @$pb.TagNumber(4)
  set device(DeviceContext value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasDevice() => $_has(3);
  @$pb.TagNumber(4)
  void clearDevice() => $_clearField(4);
  @$pb.TagNumber(4)
  DeviceContext ensureDevice() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.String get pageId => $_getSZ(4);
  @$pb.TagNumber(5)
  set pageId($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasPageId() => $_has(4);
  @$pb.TagNumber(5)
  void clearPageId() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get settingsId => $_getSZ(5);
  @$pb.TagNumber(6)
  set settingsId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasSettingsId() => $_has(5);
  @$pb.TagNumber(6)
  void clearSettingsId() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get widgetId => $_getSZ(6);
  @$pb.TagNumber(7)
  set widgetId($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasWidgetId() => $_has(6);
  @$pb.TagNumber(7)
  void clearWidgetId() => $_clearField(7);
}

class DeviceContext extends $pb.GeneratedMessage {
  factory DeviceContext({
    $core.String? actionId,
    $core.String? profileRef,
    $core.String? networkRef,
    $core.String? nodeRef,
    $core.String? resourceRef,
  }) {
    final result = create();
    if (actionId != null) result.actionId = actionId;
    if (profileRef != null) result.profileRef = profileRef;
    if (networkRef != null) result.networkRef = networkRef;
    if (nodeRef != null) result.nodeRef = nodeRef;
    if (resourceRef != null) result.resourceRef = resourceRef;
    return result;
  }

  DeviceContext._();

  factory DeviceContext.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeviceContext.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeviceContext',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'actionId')
    ..aOS(2, _omitFieldNames ? '' : 'profileRef')
    ..aOS(3, _omitFieldNames ? '' : 'networkRef')
    ..aOS(4, _omitFieldNames ? '' : 'nodeRef')
    ..aOS(5, _omitFieldNames ? '' : 'resourceRef')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceContext clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeviceContext copyWith(void Function(DeviceContext) updates) =>
      super.copyWith((message) => updates(message as DeviceContext))
          as DeviceContext;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeviceContext create() => DeviceContext._();
  @$core.override
  DeviceContext createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeviceContext getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeviceContext>(create);
  static DeviceContext? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get actionId => $_getSZ(0);
  @$pb.TagNumber(1)
  set actionId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasActionId() => $_has(0);
  @$pb.TagNumber(1)
  void clearActionId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get profileRef => $_getSZ(1);
  @$pb.TagNumber(2)
  set profileRef($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasProfileRef() => $_has(1);
  @$pb.TagNumber(2)
  void clearProfileRef() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get networkRef => $_getSZ(2);
  @$pb.TagNumber(3)
  set networkRef($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasNetworkRef() => $_has(2);
  @$pb.TagNumber(3)
  void clearNetworkRef() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get nodeRef => $_getSZ(3);
  @$pb.TagNumber(4)
  set nodeRef($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasNodeRef() => $_has(3);
  @$pb.TagNumber(4)
  void clearNodeRef() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get resourceRef => $_getSZ(4);
  @$pb.TagNumber(5)
  set resourceRef($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasResourceRef() => $_has(4);
  @$pb.TagNumber(5)
  void clearResourceRef() => $_clearField(5);
}

enum Present_Presentation { tabSurfaceRef, windowRef, notSet }

class Present extends $pb.GeneratedMessage {
  factory Present({
    ViewRef? view,
    $core.String? title,
    $core.List<$core.int>? tabSurfaceRef,
    $core.String? windowRef,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (title != null) result.title = title;
    if (tabSurfaceRef != null) result.tabSurfaceRef = tabSurfaceRef;
    if (windowRef != null) result.windowRef = windowRef;
    return result;
  }

  Present._();

  factory Present.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Present.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, Present_Presentation>
      _Present_PresentationByTag = {
    3: Present_Presentation.tabSurfaceRef,
    4: Present_Presentation.windowRef,
    0: Present_Presentation.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Present',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..oo(0, [3, 4])
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aOS(2, _omitFieldNames ? '' : 'title')
    ..a<$core.List<$core.int>>(
        3, _omitFieldNames ? '' : 'tabSurfaceRef', $pb.PbFieldType.OY)
    ..aOS(4, _omitFieldNames ? '' : 'windowRef')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Present clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Present copyWith(void Function(Present) updates) =>
      super.copyWith((message) => updates(message as Present)) as Present;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Present create() => Present._();
  @$core.override
  Present createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Present getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Present>(create);
  static Present? _defaultInstance;

  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  Present_Presentation whichPresentation() =>
      _Present_PresentationByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  void clearPresentation() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.String get title => $_getSZ(1);
  @$pb.TagNumber(2)
  set title($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTitle() => $_has(1);
  @$pb.TagNumber(2)
  void clearTitle() => $_clearField(2);

  /// Opaque local reference to a surface verified for this process.
  @$pb.TagNumber(3)
  $core.List<$core.int> get tabSurfaceRef => $_getN(2);
  @$pb.TagNumber(3)
  set tabSurfaceRef($core.List<$core.int> value) => $_setBytes(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTabSurfaceRef() => $_has(2);
  @$pb.TagNumber(3)
  void clearTabSurfaceRef() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get windowRef => $_getSZ(3);
  @$pb.TagNumber(4)
  set windowRef($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasWindowRef() => $_has(3);
  @$pb.TagNumber(4)
  void clearWindowRef() => $_clearField(4);
}

class ViewChanged extends $pb.GeneratedMessage {
  factory ViewChanged({
    ViewRef? view,
    $core.int? widthPx,
    $core.int? heightPx,
    $core.double? scale,
    $core.bool? focused,
    $core.bool? visible,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (widthPx != null) result.widthPx = widthPx;
    if (heightPx != null) result.heightPx = heightPx;
    if (scale != null) result.scale = scale;
    if (focused != null) result.focused = focused;
    if (visible != null) result.visible = visible;
    return result;
  }

  ViewChanged._();

  factory ViewChanged.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ViewChanged.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ViewChanged',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aI(2, _omitFieldNames ? '' : 'widthPx', fieldType: $pb.PbFieldType.OU3)
    ..aI(3, _omitFieldNames ? '' : 'heightPx', fieldType: $pb.PbFieldType.OU3)
    ..aD(4, _omitFieldNames ? '' : 'scale')
    ..aOB(5, _omitFieldNames ? '' : 'focused')
    ..aOB(6, _omitFieldNames ? '' : 'visible')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewChanged clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewChanged copyWith(void Function(ViewChanged) updates) =>
      super.copyWith((message) => updates(message as ViewChanged))
          as ViewChanged;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ViewChanged create() => ViewChanged._();
  @$core.override
  ViewChanged createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ViewChanged getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ViewChanged>(create);
  static ViewChanged? _defaultInstance;

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get widthPx => $_getIZ(1);
  @$pb.TagNumber(2)
  set widthPx($core.int value) => $_setUnsignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasWidthPx() => $_has(1);
  @$pb.TagNumber(2)
  void clearWidthPx() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get heightPx => $_getIZ(2);
  @$pb.TagNumber(3)
  set heightPx($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHeightPx() => $_has(2);
  @$pb.TagNumber(3)
  void clearHeightPx() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.double get scale => $_getN(3);
  @$pb.TagNumber(4)
  set scale($core.double value) => $_setDouble(3, value);
  @$pb.TagNumber(4)
  $core.bool hasScale() => $_has(3);
  @$pb.TagNumber(4)
  void clearScale() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.bool get focused => $_getBF(4);
  @$pb.TagNumber(5)
  set focused($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasFocused() => $_has(4);
  @$pb.TagNumber(5)
  void clearFocused() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get visible => $_getBF(5);
  @$pb.TagNumber(6)
  set visible($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasVisible() => $_has(5);
  @$pb.TagNumber(6)
  void clearVisible() => $_clearField(6);
}

enum Input_Event { key, pointer, text, notSet }

class Input extends $pb.GeneratedMessage {
  factory Input({
    ViewRef? view,
    Key? key,
    Pointer? pointer,
    $core.String? text,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (key != null) result.key = key;
    if (pointer != null) result.pointer = pointer;
    if (text != null) result.text = text;
    return result;
  }

  Input._();

  factory Input.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Input.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, Input_Event> _Input_EventByTag = {
    2: Input_Event.key,
    3: Input_Event.pointer,
    4: Input_Event.text,
    0: Input_Event.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Input',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..oo(0, [2, 3, 4])
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aOM<Key>(2, _omitFieldNames ? '' : 'key', subBuilder: Key.create)
    ..aOM<Pointer>(3, _omitFieldNames ? '' : 'pointer',
        subBuilder: Pointer.create)
    ..aOS(4, _omitFieldNames ? '' : 'text')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Input clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Input copyWith(void Function(Input) updates) =>
      super.copyWith((message) => updates(message as Input)) as Input;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Input create() => Input._();
  @$core.override
  Input createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Input getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Input>(create);
  static Input? _defaultInstance;

  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  Input_Event whichEvent() => _Input_EventByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(2)
  @$pb.TagNumber(3)
  @$pb.TagNumber(4)
  void clearEvent() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  Key get key => $_getN(1);
  @$pb.TagNumber(2)
  set key(Key value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasKey() => $_has(1);
  @$pb.TagNumber(2)
  void clearKey() => $_clearField(2);
  @$pb.TagNumber(2)
  Key ensureKey() => $_ensure(1);

  @$pb.TagNumber(3)
  Pointer get pointer => $_getN(2);
  @$pb.TagNumber(3)
  set pointer(Pointer value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasPointer() => $_has(2);
  @$pb.TagNumber(3)
  void clearPointer() => $_clearField(3);
  @$pb.TagNumber(3)
  Pointer ensurePointer() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.String get text => $_getSZ(3);
  @$pb.TagNumber(4)
  set text($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasText() => $_has(3);
  @$pb.TagNumber(4)
  void clearText() => $_clearField(4);
}

class Key extends $pb.GeneratedMessage {
  factory Key({
    $core.int? scanCode,
    $core.bool? pressed,
    $core.bool? extended,
  }) {
    final result = create();
    if (scanCode != null) result.scanCode = scanCode;
    if (pressed != null) result.pressed = pressed;
    if (extended != null) result.extended = extended;
    return result;
  }

  Key._();

  factory Key.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Key.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Key',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'scanCode', fieldType: $pb.PbFieldType.OU3)
    ..aOB(2, _omitFieldNames ? '' : 'pressed')
    ..aOB(3, _omitFieldNames ? '' : 'extended')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Key clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Key copyWith(void Function(Key) updates) =>
      super.copyWith((message) => updates(message as Key)) as Key;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Key create() => Key._();
  @$core.override
  Key createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Key getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Key>(create);
  static Key? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get scanCode => $_getIZ(0);
  @$pb.TagNumber(1)
  set scanCode($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasScanCode() => $_has(0);
  @$pb.TagNumber(1)
  void clearScanCode() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get pressed => $_getBF(1);
  @$pb.TagNumber(2)
  set pressed($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPressed() => $_has(1);
  @$pb.TagNumber(2)
  void clearPressed() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get extended => $_getBF(2);
  @$pb.TagNumber(3)
  set extended($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasExtended() => $_has(2);
  @$pb.TagNumber(3)
  void clearExtended() => $_clearField(3);
}

class Pointer extends $pb.GeneratedMessage {
  factory Pointer({
    $core.int? xPx,
    $core.int? yPx,
    $core.int? buttons,
    $core.int? wheelX,
    $core.int? wheelY,
  }) {
    final result = create();
    if (xPx != null) result.xPx = xPx;
    if (yPx != null) result.yPx = yPx;
    if (buttons != null) result.buttons = buttons;
    if (wheelX != null) result.wheelX = wheelX;
    if (wheelY != null) result.wheelY = wheelY;
    return result;
  }

  Pointer._();

  factory Pointer.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Pointer.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Pointer',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'xPx', fieldType: $pb.PbFieldType.OS3)
    ..aI(2, _omitFieldNames ? '' : 'yPx', fieldType: $pb.PbFieldType.OS3)
    ..aI(3, _omitFieldNames ? '' : 'buttons', fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'wheelX', fieldType: $pb.PbFieldType.OS3)
    ..aI(5, _omitFieldNames ? '' : 'wheelY', fieldType: $pb.PbFieldType.OS3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Pointer clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Pointer copyWith(void Function(Pointer) updates) =>
      super.copyWith((message) => updates(message as Pointer)) as Pointer;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Pointer create() => Pointer._();
  @$core.override
  Pointer createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Pointer getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Pointer>(create);
  static Pointer? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get xPx => $_getIZ(0);
  @$pb.TagNumber(1)
  set xPx($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasXPx() => $_has(0);
  @$pb.TagNumber(1)
  void clearXPx() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get yPx => $_getIZ(1);
  @$pb.TagNumber(2)
  set yPx($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasYPx() => $_has(1);
  @$pb.TagNumber(2)
  void clearYPx() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get buttons => $_getIZ(2);
  @$pb.TagNumber(3)
  set buttons($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasButtons() => $_has(2);
  @$pb.TagNumber(3)
  void clearButtons() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get wheelX => $_getIZ(3);
  @$pb.TagNumber(4)
  set wheelX($core.int value) => $_setSignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasWheelX() => $_has(3);
  @$pb.TagNumber(4)
  void clearWheelX() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get wheelY => $_getIZ(4);
  @$pb.TagNumber(5)
  set wheelY($core.int value) => $_setSignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasWheelY() => $_has(4);
  @$pb.TagNumber(5)
  void clearWheelY() => $_clearField(5);
}

class ViewState extends $pb.GeneratedMessage {
  factory ViewState({
    ViewRef? view,
    ViewPhase? phase,
    $core.String? reasonKey,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (phase != null) result.phase = phase;
    if (reasonKey != null) result.reasonKey = reasonKey;
    return result;
  }

  ViewState._();

  factory ViewState.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ViewState.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ViewState',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aE<ViewPhase>(2, _omitFieldNames ? '' : 'phase',
        enumValues: ViewPhase.values)
    ..aOS(3, _omitFieldNames ? '' : 'reasonKey')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewState clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewState copyWith(void Function(ViewState) updates) =>
      super.copyWith((message) => updates(message as ViewState)) as ViewState;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ViewState create() => ViewState._();
  @$core.override
  ViewState createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ViewState getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ViewState>(create);
  static ViewState? _defaultInstance;

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  ViewPhase get phase => $_getN(1);
  @$pb.TagNumber(2)
  set phase(ViewPhase value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasPhase() => $_has(1);
  @$pb.TagNumber(2)
  void clearPhase() => $_clearField(2);

  /// A package translation key, never free-form diagnostic data.
  @$pb.TagNumber(3)
  $core.String get reasonKey => $_getSZ(2);
  @$pb.TagNumber(3)
  set reasonKey($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasReasonKey() => $_has(2);
  @$pb.TagNumber(3)
  void clearReasonKey() => $_clearField(3);
}

class RefreshWidget extends $pb.GeneratedMessage {
  factory RefreshWidget({
    ViewRef? view,
    $core.String? instanceId,
    $core.String? scopeRef,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (instanceId != null) result.instanceId = instanceId;
    if (scopeRef != null) result.scopeRef = scopeRef;
    return result;
  }

  RefreshWidget._();

  factory RefreshWidget.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory RefreshWidget.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RefreshWidget',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aOS(2, _omitFieldNames ? '' : 'instanceId')
    ..aOS(3, _omitFieldNames ? '' : 'scopeRef')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RefreshWidget clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RefreshWidget copyWith(void Function(RefreshWidget) updates) =>
      super.copyWith((message) => updates(message as RefreshWidget))
          as RefreshWidget;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RefreshWidget create() => RefreshWidget._();
  @$core.override
  RefreshWidget createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static RefreshWidget getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RefreshWidget>(create);
  static RefreshWidget? _defaultInstance;

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.String get instanceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set instanceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasInstanceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearInstanceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get scopeRef => $_getSZ(2);
  @$pb.TagNumber(3)
  set scopeRef($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasScopeRef() => $_has(2);
  @$pb.TagNumber(3)
  void clearScopeRef() => $_clearField(3);
}

class WidgetModel extends $pb.GeneratedMessage {
  factory WidgetModel({
    ViewRef? view,
    $core.String? instanceId,
    $fixnum.Int64? revision,
    $core.Iterable<WidgetRow>? rows,
  }) {
    final result = create();
    if (view != null) result.view = view;
    if (instanceId != null) result.instanceId = instanceId;
    if (revision != null) result.revision = revision;
    if (rows != null) result.rows.addAll(rows);
    return result;
  }

  WidgetModel._();

  factory WidgetModel.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory WidgetModel.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'WidgetModel',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..aOS(2, _omitFieldNames ? '' : 'instanceId')
    ..a<$fixnum.Int64>(
        3, _omitFieldNames ? '' : 'revision', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..pPM<WidgetRow>(4, _omitFieldNames ? '' : 'rows',
        subBuilder: WidgetRow.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WidgetModel clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WidgetModel copyWith(void Function(WidgetModel) updates) =>
      super.copyWith((message) => updates(message as WidgetModel))
          as WidgetModel;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static WidgetModel create() => WidgetModel._();
  @$core.override
  WidgetModel createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static WidgetModel getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<WidgetModel>(create);
  static WidgetModel? _defaultInstance;

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.String get instanceId => $_getSZ(1);
  @$pb.TagNumber(2)
  set instanceId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasInstanceId() => $_has(1);
  @$pb.TagNumber(2)
  void clearInstanceId() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get revision => $_getI64(2);
  @$pb.TagNumber(3)
  set revision($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRevision() => $_has(2);
  @$pb.TagNumber(3)
  void clearRevision() => $_clearField(3);

  @$pb.TagNumber(4)
  $pb.PbList<WidgetRow> get rows => $_getList(3);
}

class WidgetRow extends $pb.GeneratedMessage {
  factory WidgetRow({
    $core.String? text,
    $core.String? iconKey,
    $core.String? targetRef,
    $core.String? actionId,
  }) {
    final result = create();
    if (text != null) result.text = text;
    if (iconKey != null) result.iconKey = iconKey;
    if (targetRef != null) result.targetRef = targetRef;
    if (actionId != null) result.actionId = actionId;
    return result;
  }

  WidgetRow._();

  factory WidgetRow.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory WidgetRow.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'WidgetRow',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'text')
    ..aOS(2, _omitFieldNames ? '' : 'iconKey')
    ..aOS(3, _omitFieldNames ? '' : 'targetRef')
    ..aOS(4, _omitFieldNames ? '' : 'actionId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WidgetRow clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WidgetRow copyWith(void Function(WidgetRow) updates) =>
      super.copyWith((message) => updates(message as WidgetRow)) as WidgetRow;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static WidgetRow create() => WidgetRow._();
  @$core.override
  WidgetRow createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static WidgetRow getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<WidgetRow>(create);
  static WidgetRow? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get text => $_getSZ(0);
  @$pb.TagNumber(1)
  set text($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasText() => $_has(0);
  @$pb.TagNumber(1)
  void clearText() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get iconKey => $_getSZ(1);
  @$pb.TagNumber(2)
  set iconKey($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasIconKey() => $_has(1);
  @$pb.TagNumber(2)
  void clearIconKey() => $_clearField(2);

  /// Resolve again in the active profile and create a fresh launch on click.
  @$pb.TagNumber(3)
  $core.String get targetRef => $_getSZ(2);
  @$pb.TagNumber(3)
  set targetRef($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTargetRef() => $_has(2);
  @$pb.TagNumber(3)
  void clearTargetRef() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get actionId => $_getSZ(3);
  @$pb.TagNumber(4)
  set actionId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasActionId() => $_has(3);
  @$pb.TagNumber(4)
  void clearActionId() => $_clearField(4);
}

class CloseView extends $pb.GeneratedMessage {
  factory CloseView({
    ViewRef? view,
  }) {
    final result = create();
    if (view != null) result.view = view;
    return result;
  }

  CloseView._();

  factory CloseView.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CloseView.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CloseView',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CloseView clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CloseView copyWith(void Function(CloseView) updates) =>
      super.copyWith((message) => updates(message as CloseView)) as CloseView;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CloseView create() => CloseView._();
  @$core.override
  CloseView createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CloseView getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CloseView>(create);
  static CloseView? _defaultInstance;

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);
}

class ViewClosed extends $pb.GeneratedMessage {
  factory ViewClosed({
    ViewRef? view,
  }) {
    final result = create();
    if (view != null) result.view = view;
    return result;
  }

  ViewClosed._();

  factory ViewClosed.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ViewClosed.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ViewClosed',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'clientui.extension.v0'),
      createEmptyInstance: create)
    ..aOM<ViewRef>(1, _omitFieldNames ? '' : 'view', subBuilder: ViewRef.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewClosed clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ViewClosed copyWith(void Function(ViewClosed) updates) =>
      super.copyWith((message) => updates(message as ViewClosed)) as ViewClosed;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ViewClosed create() => ViewClosed._();
  @$core.override
  ViewClosed createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ViewClosed getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ViewClosed>(create);
  static ViewClosed? _defaultInstance;

  @$pb.TagNumber(1)
  ViewRef get view => $_getN(0);
  @$pb.TagNumber(1)
  set view(ViewRef value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasView() => $_has(0);
  @$pb.TagNumber(1)
  void clearView() => $_clearField(1);
  @$pb.TagNumber(1)
  ViewRef ensureView() => $_ensure(0);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
