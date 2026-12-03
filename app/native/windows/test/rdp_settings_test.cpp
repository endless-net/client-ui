#include "../rdp_settings.h"
#include <memory>

int main() {
  std::unique_ptr<rdpSettings, decltype(&freerdp_settings_free)> settings(
      freerdp_settings_new(0), freerdp_settings_free);
  if (!settings || !ConfigureRdpSecurity(settings.get())) return 1;
  for (auto key : {FreeRDP_NlaSecurity, FreeRDP_ExternalCertificateManagement, FreeRDP_Authentication}) {
    if (!freerdp_settings_get_bool(settings.get(), key)) return 2;
  }
  for (auto key : {FreeRDP_RdpSecurity, FreeRDP_TlsSecurity, FreeRDP_ExtSecurity, FreeRDP_AadSecurity,
                   FreeRDP_IgnoreCertificate, FreeRDP_GatewayEnabled, FreeRDP_AutoReconnectionEnabled,
                   FreeRDP_SmartcardLogon, FreeRDP_RemoteCredentialGuard, FreeRDP_RedirectClipboard}) {
    if (freerdp_settings_get_bool(settings.get(), key)) return 3;
  }
  return freerdp_settings_get_uint32(settings.get(), FreeRDP_ProxyType) == PROXY_TYPE_IGNORE ? 0 : 4;
}
