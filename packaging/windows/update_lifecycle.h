#ifndef ENDLESSNET_UPDATE_LIFECYCLE_H_
#define ENDLESSNET_UPDATE_LIFECYCLE_H_

#include <windows.h>
#include <shlobj.h>
#include <sddl.h>
#include <tlhelp32.h>
#include <string>
#include <vector>

namespace update_lifecycle {
inline std::wstring Folder(REFKNOWNFOLDERID id) {
  PWSTR value = nullptr;
  if (FAILED(SHGetKnownFolderPath(id, KF_FLAG_DONT_VERIFY, nullptr, &value))) return {};
  const std::wstring result(value);
  CoTaskMemFree(value);
  return result;
}
inline std::wstring InstallDirectory() {
  const auto folder = Folder(FOLDERID_ProgramFilesX64);
  return folder.empty() ? L"" : folder + L"\\EndlessNet";
}
inline std::wstring DataDirectory() {
  const auto folder = Folder(FOLDERID_ProgramData);
  return folder.empty() ? L"" : folder + L"\\EndlessNet\\Client";
}
inline std::wstring ModulePath() {
  wchar_t path[32768]{};
  const auto length = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  return length && length < ARRAYSIZE(path) ? std::wstring(path, length) : L"";
}
inline bool SamePath(const std::wstring& left, const std::wstring& right) {
  return !left.empty() && !right.empty() && _wcsicmp(left.c_str(), right.c_str()) == 0;
}
inline std::wstring OwnerSid() {
  wchar_t owner[256]{};
  DWORD length = sizeof(owner);
  if (RegGetValueW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\EndlessNet\\Client", L"OwnerSid",
                  RRF_RT_REG_SZ | RRF_SUBKEY_WOW6464KEY, nullptr, owner, &length) != ERROR_SUCCESS) return {};
  PSID sid = nullptr;
  const bool valid = ConvertStringSidToSidW(owner, &sid) && IsValidSid(sid);
  if (sid) LocalFree(sid);
  return valid ? owner : L"";
}
inline bool TokenIsOwner(HANDLE token, const std::wstring& owner) {
  if (owner.empty()) return false;
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  if (!size || size > 65536) return false;
  std::vector<unsigned char> data(size);
  if (!GetTokenInformation(token, TokenUser, data.data(), size, &size)) return false;
  PSID sid = nullptr;
  if (!ConvertStringSidToSidW(owner.c_str(), &sid)) return false;
  const bool matches = EqualSid(sid, reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid) != FALSE;
  LocalFree(sid);
  return matches;
}
inline bool CurrentIsOwner() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  const bool result = TokenIsOwner(token, OwnerSid());
  CloseHandle(token);
  return result;
}
inline bool CurrentIsSystem() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  const bool result = TokenIsOwner(token, L"S-1-5-18");
  CloseHandle(token);
  return result;
}
inline bool WorkerActiveAt(const std::wstring& directory) {
  if (directory.empty()) return true;
  // A stale marker cannot strand the app after a worker crash. An accepted MSI
  // still running independently is reconciled by the next worker transaction.
  const auto lock = CreateFileW((directory + L"\\updates\\operation.lock").c_str(),
      GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (lock != INVALID_HANDLE_VALUE) { CloseHandle(lock); return false; }
  return GetLastError() == ERROR_SHARING_VIOLATION || GetLastError() == ERROR_ACCESS_DENIED;
}
inline bool StopRequestedAt(const std::wstring& directory) {
  if (directory.empty()) return true;
  const auto attributes = GetFileAttributesW((directory + L"\\updates\\stop.flag").c_str());
  return attributes != INVALID_FILE_ATTRIBUTES && WorkerActiveAt(directory);
}
inline bool StopRequested() { return StopRequestedAt(DataDirectory()); }

inline bool ProcessesExited(const std::wstring& directory, DWORD except = 0) {
  const auto snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return false;
  PROCESSENTRY32W entry{}; entry.dwSize = sizeof(entry);
  bool exited = true;
  if (Process32FirstW(snapshot, &entry)) do {
    if (entry.th32ProcessID == except) continue;
    const std::wstring name(entry.szExeFile);
    if (_wcsicmp(name.c_str(), L"endlessnet_client_ui.exe") &&
        _wcsicmp(name.c_str(), L"endlessnet_update_agent.exe") &&
        _wcsicmp(name.c_str(), L"endlessnet_update_launcher.exe")) continue;
    const auto process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, entry.th32ProcessID);
    if (!process) {
      if (GetLastError() != ERROR_INVALID_PARAMETER) exited = false;
      continue;
    }
    wchar_t image[32768]{}; DWORD size = ARRAYSIZE(image);
    if (!QueryFullProcessImageNameW(process, 0, image, &size) || SamePath(image, directory + L"\\" + name)) exited = false;
    CloseHandle(process);
  } while (exited && Process32NextW(snapshot, &entry));
  CloseHandle(snapshot);
  return exited;
}
inline bool WaitForProcesses(const std::wstring& directory, DWORD timeoutMs, DWORD except = 0) {
  const auto started = GetTickCount64();
  do {
    if (ProcessesExited(directory, except)) return true;
    Sleep(25);
  } while (GetTickCount64() - started < timeoutMs);
  return ProcessesExited(directory, except);
}

// Holding the handle, rather than thread ownership, defines process lifetime.
class Instance {
 public:
  explicit Instance(const wchar_t* name) {
    handle_ = CreateMutexW(nullptr, FALSE, name);
    exists_ = handle_ && GetLastError() == ERROR_ALREADY_EXISTS;
  }
  ~Instance() { if (handle_) CloseHandle(handle_); }
  Instance(const Instance&) = delete;
  Instance& operator=(const Instance&) = delete;
  bool valid() const { return handle_ != nullptr; }
  bool exists() const { return exists_; }
 private:
  HANDLE handle_ = nullptr;
  bool exists_ = false;
};
}  // namespace update_lifecycle
#endif
