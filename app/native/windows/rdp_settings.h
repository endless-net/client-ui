#pragma once

#include <freerdp/settings.h>
#include <initializer_list>

// Every allowed authentication path requires CredSSP on the verified TLS
// connection. Gateway and reconnect would allocate another transport.
inline bool ConfigureRdpSecurity(rdpSettings *settings) {
  for (auto key : {FreeRDP_ExternalCertificateManagement,
                   FreeRDP_Authentication, FreeRDP_NlaSecurity,
                   FreeRDP_NegotiateSecurityLayer, FreeRDP_SoftwareGdi}) {
    if (!freerdp_settings_set_bool(settings, key, TRUE))
      return false;
  }
  for (auto key :
       {FreeRDP_RdpSecurity, FreeRDP_TlsSecurity, FreeRDP_ExtSecurity,
        FreeRDP_AadSecurity, FreeRDP_IgnoreCertificate, FreeRDP_GatewayEnabled,
        FreeRDP_AutoReconnectionEnabled, FreeRDP_RestrictedAdminModeRequired,
        FreeRDP_RemoteCredentialGuard, FreeRDP_SmartcardLogon,
        FreeRDP_SupportMultitransport, FreeRDP_RedirectClipboard,
        FreeRDP_SupportGraphicsPipeline}) {
    if (!freerdp_settings_set_bool(settings, key, FALSE))
      return false;
  }
  return freerdp_settings_set_uint32(settings, FreeRDP_ProxyType, PROXY_TYPE_IGNORE);
}
