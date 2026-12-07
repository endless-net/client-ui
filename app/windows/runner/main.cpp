#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"
#include "../../../packaging/windows/update_lifecycle.h"

extern "C" __declspec(dllimport) int en_mcp_stdio(const char* client_id);

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  auto command_line_arguments = GetCommandLineArguments();
  if (!command_line_arguments.empty() &&
      command_line_arguments[0] == "--mcp-stdio") {
    if (command_line_arguments.size() != 3 ||
        command_line_arguments[1] != "--client") {
      return 2;
    }
    return en_mcp_stdio(command_line_arguments[2].c_str());
  }
  std::unique_ptr<update_lifecycle::Instance> instance_guard;
  if (update_lifecycle::SamePath(update_lifecycle::ModulePath(),
      update_lifecycle::InstallDirectory() + L"\\endlessnet_client_ui.exe")) {
    if (update_lifecycle::StopRequested()) return 0;
    instance_guard = std::make_unique<update_lifecycle::Instance>(L"Local\\EndlessNet.ClientUI.Window.v1");
    if (!instance_guard->valid()) return ERROR_ACCESS_DENIED;
    if (instance_guard->exists()) {
      const auto window = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"EndlessNet");
      if (window) { ShowWindow(window, SW_RESTORE); SetForegroundWindow(window); }
      return 0;
    }
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"EndlessNet", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
