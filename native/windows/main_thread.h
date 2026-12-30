// Flutter wants its messages on the thread of the window. This brings work there, and tells when a camera comes or goes.
#pragma once
#include <windows.h>

#include <functional>

class MainThread {
 public:
  // Made on the thread of the window.
  explicit MainThread(std::function<void()> cameras);
  ~MainThread();
  MainThread(const MainThread&) = delete;
  MainThread& operator=(const MainThread&) = delete;

  // From any thread.
  void Post(std::function<void()> what);
  // Calls `what` every `ms` until it says false. Only one at a time.
  void Every(UINT ms, std::function<bool()> what);

 private:
  static LRESULT CALLBACK Proc(HWND hwnd, UINT message, WPARAM w, LPARAM l);
  HWND hwnd_ = nullptr;
  void* notice_ = nullptr;
  std::function<void()> cameras_;
  std::function<bool()> every_;
};
