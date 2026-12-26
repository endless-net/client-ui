import 'package:endlessnet_ui_extension_api/ui_extension_api.dart';
import 'package:fixnum/fixnum.dart';
import 'package:test/test.dart';

void main() {
  test('widget launch cannot also carry a device context', () {
    final launch = Launch(
      view: ViewRef(launchId: 'launch', viewId: 'view'),
      device: DeviceContext(actionId: 'connect', resourceRef: 'resource'),
    );
    launch.widgetId = 'recent';
    final message = ExtensionSessionResponse(
      sequence: Int64.ONE,
      launch: launch,
    );
    final copy = ExtensionSessionResponse.fromBuffer(message.writeToBuffer());
    expect(copy.launch.hasDevice(), isFalse);
    expect(copy.launch.widgetId, 'recent');
    copy.close = CloseView(view: copy.launch.view);
    expect(copy.hasLaunch(), isFalse);
    expect(copy.close.view.viewId, 'view');
  });
}
