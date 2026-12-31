// Webcams on Linux, straight from the kernel (V4L2).
#pragma once
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "yfcm.h"

struct WebcamLens {
  std::string id;    // the path, /dev/video0
  std::string name;  // as the camera calls itself
  bool light = false;
};

// One camera at work, on a thread of its own.
class Webcam {
 public:
  // What happens is told from the thread of the camera.
  struct State {
    std::string status;
    uint32_t wide = 0, high = 0;
    double cut = 1;
  };
  using Say = std::function<void(const State&)>;

  static std::vector<WebcamLens> All();
  static std::vector<std::string> Facts();

  explicit Webcam(Say say) : say_(std::move(say)) {}
  ~Webcam() { Close(); }

  void Open(const std::string& path, uint32_t live, double zoom, double ev);
  void Set(double zoom, double ev);
  // Writes `folder`/original.jpg. Returns "" when done, else "full" or "failed".
  std::string Take(const std::string& folder);
  void Close();
  // Rows and speed of the feed, 0 while there is none. From any thread.
  std::atomic<uint32_t> high{0}, fps{0};

 private:
  struct Buffer {
    void* data;
    size_t size;
  };
  void Run(std::string path, uint32_t live);
  bool Start(const YfcmFormat& format);
  void Stop();
  void Apply();
  // Waits for the newest frame. False when the camera is gone or nothing came in time.
  bool Next(int ms, uint32_t* index, uint32_t* bytes);
  void Give(uint32_t index);
  void Tell(const char* status);
  std::string Photo(const std::string& path);

  Say say_;
  std::thread thread_;
  std::mutex lock_;
  std::condition_variable done_;
  std::atomic<bool> stop_{false};

  // Asked for from outside, under `lock_`.
  double zoom_ = 1, ev_ = 0;
  bool changed_ = false;
  std::string want_;     // the file of the next photo
  std::string outcome_;  // of the last photo
  bool taken_ = false;

  // Only on the thread of the camera.
  int fd_ = -1;
  uint32_t live_now_ = 0;
  bool gone_ = false;
  std::string name_;
  std::vector<YfcmFormat> formats_;
  YfcmFormat now_{};
  uint32_t line_ = 0;
  uint8_t matrix_ = 1;
  bool full_ = false;
  std::vector<Buffer> buffers_;
};
