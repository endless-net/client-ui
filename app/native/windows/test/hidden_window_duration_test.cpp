#include "../../../windows/runner/hidden_window_duration.h"

int main() {
  HiddenWindowDuration window;
  // The runner starts hidden while Flutter prepares the first frame.
  if (window.Observe(false, false, 10) != 0 ||
      window.Observe(false, false, 900000) != 0) return 1;
  if (window.Observe(true, false, 900010) != 0) return 2;

  // Windows can keep WS_VISIBLE set while the window is minimized.
  if (window.Observe(true, true, 900020) != 0 ||
      window.Observe(true, true, 1200020) != 300000) return 3;
  if (window.Observe(true, false, 1200030) != 0) return 4;

  // Hiding to the tray leaves a restored window non-iconic.
  if (window.Observe(false, false, 1200040) != 0 ||
      window.Observe(false, false, 1200050) != 10) return 5;
  if (window.Observe(true, false, 1200051) != 0 ||
      window.Observe(false, false, 1200052) != 0) return 6;
  return 0;
}
