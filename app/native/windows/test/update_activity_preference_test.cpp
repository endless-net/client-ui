#include "../../../windows/runner/update_activity_preference.h"

#include <string>

bool CheckPreference(const wchar_t* key) {
  using namespace window_updates;
  bool enabled = true;
  if (ReadWhileActive(key, enabled) != ERROR_SUCCESS || enabled) return false;
  if (WriteWhileActive(key, true) != ERROR_SUCCESS ||
      ReadWhileActive(key, enabled) != ERROR_SUCCESS || !enabled) return false;
  if (WriteWhileActive(key, false) != ERROR_SUCCESS ||
      ReadWhileActive(key, enabled) != ERROR_SUCCESS || enabled) return false;

  const DWORD invalid = 2;
  return RegSetKeyValueW(HKEY_CURRENT_USER, key, kWhileActive, REG_DWORD, &invalid,
                         sizeof(invalid)) == ERROR_SUCCESS &&
         ReadWhileActive(key, enabled) == ERROR_INVALID_DATA && !enabled;
}

int main() {
  const std::wstring key = L"Software\\EndlessNet-UpdatePreferenceTest-" +
                           std::to_wstring(GetCurrentProcessId()) + L"-" +
                           std::to_wstring(GetTickCount64());
  HKEY fixture;
  DWORD disposition;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, key.c_str(), 0, nullptr, REG_OPTION_VOLATILE,
                      KEY_QUERY_VALUE, nullptr, &fixture, &disposition) != ERROR_SUCCESS) return 1;
  RegCloseKey(fixture);
  if (disposition != REG_CREATED_NEW_KEY) return 1;
  const bool passed = CheckPreference(key.c_str());
  const auto cleanup = RegDeleteKeyW(HKEY_CURRENT_USER, key.c_str());
  return passed && cleanup == ERROR_SUCCESS ? 0 : 1;
}
