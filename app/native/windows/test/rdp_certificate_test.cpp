#include "../rdp_certificate.h"

#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <vector>

namespace {
std::string read(const std::filesystem::path &path) {
  std::ifstream stream(path, std::ios::binary);
  return {std::istreambuf_iterator<char>(stream),
          std::istreambuf_iterator<char>()};
}
bool addFixture(HCERTSTORE store, const std::string &pem, bool crl = false) {
  DWORD length = 0;
  if (!CryptStringToBinaryA(pem.c_str(), 0, CRYPT_STRING_BASE64HEADER, nullptr,
                            &length, nullptr, nullptr))
    return false;
  std::vector<BYTE> der(length);
  if (!CryptStringToBinaryA(pem.c_str(), 0, CRYPT_STRING_BASE64HEADER,
                            der.data(), &length, nullptr, nullptr)) return false;
  if (crl) return CertAddEncodedCRLToStore(store, X509_ASN_ENCODING, der.data(), length,
                                            CERT_STORE_ADD_ALWAYS, nullptr);
  return CertAddEncodedCertificateToStore(store, X509_ASN_ENCODING, der.data(),
                                          length, CERT_STORE_ADD_ALWAYS, nullptr);
}
} // namespace

int main(int argc, char **argv) {
  if (argc != 2)
    return 1;
  const std::filesystem::path fixtures(argv[1]);
  const auto leaf = read(fixtures / "server.pem");
  const auto wrongUse = read(fixtures / "client-only.pem");
  const auto issued = read(fixtures / "issued.pem");
  const auto ca = read(fixtures / "ca.pem");
  const auto revoked = read(fixtures / "revoked.pem");
  if (leaf.empty() || wrongUse.empty() || issued.empty())
    return 2;
  auto roots = CertOpenStore(CERT_STORE_PROV_MEMORY, 0, 0,
                             CERT_STORE_CREATE_NEW_FLAG, nullptr);
  if (!roots)
    return 3;
  CERT_CHAIN_ENGINE_CONFIG cfg{};
  cfg.cbSize = sizeof(cfg);
  cfg.hExclusiveRoot = roots;
  cfg.cAdditionalStore = 1;
  cfg.rghAdditionalStore = &roots;
  const DWORD flags = CERT_CHAIN_CACHE_ONLY_URL_RETRIEVAL |
                      CERT_CHAIN_DISABLE_AIA |
                      CERT_CHAIN_DISABLE_AUTH_ROOT_AUTO_UPDATE |
                      CERT_CHAIN_REVOCATION_CHECK_CACHE_ONLY;
  int failures = 0;
  for (const bool trusted : {false, true}) {
    if (trusted && (!addFixture(roots, leaf) || !addFixture(roots, ca) ||
                    !addFixture(roots, read(fixtures / "revocations.pem"), true)))
      return 4;
    HCERTCHAINENGINE engine = nullptr;
    if (!CertCreateCertificateChainEngine(&cfg, &engine)) {
      std::cerr << "Memory chain engine: " << GetLastError() << '\n';
      return 5;
    }
    auto check = [&](const char *label, const std::string &pem,
                     const std::string &name, WORD year, RdpTrust expected) {
      SYSTEMTIME system{};
      system.wYear = year;
      system.wMonth = 1;
      system.wDay = 15;
      FILETIME at{};
      std::array<uint8_t, 32> digest{};
      if (!SystemTimeToFileTime(&system, &at) ||
          VerifyRdpChain(pem, name, digest, engine, &at, flags) != expected ||
          (expected == RdpTrust::compare_fingerprint &&
           digest == std::array<uint8_t, 32>{})) {
        std::cerr << label << " (trusted root=" << trusted << ") failed\n";
        ++failures;
      }
    };
    check("server", leaf, "rdp.example.invalid", 2026,
          trusted ? RdpTrust::trusted : RdpTrust::compare_fingerprint);
    check("wrong name", leaf, "other.example.invalid", 2026,
          RdpTrust::rejected);
    check("expired", leaf, "rdp.example.invalid", 2037, RdpTrust::rejected);
    check("not yet valid", leaf, "rdp.example.invalid", 2020,
          RdpTrust::rejected);
    check("client-only EKU", wrongUse, "rdp.example.invalid", 2026,
          RdpTrust::rejected);
    check("issued leaf", issued, "rdp.example.invalid", 2026,
          trusted ? RdpTrust::trusted : RdpTrust::rejected);
    check("revoked leaf", revoked, "rdp.example.invalid", 2026, RdpTrust::rejected);
    check("malformed", leaf + "!", "rdp.example.invalid", 2026,
          RdpTrust::rejected);
    CertFreeCertificateChainEngine(engine);
  }
  CertCloseStore(roots, 0);
  return failures ? 6 : 0;
}
