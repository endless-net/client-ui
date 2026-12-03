#include "rdp_certificate.h"

#include <windows.h>

#include <bcrypt.h>
#include <memory>
#include <vector>
#include <wincrypt.h>

namespace {
struct MemoryStore {
  HCERTSTORE value = CertOpenStore(CERT_STORE_PROV_MEMORY, 0, 0,
                                   CERT_STORE_CREATE_NEW_FLAG, nullptr);
  ~MemoryStore() {
    if (value)
      CertCloseStore(value, 0);
  }
};
struct Certificates {
  PCCERT_CONTEXT leaf = nullptr;
  PCCERT_CHAIN_CONTEXT chain = nullptr;
  ~Certificates() {
    if (chain)
      CertFreeCertificateChain(chain);
    if (leaf)
      CertFreeCertificateContext(leaf);
  }
};

bool ReadChain(const std::string &pem, HCERTSTORE store, Certificates &certs) {
  const std::string begin = "-----BEGIN CERTIFICATE-----";
  const std::string end = "-----END CERTIFICATE-----";
  size_t pos = 0;
  for (unsigned count = 0; count < 32; ++count) {
    pos = pem.find_first_not_of(" \t\r\n", pos);
    if (pos == std::string::npos)
      return certs.leaf != nullptr;
    if (pem.compare(pos, begin.size(), begin) != 0)
      return false;
    const auto last = pem.find(end, pos + begin.size());
    if (last == std::string::npos)
      return false;
    const auto length = static_cast<DWORD>(last + end.size() - pos);
    DWORD size = 0;
    if (!CryptStringToBinaryA(pem.data() + pos, length,
                              CRYPT_STRING_BASE64HEADER, nullptr, &size,
                              nullptr, nullptr) ||
        !size)
      return false;
    std::vector<BYTE> der(size);
    if (!CryptStringToBinaryA(pem.data() + pos, length,
                              CRYPT_STRING_BASE64HEADER, der.data(), &size,
                              nullptr, nullptr))
      return false;
    if (!CertAddEncodedCertificateToStore(store, X509_ASN_ENCODING, der.data(),
                                          size, CERT_STORE_ADD_ALWAYS,
                                          certs.leaf ? nullptr : &certs.leaf))
      return false;
    pos = last + end.size();
  }
  return false;
}

bool Policy(PCCERT_CHAIN_CONTEXT chain, wchar_t *name, DWORD flags) {
  SSL_EXTRA_CERT_CHAIN_POLICY_PARA ssl{};
  ssl.cbSize = sizeof(ssl);
  ssl.dwAuthType = AUTHTYPE_SERVER;
  ssl.pwszServerName = name;
  CERT_CHAIN_POLICY_PARA policy{};
  policy.cbSize = sizeof(policy);
  policy.dwFlags = flags;
  policy.pvExtraPolicyPara = &ssl;
  CERT_CHAIN_POLICY_STATUS status{};
  status.cbSize = sizeof(status);
  return CertVerifyCertificateChainPolicy(CERT_CHAIN_POLICY_SSL, chain, &policy,
                                          &status) &&
         status.dwError == 0;
}
} // namespace

RdpTrust VerifyRdpCertificate(const std::string &pem,
                              const std::string &server_name,
                              std::array<uint8_t, 32> &fingerprint) {
  return VerifyRdpChain(pem, server_name, fingerprint, nullptr, nullptr, 0);
}

RdpTrust VerifyRdpChain(const std::string &pem, const std::string &server_name,
                        std::array<uint8_t, 32> &fingerprint,
                        HCERTCHAINENGINE engine, FILETIME *at, DWORD flags) {
  if (server_name.empty() || server_name.size() > 253 || pem.empty() ||
      pem.size() > 1024 * 1024 || pem.find('\0') != std::string::npos ||
      server_name.find('\0') != std::string::npos)
    return RdpTrust::rejected;
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                         server_name.c_str(), -1, nullptr, 0);
  std::vector<wchar_t> name(length > 0 ? length : 1);
  if (length <= 1 ||
      !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, server_name.c_str(),
                           -1, name.data(), length))
    return RdpTrust::rejected;
  MemoryStore store;
  Certificates c;
  if (!store.value || !ReadChain(pem, store.value, c) ||
      CertVerifyTimeValidity(at, c.leaf->pCertInfo) != 0)
    return RdpTrust::rejected;
  CERT_CHAIN_PARA params{};
  params.cbSize = sizeof(params);
  char server_auth[] = szOID_PKIX_KP_SERVER_AUTH;
  LPSTR usage[] = {server_auth};
  params.RequestedUsage.dwType = USAGE_MATCH_TYPE_AND;
  params.RequestedUsage.Usage.cUsageIdentifier = 1;
  params.RequestedUsage.Usage.rgpszUsageIdentifier = usage;
  if (!CertGetCertificateChain(engine, c.leaf, at, store.value, &params,
                               CERT_CHAIN_REVOCATION_CHECK_CHAIN_EXCLUDE_ROOT | flags,
                               nullptr, &c.chain))
    return RdpTrust::rejected;
  if (Policy(c.chain, name.data(), 0))
    return RdpTrust::trusted;
  if (c.chain->TrustStatus.dwErrorStatus != CERT_TRUST_IS_UNTRUSTED_ROOT ||
      c.chain->cChain != 1 || c.chain->rgpChain[0]->cElement != 1 ||
      !CertCompareCertificateName(X509_ASN_ENCODING, &c.leaf->pCertInfo->Issuer,
                                  &c.leaf->pCertInfo->Subject) ||
      !CryptVerifyCertificateSignatureEx(
          0, X509_ASN_ENCODING, CRYPT_VERIFY_CERT_SIGN_SUBJECT_CERT,
          const_cast<CERT_CONTEXT *>(c.leaf),
          CRYPT_VERIFY_CERT_SIGN_ISSUER_CERT,
          const_cast<CERT_CONTEXT *>(c.leaf), 0, nullptr) ||
      !Policy(c.chain, name.data(), CERT_CHAIN_POLICY_ALLOW_UNKNOWN_CA_FLAG))
    return RdpTrust::rejected;
  DWORD bytes = static_cast<DWORD>(fingerprint.size());
  if (!CryptHashCertificate2(BCRYPT_SHA256_ALGORITHM, 0, nullptr,
                             c.leaf->pbCertEncoded, c.leaf->cbCertEncoded,
                             fingerprint.data(), &bytes) ||
      bytes != fingerprint.size())
    return RdpTrust::rejected;
  return RdpTrust::compare_fingerprint;
}
