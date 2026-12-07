#include "update_lifecycle.h"

#include <taskschd.h>
#include <wrl/client.h>
#include <shellapi.h>
#include <string>
#include <functional>

using Microsoft::WRL::ComPtr;
namespace {
class Text {
 public:
  explicit Text(const std::wstring& value) : value_(SysAllocString(value.c_str())) {}
  ~Text() { SysFreeString(value_); }
  operator BSTR() const { return value_; }
 private:
  BSTR value_;
};
std::wstring Escape(const std::wstring& text) {
  std::wstring result;
  for (const auto c : text) {
    switch (c) {
      case L'&': result += L"&amp;"; break;
      case L'<': result += L"&lt;"; break;
      case L'>': result += L"&gt;"; break;
      case L'\"': result += L"&quot;"; break;
      default: result += c;
    }
  }
  return result;
}
std::wstring TaskXml(const std::wstring& owner, bool agent) {
  const auto directory = update_lifecycle::InstallDirectory();
  const auto command = directory + (agent ? L"\\endlessnet_update_launcher.exe" : L"\\endlessnet_client_ui.exe");
  const auto arguments = agent ? L"" : L"--config \"" + update_lifecycle::DataDirectory() +
      L"\\launch-policy.json\" --runtime-instance \"" + update_lifecycle::DataDirectory() + L"\\runtime-instance\"";
  return L"<Task version=\"1.4\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">"
      + (agent ? L"<Triggers><LogonTrigger><Repetition><Interval>PT1M</Interval><StopAtDurationEnd>false</StopAtDurationEnd></Repetition><Enabled>true</Enabled><UserId>" + Escape(owner) +
          L"</UserId></LogonTrigger></Triggers>" : L"<Triggers/>") +
      L"<Principals><Principal id=\"Owner\"><UserId>" + Escape(owner) +
      L"</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>"
      L"<Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>"
      L"<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><AllowHardTerminate>false</AllowHardTerminate>"
      L"<StartWhenAvailable>true</StartWhenAvailable><Enabled>true</Enabled><ExecutionTimeLimit>PT0S</ExecutionTimeLimit>"
      + (agent ? std::wstring(L"<RestartOnFailure><Interval>PT1M</Interval><Count>3</Count></RestartOnFailure>") : L"") +
      L"</Settings><Actions Context=\"Owner\"><Exec><Command>" + Escape(command) + L"</Command><Arguments>" +
      Escape(arguments) + L"</Arguments><WorkingDirectory>" + Escape(directory) + L"</WorkingDirectory></Exec></Actions></Task>";
}

std::wstring TaskSecurity(const std::wstring& owner) {
  return L"O:SYG:SYD:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GRGX;;;" + owner + L")";
}
std::wstring UpdateServiceSecurity(const std::wstring& owner) {
  PSID sid = nullptr;
  if (!ConvertStringSidToSidW(owner.c_str(), &sid)) return {};
  PWSTR canonical = nullptr;
  const bool valid = IsValidSid(sid) && ConvertSidToStringSidW(sid, &canonical);
  const bool exact = valid && owner == canonical;
  if (canonical) LocalFree(canonical);
  LocalFree(sid);
  if (!exact) return {};
  return L"D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;LCRP;;;" + owner + L")";
}
HRESULT ConfigureUpdateServiceAccess(const std::wstring& owner) {
  if (!update_lifecycle::CurrentIsSystem()) return E_ACCESSDENIED;
  const auto sddl = UpdateServiceSecurity(owner);
  if (sddl.empty()) return E_INVALIDARG;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(sddl.c_str(), SDDL_REVISION_1, &descriptor, nullptr))
    return HRESULT_FROM_WIN32(GetLastError());
  const auto manager = OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CONNECT);
  DWORD error = manager ? ERROR_SUCCESS : GetLastError();
  if (manager) {
    const auto service = OpenServiceW(manager, L"endlessnet-updater", WRITE_DAC);
    error = service ? ERROR_SUCCESS : GetLastError();
    if (service) {
      if (!SetServiceObjectSecurity(service, DACL_SECURITY_INFORMATION, descriptor)) error = GetLastError();
      CloseServiceHandle(service);
    }
    CloseServiceHandle(manager);
  }
  LocalFree(descriptor);
  return HRESULT_FROM_WIN32(error);
}
HRESULT PostInstall() {
  if (!update_lifecycle::CurrentIsSystem()) return E_ACCESSDENIED;
  wchar_t system[MAX_PATH]{};
  if (!GetSystemDirectoryW(system, ARRAYSIZE(system))) return HRESULT_FROM_WIN32(GetLastError());
  const auto executable = std::wstring(system) + L"\\WindowsPowerShell\\v1.0\\powershell.exe";
  const auto directory = update_lifecycle::InstallDirectory();
  auto command = L"\"" + executable + L"\" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File \"" +
      directory + L"\\update-finalize.ps1\"";
  STARTUPINFOW startup{}; startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESHOWWINDOW; startup.wShowWindow = SW_HIDE;
  PROCESS_INFORMATION process{};
  // Return to MSI immediately. The child waits for the updater transaction lock
  // only after the commit action has returned, never blocking msiexec itself.
  if (!CreateProcessW(executable.c_str(), command.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW,
      nullptr, directory.c_str(), &startup, &process)) return HRESULT_FROM_WIN32(GetLastError());
  CloseHandle(process.hThread); CloseHandle(process.hProcess);
  return S_OK;
}
bool TrustedTaskFolder(const std::wstring& text, const std::wstring& owner) {
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  PSID system = nullptr, administrators = nullptr, user = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(text.c_str(), SDDL_REVISION_1, &descriptor, nullptr)) return false;
  bool trusted = ConvertStringSidToSidW(L"S-1-5-18", &system) &&
      ConvertStringSidToSidW(L"S-1-5-32-544", &administrators) && ConvertStringSidToSidW(owner.c_str(), &user);
  PSID actualOwner = nullptr; BOOL defaulted = FALSE, present = FALSE;
  PACL acl = nullptr; SECURITY_DESCRIPTOR_CONTROL control{}; DWORD revision = 0;
  trusted = trusted && GetSecurityDescriptorOwner(descriptor, &actualOwner, &defaulted) &&
      actualOwner && EqualSid(actualOwner, system) &&
      GetSecurityDescriptorControl(descriptor, &control, &revision) && (control & SE_DACL_PROTECTED) &&
      GetSecurityDescriptorDacl(descriptor, &present, &acl, &defaulted) && present && acl;
  bool systemAllowed = false;
  if (trusted) for (DWORD i = 0; i < acl->AceCount; ++i) {
    ACCESS_ALLOWED_ACE* ace = nullptr;
    if (!GetAce(acl, i, reinterpret_cast<void**>(&ace)) || ace->Header.AceType != ACCESS_ALLOWED_ACE_TYPE) { trusted = false; break; }
    const auto sid = reinterpret_cast<PSID>(&ace->SidStart);
    if (EqualSid(sid, system)) { systemAllowed = true; continue; }
    if (EqualSid(sid, administrators)) continue;
    constexpr DWORD readExecute = GENERIC_READ | GENERIC_EXECUTE | FILE_GENERIC_READ | FILE_GENERIC_EXECUTE;
    if (!EqualSid(sid, user) || (ace->Mask & ~readExecute)) { trusted = false; break; }
  }
  LocalFree(descriptor); if (system) LocalFree(system);
  if (administrators) LocalFree(administrators); if (user) LocalFree(user);
  return trusted && systemAllowed;
}

// Used by MSI uninstall; automatic upgrades have already quiesced processes.
bool Quiesce() {
  const auto data = update_lifecycle::DataDirectory();
  if (data.empty()) return false;
  const auto root = data + L"\\updates\\";
  const auto lock = CreateFileW((root + L"operation.lock").c_str(), GENERIC_READ | GENERIC_WRITE,
      0, nullptr, OPEN_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (lock == INVALID_HANDLE_VALUE) {
    // Never compete with a live worker transaction.
    return update_lifecycle::ProcessesExited(update_lifecycle::InstallDirectory(), GetCurrentProcessId());
  }
  const auto marker = CreateFileW((root + L"stop.flag").c_str(), GENERIC_WRITE, FILE_SHARE_READ,
      nullptr, CREATE_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (marker == INVALID_HANDLE_VALUE) { CloseHandle(lock); return false; }
  CloseHandle(marker);
  const bool done = update_lifecycle::WaitForProcesses(update_lifecycle::InstallDirectory(), 30000, GetCurrentProcessId());
  DeleteFileW((root + L"stop.flag").c_str());
  CloseHandle(lock);
  return done;
}

HRESULT Tasks(const std::wstring& mode) {
  if (!update_lifecycle::CurrentIsSystem()) return E_ACCESSDENIED;
  const auto owner = update_lifecycle::OwnerSid();
  if (owner.empty()) return E_ACCESSDENIED;
  if (mode == L"--unregister" && !Quiesce()) return HRESULT_FROM_WIN32(ERROR_TIMEOUT);
  ComPtr<ITaskService> service;
  auto hr = CoCreateInstance(CLSID_TaskScheduler, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&service));
  VARIANT empty{};
  if (FAILED(hr) || FAILED(hr = service->Connect(empty, empty, empty, empty))) return hr;
  ComPtr<ITaskFolder> root, folder;
  if (FAILED(hr = service->GetFolder(Text(L"\\"), &root))) return hr;
  hr = root->GetFolder(Text(L"EndlessNet"), &folder);
  if (FAILED(hr)) {
    if (mode == L"--unregister") return HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND) == hr ? S_OK : hr;
    if (mode != L"--register") return hr;
    VARIANT security{}; security.vt = VT_BSTR; security.bstrVal = SysAllocString(TaskSecurity(owner).c_str());
    hr = root->CreateFolder(Text(L"EndlessNet"), security, &folder);
    VariantClear(&security);
    if (FAILED(hr)) return hr;
  }
  BSTR securityText = nullptr;
  if (FAILED(hr = folder->GetSecurityDescriptor(OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION, &securityText))) return hr;
  const bool trusted = securityText && TrustedTaskFolder(securityText, owner);
  SysFreeString(securityText);
  if (!trusted) return E_ACCESSDENIED;
  bool deferred = false;
  for (const bool agent : {true, false}) {
    const auto name = agent ? L"UpdateAgent" : L"ClientUI";
    if (mode == L"--register") {
      VARIANT user{}, security{};
      user.vt = VT_BSTR; user.bstrVal = SysAllocString(owner.c_str());
      const auto sddl = TaskSecurity(owner);
      security.vt = VT_BSTR; security.bstrVal = SysAllocString(sddl.c_str());
      ComPtr<IRegisteredTask> task;
      hr = folder->RegisterTask(Text(name), Text(TaskXml(owner, agent)), TASK_CREATE_OR_UPDATE | TASK_DONT_ADD_PRINCIPAL_ACE,
          user, empty, TASK_LOGON_INTERACTIVE_TOKEN, security, &task);
      VariantClear(&user); VariantClear(&security);
    } else if (mode == L"--unregister") {
      hr = folder->DeleteTask(Text(name), 0);
      if (hr == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND)) hr = S_OK;
    } else {
      ComPtr<IRegisteredTask> task;
      if (SUCCEEDED(hr = folder->GetTask(Text(name), &task))) {
        ComPtr<IRunningTask> running;
        hr = task->Run(empty, &running);
        if (hr == SCHED_E_USER_NOT_LOGGED_ON) { deferred = true; hr = S_OK; }
      }
    }
    if (FAILED(hr)) return hr;
  }
  if (mode == L"--unregister") {
    // Leave a nonempty folder intact rather than removing other registrations.
    root->DeleteFolder(Text(L"EndlessNet"), 0);
  }
  // Deferred SYSTEM registration runs after InstallServices/WriteRegistryValues.
  // Resolve the protected owner SID here, never in MsiLockPermissionsEx text.
  if (mode == L"--register") return ConfigureUpdateServiceAccess(owner);
  return deferred ? S_FALSE : S_OK;
}

int RunAgent(const std::wstring& directory, const std::function<bool()>& stopRequested) {
  SECURITY_ATTRIBUTES inherit{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
  HANDLE input = nullptr, output = nullptr;
  if (!CreatePipe(&input, &output, &inherit, 0)) return 1;
  SetHandleInformation(output, HANDLE_FLAG_INHERIT, 0);
  HANDLE sink = CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &inherit, OPEN_EXISTING, 0, nullptr);
  if (sink == INVALID_HANDLE_VALUE) { CloseHandle(input); CloseHandle(output); return 1; }
  STARTUPINFOW startup{}; startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESTDHANDLES;
  startup.hStdInput = input; startup.hStdOutput = startup.hStdError = sink;
  PROCESS_INFORMATION child{};
  const auto agent = directory + L"\\endlessnet_update_agent.exe";
  auto command = L"\"" + agent + L"\"";
  const bool created = CreateProcessW(agent.c_str(), command.data(), nullptr, nullptr, TRUE,
      CREATE_NO_WINDOW, nullptr, directory.c_str(), &startup, &child) != FALSE;
  CloseHandle(input); CloseHandle(sink);
  if (!created) { CloseHandle(output); return 1; }
  CloseHandle(child.hThread);
  bool stopping = false;
  while (WaitForSingleObject(child.hProcess, 500) == WAIT_TIMEOUT) {
    if (!stopping && stopRequested()) {
      constexpr char stop[] = "stop\n";
      DWORD written = 0;
      WriteFile(output, stop, sizeof(stop) - 1, &written, nullptr);
      stopping = true;
    }
  }
  DWORD result = 1;
  GetExitCodeProcess(child.hProcess, &result);
  CloseHandle(output); CloseHandle(child.hProcess);
  return stopping ? 0 : (result ? static_cast<int>(result) : 1);
}
int Supervise() {
  if (!update_lifecycle::CurrentIsOwner() || update_lifecycle::CurrentIsSystem() ||
      update_lifecycle::StopRequested()) return ERROR_ACCESS_DENIED;
  update_lifecycle::Instance singleton(L"Local\\EndlessNet.UpdateAgent.v1");
  if (!singleton.valid()) return ERROR_ACCESS_DENIED;
  if (singleton.exists()) return 0;
  return RunAgent(update_lifecycle::InstallDirectory(), [] { return update_lifecycle::StopRequested(); });
}
}  // namespace

#ifndef ENDLESSNET_UPDATE_LAUNCHER_TEST
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  int count = 0;
  auto** args = CommandLineToArgvW(GetCommandLineW(), &count);
  if (!args) return 2;
  const std::wstring mode = count == 2 ? args[1] : L"";
  const bool valid = count == 1 || (count == 2 &&
      (mode == L"--register" || mode == L"--unregister" || mode == L"--start" || mode == L"--post-install"));
  LocalFree(args);
  if (!valid) return 2;
  if (!update_lifecycle::SamePath(update_lifecycle::ModulePath(),
      update_lifecycle::InstallDirectory() + L"\\endlessnet_update_launcher.exe")) return ERROR_ACCESS_DENIED;
  if (mode.empty()) return Supervise();
  if (mode == L"--post-install") return SUCCEEDED(PostInstall()) ? 0 : 1;
  const auto initialized = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  if (FAILED(initialized)) return 1;
  const auto result = Tasks(mode);
  CoUninitialize();
  return FAILED(result) ? 1 : (result == S_FALSE ? 2 : 0);
}
#endif
