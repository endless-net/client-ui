#include <jni.h>
#include <fcntl.h>
#include <linux/fs.h>
#include <limits.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <cstring>

namespace {
bool read_path(JNIEnv *env, jbyteArray input, char (&path)[PATH_MAX]) {
  if (!input) return false;
  const auto n = env->GetArrayLength(input);
  if (n <= 0 || n >= PATH_MAX) return false;
  env->GetByteArrayRegion(input, 0, n, reinterpret_cast<jbyte *>(path));
  path[n] = 0;
  return !env->ExceptionCheck() && !std::memchr(path, 0, n);
}
}

// Kotlin validates both paths in app-private storage. Publish atomically
// even when a remote upload creates the same name during selection.
extern "C" JNIEXPORT jboolean JNICALL
Java_net_endlessnet_endlessnet_1client_1ui_AndroidDocuments_moveDocument(
    JNIEnv *env, jobject, jbyteArray source, jbyteArray destination) {
  char from[PATH_MAX], to[PATH_MAX];
  return read_path(env, source, from) && read_path(env, destination, to) &&
         syscall(SYS_renameat2, AT_FDCWD, from, AT_FDCWD, to, RENAME_NOREPLACE) == 0;
}
