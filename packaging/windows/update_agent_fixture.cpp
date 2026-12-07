// An isolated native child used only by lifecycle unit tests, never packaged.
#include <windows.h>
#include <string>

int wmain() {
  wchar_t image[32768]{};
  const auto size = GetModuleFileNameW(nullptr, image, ARRAYSIZE(image));
  if (!size || size >= ARRAYSIZE(image)) return 2;
  const std::wstring path(image, size);
  const auto directory = path.substr(0, path.find_last_of(L'\\'));
  const bool ignore = GetFileAttributesW((directory + L"\\ignore-stop.flag").c_str()) != INVALID_FILE_ATTRIBUTES;
  const auto lease = CreateFileW((directory + L"\\running.flag").c_str(), GENERIC_WRITE,
      FILE_SHARE_READ, nullptr, CREATE_NEW, 0, nullptr);
  if (lease == INVALID_HANDLE_VALUE) return 2;
  const auto started = GetTickCount64();
  std::string input;
  while (GetTickCount64() - started < 3000) {
    DWORD available = 0;
    if (!PeekNamedPipe(GetStdHandle(STD_INPUT_HANDLE), nullptr, 0, nullptr, &available, nullptr)) break;
    if (available) {
      char buffer[32]{}; DWORD read = 0;
      if (!ReadFile(GetStdHandle(STD_INPUT_HANDLE), buffer, sizeof(buffer), &read, nullptr)) break;
      input.append(buffer, read);
      if (!ignore && input.find("stop\n") != std::string::npos) break;
    }
    Sleep(10);
  }
  CloseHandle(lease);
  return 0;
}
