#define ENDLESSNET_UPDATE_LAUNCHER_TEST
#include "update_launcher.cpp"

#include <filesystem>
#include <iostream>
#include <future>
#include <atomic>

namespace {
void Require(bool condition, const char* message) {
  if (!condition) { std::cerr << message << '\n'; ExitProcess(1); }
}
std::wstring UserSid(HANDLE token) {
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<unsigned char> data(size);
  Require(GetTokenInformation(token, TokenUser, data.data(), size, &size) != FALSE, "token information");
  PWSTR value = nullptr;
  Require(ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid, &value) != FALSE, "token SID");
  const std::wstring result(value); LocalFree(value); return result;
}
void ValidateServiceSecurity(const std::wstring& owner) {
  for (const auto* invalid : {L"", L"[ENDLESSNET_OWNER_SID]", L"WD", L"S-1-5-21-1)(A;;GA;;;WD"})
    Require(UpdateServiceSecurity(invalid).empty(), "invalid/noncanonical owner rejected before building SDDL");
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  Require(!ConvertStringSecurityDescriptorToSecurityDescriptorW(
      L"D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;LCRP;;;[ENDLESSNET_OWNER_SID])",
      SDDL_REVISION_1, &descriptor, nullptr), "regression: literal MSI property is not valid SDDL");
  const auto sddl = UpdateServiceSecurity(owner);
  Require(!sddl.empty() && ConvertStringSecurityDescriptorToSecurityDescriptorW(
      sddl.c_str(), SDDL_REVISION_1, &descriptor, nullptr), "resolved service SDDL accepted by Windows");
  PACL acl = nullptr; BOOL present = FALSE, defaulted = FALSE;
  SECURITY_DESCRIPTOR_CONTROL control{}; DWORD revision = 0;
  Require(GetSecurityDescriptorControl(descriptor, &control, &revision) && (control & SE_DACL_PROTECTED),
      "updater service DACL is protected");
  Require(GetSecurityDescriptorDacl(descriptor, &present, &acl, &defaulted) && present && acl && acl->AceCount == 3,
      "only SYSTEM, Administrators and installation owner may access updater");
  const std::wstring trustees[] = {L"S-1-5-18", L"S-1-5-32-544", owner};
  for (DWORD i = 0; i < 3; ++i) {
    ACCESS_ALLOWED_ACE* ace = nullptr; PSID expected = nullptr;
    Require(GetAce(acl, i, reinterpret_cast<void**>(&ace)) && ace->Header.AceType == ACCESS_ALLOWED_ACE_TYPE,
        "service allow ACE");
    Require(ConvertStringSidToSidW(trustees[i].c_str(), &expected) && EqualSid(expected, &ace->SidStart),
        "service trustee must be exact protected owner or system administrator");
    LocalFree(expected);
    Require(ace->Mask == (i == 2 ? SERVICE_QUERY_STATUS | SERVICE_START : GENERIC_ALL),
        "owner can only start/query updater, not change config or DACL");
  }
  LocalFree(descriptor);
}
void ValidateTask(ITaskService* service, const std::wstring& owner, bool agent) {
  ComPtr<ITaskDefinition> definition;
  Require(SUCCEEDED(service->NewTask(0, &definition)), "new in-memory task");
  Require(SUCCEEDED(definition->put_XmlText(Text(TaskXml(owner, agent)))), "task XML schema validation");
  ComPtr<IPrincipal> principal;
  Require(SUCCEEDED(definition->get_Principal(&principal)), "task principal");
  BSTR user = nullptr; TASK_LOGON_TYPE logon{}; TASK_RUNLEVEL_TYPE level{};
  Require(SUCCEEDED(principal->get_UserId(&user)), "principal user");
  // The scheduler may normalize an input SID to DOMAIN\\user in its object model.
  PSID expected = nullptr;
  Require(ConvertStringSidToSidW(owner.c_str(), &expected) != FALSE, "expected principal SID");
  BYTE resolved[SECURITY_MAX_SID_SIZE]{}; DWORD sidSize = sizeof(resolved), domainSize = 256;
  wchar_t domain[256]{}; SID_NAME_USE use{};
  Require(LookupAccountNameW(nullptr, user, resolved, &sidSize, domain, &domainSize, &use) != FALSE &&
      EqualSid(expected, resolved), "task must resolve to owner SID");
  LocalFree(expected); SysFreeString(user);
  Require(SUCCEEDED(principal->get_LogonType(&logon)) && logon == TASK_LOGON_INTERACTIVE_TOKEN, "interactive token only");
  Require(SUCCEEDED(principal->get_RunLevel(&level)) && level == TASK_RUNLEVEL_LUA, "least privilege only");
  ComPtr<ITaskSettings> settings;
  Require(SUCCEEDED(definition->get_Settings(&settings)), "settings");
  VARIANT_BOOL terminate = VARIANT_TRUE, batteries = VARIANT_TRUE;
  settings->get_AllowHardTerminate(&terminate); settings->get_DisallowStartIfOnBatteries(&batteries);
  Require(terminate == VARIANT_FALSE && batteries == VARIANT_FALSE, "no hard termination or battery gating");
  ComPtr<ITriggerCollection> triggers; LONG count = -1;
  Require(SUCCEEDED(definition->get_Triggers(&triggers)) && SUCCEEDED(triggers->get_Count(&count)), "triggers");
  Require(count == (agent ? 1 : 0), "agent logon trigger; UI uses existing Startup shortcut");
  if (agent) {
    ComPtr<ITrigger> trigger; ComPtr<IRepetitionPattern> repetition;
    Require(SUCCEEDED(triggers->get_Item(1, &trigger)) && SUCCEEDED(trigger->get_Repetition(&repetition)), "watchdog repetition");
    BSTR interval = nullptr;
    Require(SUCCEEDED(repetition->get_Interval(&interval)) && std::wstring(interval) == L"PT1M", "minute watchdog survives worker crash");
    SysFreeString(interval);
  }
  ComPtr<IActionCollection> actions; ComPtr<IAction> action; ComPtr<IExecAction> exec;
  Require(SUCCEEDED(definition->get_Actions(&actions)), "task actions");
  Require(SUCCEEDED(actions->get_Item(1, &action)) && SUCCEEDED(action.As(&exec)), "fixed exec action");
  BSTR path = nullptr, arguments = nullptr;
  exec->get_Path(&path); exec->get_Arguments(&arguments);
  Require(update_lifecycle::SamePath(path, update_lifecycle::InstallDirectory() +
      (agent ? L"\\endlessnet_update_launcher.exe" : L"\\endlessnet_client_ui.exe")), "fixed installed executable");
  const std::wstring args(arguments ? arguments : L"");
  Require(agent ? args.empty() : args.find(L"--runtime-instance") != std::wstring::npos, "fixed launch configuration");
  SysFreeString(path); SysFreeString(arguments);
}
void ProcessFixture(const std::filesystem::path& directory, bool ignore) {
  std::filesystem::create_directories(directory);
  const auto source = std::filesystem::path(update_lifecycle::ModulePath()).parent_path() / L"update_agent_fixture.exe";
  const auto image = directory / L"endlessnet_update_agent.exe";
  std::filesystem::copy_file(source, image);
  if (ignore) {
    HANDLE marker = CreateFileW((directory / L"ignore-stop.flag").c_str(), GENERIC_WRITE, FILE_SHARE_READ, nullptr, CREATE_NEW, 0, nullptr);
    Require(marker != INVALID_HANDLE_VALUE, "fixture control"); CloseHandle(marker);
  }
  std::atomic<bool> stop{false};
  auto child = std::async(std::launch::async, [&] { return RunAgent(directory.wstring(), [&] { return stop.load(); }); });
  const auto lease = directory / L"running.flag";
  const auto started = GetTickCount64();
  while (!std::filesystem::exists(lease) && GetTickCount64() - started < 5000) Sleep(10);
  Require(std::filesystem::exists(lease), "isolated child started");
  Require(!update_lifecycle::ProcessesExited(directory.wstring()), "live fixture image blocks replacement");
  const auto held = CreateFileW(lease.c_str(), GENERIC_WRITE, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  Require(held == INVALID_HANDLE_VALUE, "live process holds its lease");
  stop.store(true);
  if (ignore) {
    const auto waiting = GetTickCount64();
    Require(!update_lifecycle::WaitForProcesses(directory.wstring(), 100), "refusing child blocks replacement");
    Require(GetTickCount64() - waiting < 2000, "shutdown refusal is bounded");
  }
  Require(child.wait_for(std::chrono::seconds(5)) == std::future_status::ready, "child exits without hard termination");
  Require(child.get() == 0, "native supervisor completed graceful stop");
  Require(update_lifecycle::WaitForProcesses(directory.wstring(), 1000), "fixture process is gone");
  const auto released = CreateFileW(lease.c_str(), GENERIC_WRITE, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  Require(released != INVALID_HANDLE_VALUE, "process exit releases files"); CloseHandle(released);
  std::filesystem::remove(lease);
  if (ignore) std::filesystem::remove(directory / L"ignore-stop.flag");
  std::filesystem::remove(image); std::filesystem::remove(directory);
}
}

int wmain() {
  Require(SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED)), "COM initialization");
  HANDLE token = nullptr;
  Require(OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token) != FALSE, "open token");
  const auto owner = UserSid(token);
  ValidateServiceSecurity(owner);
  Require(TrustedTaskFolder(TaskSecurity(owner), owner), "protected SYSTEM-owned task folder");
  Require(!TrustedTaskFolder(L"O:SYD:P(A;;GA;;;WD)", owner), "untrusted folder writer rejected");
  Require(!TrustedTaskFolder(L"O:BAD:P(A;;GA;;;SY)", owner), "unexpected folder owner rejected");
  Require(!TrustedTaskFolder(L"O:SYD:(A;;GA;;;SY)", owner), "inherited ACL is not a protected folder");
  Require(!TrustedTaskFolder(L"O:SYD:P(A;;GA;;;SY)(A;;GA;;;" + owner + L")", owner), "owner cannot rewrite task actions");
  Require(update_lifecycle::TokenIsOwner(token, owner), "actual token owner");
  Require(!update_lifecycle::TokenIsOwner(token, L"S-1-0-0"), "foreign token must be rejected");
  CloseHandle(token);
  ComPtr<ITaskService> service;
  Require(SUCCEEDED(CoCreateInstance(CLSID_TaskScheduler, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&service))), "task service");
  VARIANT empty{};
  Require(SUCCEEDED(service->Connect(empty, empty, empty, empty)), "local scheduler connection");
  ValidateTask(service.Get(), owner, true); ValidateTask(service.Get(), owner, false);

  const auto suffix = std::to_wstring(GetCurrentProcessId()) + L"-" + std::to_wstring(GetTickCount64());
  const auto name = L"Local\\EndlessNet.Lifecycle.Unit." + suffix;
  {
    update_lifecycle::Instance first(name.c_str());
    update_lifecycle::Instance second(name.c_str());
    Require(first.valid() && !first.exists() && second.valid() && second.exists(), "one instance per session");
  }
  update_lifecycle::Instance next(name.c_str());
  Require(next.valid() && !next.exists(), "exit releases instance");

  const auto root = std::filesystem::temp_directory_path() / (L"endlessnet-lifecycle-unit-" + suffix);
  std::filesystem::create_directories(root / L"updates");
  const auto marker = root / L"updates" / L"stop.flag";
  const auto lockPath = root / L"updates" / L"operation.lock";
  Require(!update_lifecycle::StopRequestedAt(root.wstring()), "no stop marker");
  HANDLE file = CreateFileW(marker.c_str(), GENERIC_WRITE, FILE_SHARE_READ, nullptr, CREATE_NEW, 0, nullptr);
  Require(file != INVALID_HANDLE_VALUE, "unit marker"); CloseHandle(file);
  Require(!update_lifecycle::StopRequestedAt(root.wstring()), "stale marker without worker lock");
  file = CreateFileW(lockPath.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, CREATE_NEW, 0, nullptr);
  Require(file != INVALID_HANDLE_VALUE, "unit transaction lock");
  Require(update_lifecycle::StopRequestedAt(root.wstring()), "live transaction requests graceful stop");
  CloseHandle(file);
  Require(!update_lifecycle::StopRequestedAt(root.wstring()), "worker crash cannot strand UI");
  std::filesystem::remove(marker); std::filesystem::remove(lockPath);
  std::filesystem::remove(root / L"updates");
  ProcessFixture(root / L"cooperative", false);
  ProcessFixture(root / L"refuses-stop", true);
  std::filesystem::remove(root);
  service.Reset(); CoUninitialize();
  std::cout << "Lifecycle unit checks passed; only isolated fixtures launched, no tasks registered\n";
}
