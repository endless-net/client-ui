#ifndef RUNNER_UPDATE_ACTIVITY_PREFERENCE_H_
#define RUNNER_UPDATE_ACTIVITY_PREFERENCE_H_

#include <windows.h>

namespace window_updates {
constexpr auto kSettingsKey = L"Software\\EndlessNet\\ClientUI";
constexpr auto kWhileActive = L"UpdateWhileActive";

inline LSTATUS ReadWhileActive(const wchar_t* key, bool& enabled) {
  DWORD value = 0;
  DWORD size = sizeof(value);
  const auto status = RegGetValueW(HKEY_CURRENT_USER, key, kWhileActive,
                                   RRF_RT_REG_DWORD, nullptr, &value, &size);
  enabled = false;
  if (status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND) return ERROR_SUCCESS;
  if (status != ERROR_SUCCESS) return status;
  if (value > 1) return ERROR_INVALID_DATA;
  enabled = value == 1;
  return ERROR_SUCCESS;
}

inline LSTATUS WriteWhileActive(const wchar_t* key, bool enabled) {
  const DWORD value = enabled ? 1 : 0;
  return RegSetKeyValueW(HKEY_CURRENT_USER, key, kWhileActive, REG_DWORD,
                         &value, sizeof(value));
}
}  // namespace window_updates

#endif  // RUNNER_UPDATE_ACTIVITY_PREFERENCE_H_
