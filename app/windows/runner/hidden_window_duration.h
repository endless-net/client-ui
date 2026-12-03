#ifndef RUNNER_HIDDEN_WINDOW_DURATION_H_
#define RUNNER_HIDDEN_WINDOW_DURATION_H_

#include <cstdint>
#include <optional>

class HiddenWindowDuration {
 public:
  int64_t Observe(bool visible, bool minimized, uint64_t now_ms) {
    if (visible && !minimized) {
      was_visible_ = true;
      hidden_since_.reset();
    } else if (was_visible_) {
      if (!hidden_since_) hidden_since_ = now_ms;
      return static_cast<int64_t>(now_ms - *hidden_since_);
    }
    return 0;
  }

 private:
  bool was_visible_ = false;
  std::optional<uint64_t> hidden_since_;
};

#endif  // RUNNER_HIDDEN_WINDOW_DURATION_H_
