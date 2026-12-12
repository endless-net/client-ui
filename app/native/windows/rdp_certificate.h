#pragma once

#include <array>
#include <cstdint>
#include <string>
#ifdef _WIN32
#include <windows.h>
#include <wincrypt.h>
#endif

enum class RdpTrust { rejected, trusted, compare_fingerprint };

// The name comes from the authorized session. The PEM chain is taken from
// the very TLS connection that will carry CredSSP.
RdpTrust VerifyRdpCertificate(const std::string &pem,
                              const std::string &server_name,
                              std::array<uint8_t, 32> &fingerprint);

#ifdef _WIN32
RdpTrust VerifyRdpChain(const std::string &pem, const std::string &server_name,
                        std::array<uint8_t, 32> &fingerprint,
                        HCERTCHAINENGINE engine, FILETIME *at, DWORD flags);
#endif
