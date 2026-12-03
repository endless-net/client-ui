#pragma once

#include <array>
#include <cstdint>
#include <string>
#include <windows.h>
#include <wincrypt.h>

enum class RdpTrust { rejected, trusted, compare_fingerprint };

// The name comes from the authorized session. The PEM chain is taken from
// the very TLS connection that will carry CredSSP.
RdpTrust VerifyRdpCertificate(const std::string &pem,
                              const std::string &server_name,
                              std::array<uint8_t, 32> &fingerprint);

RdpTrust VerifyRdpChain(const std::string &pem, const std::string &server_name,
                        std::array<uint8_t, 32> &fingerprint,
                        HCERTCHAINENGINE engine, FILETIME *at, DWORD flags);
