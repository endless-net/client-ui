#include "../windows/rdp_certificate.h"
#include <openssl/err.h>
#include <openssl/pem.h>
#include <openssl/x509v3.h>
#include <dirent.h>
#include <memory>

namespace {
void free_chain(STACK_OF(X509) *chain) { sk_X509_pop_free(chain, X509_free); }

// Android's CA filenames use the old subject hash. Explicitly load only
// the system trust store, never certificates from a writable app directory.
bool system_roots(X509_STORE *store) {
  std::string base = "/apex/com.android.conscrypt/cacerts/";
  DIR *dir = opendir(base.c_str());
  if (!dir) {
    base = "/system/etc/security/cacerts/";
    dir = opendir(base.c_str());
  }
  if (!dir) return false;
  bool loaded = false;
  while (const auto *entry = readdir(dir)) {
    if (*entry->d_name == '.') continue;
    if (X509_STORE_load_file(store, (base + entry->d_name).c_str()) == 1)
      loaded = true;
    ERR_clear_error();
  }
  closedir(dir);
  return loaded;
}
} // namespace

RdpTrust VerifyRdpCertificate(const std::string &pem, const std::string &host,
                              std::array<uint8_t, 32> &fingerprint) {
  if (host.empty() || host.size() > 253 || host.find('\0') != std::string::npos ||
      pem.empty() || pem.size() > 1024 * 1024 || pem.find('\0') != std::string::npos)
    return RdpTrust::rejected;
  std::unique_ptr<BIO, decltype(&BIO_free)> bio(
      BIO_new_mem_buf(pem.data(), static_cast<int>(pem.size())), BIO_free);
  if (!bio) return RdpTrust::rejected;
  std::unique_ptr<X509, decltype(&X509_free)> leaf(
      PEM_read_bio_X509(bio.get(), nullptr, nullptr, nullptr), X509_free);
  if (!leaf || X509_cmp_current_time(X509_get0_notBefore(leaf.get())) >= 0 ||
      X509_cmp_current_time(X509_get0_notAfter(leaf.get())) <= 0 ||
      X509_check_purpose(leaf.get(), X509_PURPOSE_SSL_SERVER, 0) != 1 ||
      X509_check_host(leaf.get(), host.data(), host.size(),
                      X509_CHECK_FLAG_NO_PARTIAL_WILDCARDS, nullptr) != 1)
    return RdpTrust::rejected;
  std::unique_ptr<STACK_OF(X509), decltype(&free_chain)> chain(sk_X509_new_null(), free_chain);
  if (!chain) return RdpTrust::rejected;
  while (auto *cert = PEM_read_bio_X509(bio.get(), nullptr, nullptr, nullptr)) {
    if (sk_X509_num(chain.get()) >= 16 || !sk_X509_push(chain.get(), cert)) {
      X509_free(cert);
      return RdpTrust::rejected;
    }
  }
  ERR_clear_error();
  std::unique_ptr<X509_STORE, decltype(&X509_STORE_free)> store(X509_STORE_new(), X509_STORE_free);
  std::unique_ptr<X509_STORE_CTX, decltype(&X509_STORE_CTX_free)> ctx(
      X509_STORE_CTX_new(), X509_STORE_CTX_free);
  if (!store || !ctx || !system_roots(store.get()) ||
      !X509_STORE_CTX_init(ctx.get(), store.get(), leaf.get(), chain.get()) ||
      !X509_STORE_CTX_set_purpose(ctx.get(), X509_PURPOSE_SSL_SERVER))
    return RdpTrust::rejected;
  if (X509_verify_cert(ctx.get()) == 1) return RdpTrust::trusted;
  unsigned size = 0;
  if (X509_STORE_CTX_get_error(ctx.get()) != X509_V_ERR_DEPTH_ZERO_SELF_SIGNED_CERT ||
      sk_X509_num(chain.get()) != 0 || X509_self_signed(leaf.get(), 1) != 1 ||
      X509_digest(leaf.get(), EVP_sha256(), fingerprint.data(), &size) != 1 ||
      size != fingerprint.size()) return RdpTrust::rejected;
  return RdpTrust::compare_fingerprint;
}
