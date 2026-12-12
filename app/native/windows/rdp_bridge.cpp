#include "rdp_certificate.h"

#ifdef __ANDROID__
#include <winpr/synch.h>
#include <winpr/handle.h>
#include <openssl/crypto.h>
#else
#include <winsock2.h>
#include <windows.h>
#endif

#include "rdp_settings.h"
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/input.h>
#include <freerdp/transport_io.h>
#include <winpr/wlog.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace {
enum Phase {
  negotiating,
  pin_needed,
  login_needed,
  desktop,
  stopped,
  rejected,
  login_failed,
  unavailable
};
constexpr size_t kQueueLimit = 1024 * 1024;
constexpr int kMaxWidth = 3840, kMaxHeight = 2160;
struct Input {
  bool mouse;
  UINT16 flags, x, y;
};

struct Session {
  std::string host;
  const UINT16 port;
  HANDLE received = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  HANDLE commands = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  std::mutex mu;
  std::condition_variable changed;
  std::thread worker;
  freerdp *engine = nullptr;
  Phase phase = negotiating;
  bool closed = false, attached = false, trusted = false, supplied = false;
  int pin = 0;
  std::array<uint8_t, 32> fingerprint{};
  std::string user, password;
  std::deque<uint8_t> incoming, outgoing;
  std::deque<Input> inputs;
  std::vector<uint8_t> frame;
  int width = 0, height = 0;
  explicit Session(const char *name, UINT16 service_port)
      : host(name), port(service_port) {}
  ~Session() {
    if (received)
      CloseHandle(received);
    if (commands)
      CloseHandle(commands);
  }
  void clear_password() {
    if (!password.empty())
#ifdef __ANDROID__
      OPENSSL_cleanse(password.data(), password.size());
#else
      SecureZeroMemory(password.data(), password.size());
#endif
    password.clear();
  }
  void stop_locked() {
    closed = true;
    clear_password();
    incoming.clear();
    outgoing.clear();
    inputs.clear();
    frame.clear();
    SetEvent(received);
    SetEvent(commands);
    changed.notify_all();
  }
};

Session *session_for(rdpContext *c) {
  return static_cast<Session *>(freerdp_get_io_callback_context(c));
}

int read_wire(void *data, void *dst, int size) {
  auto &s = *static_cast<Session *>(data);
  std::lock_guard lock(s.mu);
  if (s.closed)
    return 0;
  if (!dst || size <= 0) {
    errno = EINVAL;
    return -1;
  }
  if (s.incoming.empty()) {
    errno = EAGAIN;
    return -1;
  }
  const int n = std::min(size, static_cast<int>(s.incoming.size()));
  std::copy_n(s.incoming.begin(), n, static_cast<uint8_t *>(dst));
  s.incoming.erase(s.incoming.begin(), s.incoming.begin() + n);
  if (s.incoming.empty())
    ResetEvent(s.received);
  return n;
}
int write_wire(void *data, const void *src, int size) {
  auto &s = *static_cast<Session *>(data);
  std::lock_guard lock(s.mu);
  if (s.closed || !src || size <= 0) {
    errno = EPIPE;
    return -1;
  }
  const int n =
      std::min(size, static_cast<int>(kQueueLimit - s.outgoing.size()));
  if (!n) {
    errno = EAGAIN;
    return -1;
  }
  const auto *first = static_cast<const uint8_t *>(src);
  s.outgoing.insert(s.outgoing.end(), first, first + n);
  return n;
}
BOOL wait_wire(void *data, BOOL write, DWORD ms) {
  auto &s = *static_cast<Session *>(data);
  std::unique_lock lock(s.mu);
  auto ready = [&] {
    return s.closed ||
           (write ? s.outgoing.size() < kQueueLimit : !s.incoming.empty());
  };
  return s.changed.wait_for(lock, std::chrono::milliseconds(ms), ready) &&
         !s.closed;
}
HANDLE wire_event(void *data) { return static_cast<Session *>(data)->received; }
BOOL close_wire(void *data) {
  auto &s = *static_cast<Session *>(data);
  std::lock_guard lock(s.mu);
  s.stop_locked();
  return TRUE;
}
rdpTransportLayer *connect_wire(rdpTransport *transport, const char *host,
                                int port, DWORD) {
  auto *s = session_for(transport_get_context(transport));
  std::lock_guard lock(s->mu);
  if (s->closed || s->attached || !host || s->host != host || port != s->port)
    return nullptr;
  auto *layer = transport_layer_new(transport, 0);
  if (!layer)
    return nullptr;
  s->attached = true;
  layer->userContext = s;
  layer->Read = read_wire;
  layer->Write = write_wire;
  layer->Wait = wait_wire;
  layer->GetEvent = wire_event;
  layer->Close = close_wire;
  return layer;
}
int verify_certificate(freerdp *instance, const BYTE *data, size_t length,
                       const char *host, UINT16 port, DWORD flags) {
  auto *s = session_for(instance->context);
  if (!data || !host || s->host != host || s->port != port || flags != 0 ||
      !length || length > kQueueLimit) {
    std::lock_guard lock(s->mu);
    s->phase = rejected;
    return 0;
  }
  std::array<uint8_t, 32> fp{};
  if (data[length - 1] == 0)
    --length;
  const auto decision = VerifyRdpCertificate(
      std::string(reinterpret_cast<const char *>(data), length), host, fp);
  std::unique_lock lock(s->mu);
  if (s->closed || s->trusted)
    return 0;
  if (decision == RdpTrust::compare_fingerprint) {
    s->phase = pin_needed;
    s->fingerprint = fp;
    s->changed.wait(lock, [&] { return s->closed || s->pin != 0; });
  }
  s->trusted = !s->closed &&
               (decision == RdpTrust::trusted ||
                (decision == RdpTrust::compare_fingerprint && s->pin == 1));
  s->phase = s->trusted ? negotiating : rejected;
  return s->trusted ? 2 : 0;
}
BOOL credentials(freerdp *instance, char **username, char **password,
                 char **domain, rdp_auth_reason reason) {
  auto *s = session_for(instance->context);
  std::unique_lock lock(s->mu);
  if (s->closed || !s->trusted || s->supplied || reason != AUTH_NLA ||
      !username || !password || !domain)
    return FALSE;
  s->phase = login_needed;
  s->changed.wait(lock, [&] { return s->closed || !s->password.empty(); });
  if (s->closed)
    return FALSE;
  // A target-local name is explicit. The operator cannot select a domain or
  // SSO.
  const auto machine = s->host.substr(0, s->host.find('.'));
  auto *settings = instance->context->settings;
  const bool stored =
      freerdp_settings_set_string(settings, FreeRDP_Username,
                                  s->user.c_str()) &&
      freerdp_settings_set_string(settings, FreeRDP_Domain, machine.c_str()) &&
      freerdp_settings_set_string(settings, FreeRDP_Password,
                                  s->password.c_str());
  s->clear_password();
  if (!stored)
    return FALSE;
  s->supplied = true;
  s->phase = negotiating;
  return TRUE;
}
BOOL end_paint(rdpContext *ctx) {
  auto *s = session_for(ctx);
  const auto *g = ctx->gdi;
  if (!g || !g->primary_buffer || g->width <= 0 || g->height <= 0 ||
      g->width > kMaxWidth || g->height > kMaxHeight)
    return FALSE;
  const auto row = static_cast<size_t>(g->width) * 4;
  if (g->stride < row)
    return FALSE;
  std::lock_guard lock(s->mu);
  if (s->closed)
    return FALSE;
  s->frame.resize(row * g->height);
  for (int y = 0; y < g->height; ++y)
    memcpy(s->frame.data() + row * y,
           g->primary_buffer + static_cast<size_t>(g->stride) * y, row);
  s->width = g->width;
  s->height = g->height;
  return TRUE;
}
BOOL connected(freerdp *instance) {
  auto *s = session_for(instance->context);
  if (!gdi_init(instance, PIXEL_FORMAT_BGRA32))
    return FALSE;
  instance->context->update->EndPaint = end_paint;
  std::lock_guard lock(s->mu);
  if (!s->trusted || !s->supplied || s->closed)
    return FALSE;
  s->phase = desktop;
  return TRUE;
}
bool configure(freerdp *instance, Session *s) {
  auto *c = instance->context;
  if (!freerdp_set_io_callback_context(c, s))
    return false;
  const auto *old = freerdp_get_io_callbacks(c);
  if (!old)
    return false;
  auto io = *old;
  io.ConnectLayer = connect_wire;
  if (!freerdp_set_io_callbacks(c, &io))
    return false;
  instance->VerifyX509Certificate = verify_certificate;
  instance->AuthenticateEx = credentials;
  instance->PostConnect = connected;
  auto *settings = c->settings;
  return ConfigureRdpSecurity(settings) &&
         freerdp_settings_set_string(settings, FreeRDP_ServerHostname,
                                     s->host.c_str()) &&
         freerdp_settings_set_uint32(settings, FreeRDP_ServerPort, s->port) &&
         freerdp_settings_set_uint32(settings, FreeRDP_DesktopWidth, 1280) &&
         freerdp_settings_set_uint32(settings, FreeRDP_DesktopHeight, 720) &&
         freerdp_settings_set_uint32(settings, FreeRDP_ColorDepth, 32);
}
bool pump(Session *s, freerdp *instance) {
  auto *c = instance->context;
  HANDLE events[MAXIMUM_WAIT_OBJECTS]{s->commands};
  const DWORD count =
      freerdp_get_event_handles(c, events + 1, MAXIMUM_WAIT_OBJECTS - 1);
  if (!count || count >= MAXIMUM_WAIT_OBJECTS)
    return false;
  const DWORD signaled =
      WaitForMultipleObjects(count + 1, events, FALSE, INFINITE);
  if (signaled > WAIT_OBJECT_0 + count)
    return false;
  std::deque<Input> input;
  {
    std::lock_guard lock(s->mu);
    if (s->closed)
      return false;
    input.swap(s->inputs);
    ResetEvent(s->commands);
  }
  for (const auto &e : input) {
    if (e.mouse) {
      if (!freerdp_input_send_mouse_event(c->input, e.flags, e.x, e.y))
        return false;
    } else if (e.y == 1) {
      if (!freerdp_input_send_unicode_keyboard_event(c->input, e.flags, e.x))
        return false;
    } else if (!freerdp_input_send_keyboard_event(c->input, e.flags,
                                                  static_cast<UINT8>(e.x)))
      return false;
  }
  return freerdp_check_event_handles(c) != FALSE;
}
void run(Session *s) {
  static const bool quiet = WLog_SetLogLevel(WLog_GetRoot(), WLOG_OFF) != FALSE;
  auto *instance = quiet ? freerdp_new() : nullptr;
  bool active = false;
  if (instance && freerdp_context_new(instance)) {
    {
      std::lock_guard lock(s->mu);
      s->engine = instance;
    }
    if (configure(instance, s) && freerdp_connect(instance)) {
      active = true;
      while (!freerdp_shall_disconnect_context(instance->context) &&
             pump(s, instance)) {
      }
      (void)freerdp_disconnect(instance);
    }
    {
      std::lock_guard lock(s->mu);
      s->engine = nullptr;
    }
    if (instance->context->gdi)
      gdi_free(instance);
    freerdp_context_free(instance);
  }
  if (instance)
    freerdp_free(instance);
  std::lock_guard lock(s->mu);
  if (s->phase != rejected)
    s->phase = active ? stopped : (s->supplied ? login_failed : unavailable);
  s->stop_locked();
}
} // namespace

#ifdef __ANDROID__
#define EN_RDP extern "C" __attribute__((visibility("default")))
#else
#define EN_RDP extern "C" __declspec(dllexport)
#endif
EN_RDP void *en_rdp_new(const char *host, int port) {
  if (!host || !*host || strlen(host) > 253 || port < 1 || port > 65535)
    return nullptr;
  auto s = std::make_unique<Session>(host, static_cast<UINT16>(port));
  if (!s->received || !s->commands)
    return nullptr;
  s->worker = std::thread(run, s.get());
  return s.release();
}
EN_RDP int en_rdp_feed(Session *s, const uint8_t *bytes, int n) {
  if (!s || !bytes || n <= 0 || n > 65536)
    return 0;
  std::lock_guard lock(s->mu);
  if (s->closed || s->incoming.size() + n > kQueueLimit)
    return 0;
  s->incoming.insert(s->incoming.end(), bytes, bytes + n);
  SetEvent(s->received);
  s->changed.notify_all();
  return 1;
}
EN_RDP int en_rdp_output(Session *s, uint8_t *data, int capacity) {
  if (!s || !data || capacity <= 0)
    return -1;
  std::lock_guard lock(s->mu);
  const int n = std::min(static_cast<int>(s->outgoing.size()), capacity);
  std::copy_n(s->outgoing.begin(), n, data);
  s->outgoing.erase(s->outgoing.begin(), s->outgoing.begin() + n);
  s->changed.notify_all();
  return n;
}
EN_RDP int en_rdp_phase(Session *s, uint8_t *fingerprint) {
  if (!s || !fingerprint)
    return unavailable;
  std::lock_guard lock(s->mu);
  if (s->phase == pin_needed)
    std::copy(s->fingerprint.begin(), s->fingerprint.end(), fingerprint);
  return s->phase;
}
EN_RDP int en_rdp_pin(Session *s, int accept) {
  std::lock_guard lock(s->mu);
  if (s->closed || s->phase != pin_needed || s->pin != 0)
    return 0;
  s->pin = accept ? 1 : -1;
  s->changed.notify_all();
  return 1;
}
EN_RDP int en_rdp_login(Session *s, const char *user, const char *password) {
  if (!s || !user || !password || !*user || !*password || strlen(user) > 256 ||
      strlen(password) > 2048 || strpbrk(user, "\\/@"))
    return 0;
  std::lock_guard lock(s->mu);
  if (s->closed || !s->trusted || s->phase != login_needed || s->supplied ||
      !s->password.empty())
    return 0;
  s->user = user;
  s->password = password;
  s->changed.notify_all();
  return 1;
}
EN_RDP int en_rdp_frame(Session *s, uint8_t *pixels, int capacity, int *width,
                        int *height) {
  std::lock_guard lock(s->mu);
  if (s->frame.empty() || s->closed)
    return 0;
  *width = s->width;
  *height = s->height;
  const int n = static_cast<int>(s->frame.size());
  if (!pixels || capacity < n)
    return -n;
  memcpy(pixels, s->frame.data(), n);
  s->frame.clear();
  return n;
}
EN_RDP int en_rdp_input(Session *s, int mouse, int flags, int x, int y) {
  if (!s || flags < 0 || flags > 65535 || x < 0 || y < 0 || x > 65535 ||
      y > 65535 || (!mouse && (y > 1 || (y == 0 && x > 255))))
    return 0;
  std::lock_guard lock(s->mu);
  if (s->closed || s->phase != desktop || s->inputs.size() >= 1024)
    return 0;
  s->inputs.push_back({mouse != 0, static_cast<UINT16>(flags),
                       static_cast<UINT16>(x), static_cast<UINT16>(y)});
  SetEvent(s->commands);
  return 1;
}
EN_RDP void en_rdp_stop(Session *s) {
  if (!s)
    return;
  std::lock_guard lock(s->mu);
  s->stop_locked();
  if (s->engine)
    (void)freerdp_abort_connect_context(s->engine->context);
}
EN_RDP void en_rdp_free(Session *s) {
  if (!s)
    return;
  en_rdp_stop(s);
  s->worker.join();
  delete s;
}
