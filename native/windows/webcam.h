// Webcams on Windows, by the source reader of Media Foundation. The same parts as native/linux/webcam.h.
#pragma once
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "../hands.h"

struct WebcamLens {
  std::string id;    // the link of the system to the device
  std::string name;
  bool light = false;
  HandCan can;
};

class Webcam {
 public:
  // What happens is told from the thread of the camera.
  struct State {
    std::string status;
    uint32_t wide = 0;
    uint32_t high = 0;
    double cut = 1;
    Hand now;
  };
  using Say = std::function<void(const State&)>;

  static std::vector<WebcamLens> All();
  static std::vector<std::string> Facts();

  explicit Webcam(Say say) : say_(std::move(say)) {}
  ~Webcam() { Close(); }
  Webcam(const Webcam&) = delete;
  Webcam& operator=(const Webcam&) = delete;

  void Open(const std::string& id, uint32_t live, double zoom, double ev, const Hand& hand);
  void Set(double zoom, double ev, const Hand& hand);
  // Writes `folder`/original.jpg. Returns "" when done, else "full" or "failed".
  std::string Take(const std::string& folder);
  void Close();

 private:
  class Work;
  void Run(std::string id, uint32_t live);

  Say say_;
  std::thread thread_;
  std::mutex lock_;
  std::condition_variable done_;
  std::atomic<bool> stop_{false};

  // Asked for from outside, under `lock_`.
  double zoom_ = 1;
  double ev_ = 0;
  Hand hand_;
  bool changed_ = false;
  std::string want_;
  std::string outcome_;
  bool taken_ = false;
};
