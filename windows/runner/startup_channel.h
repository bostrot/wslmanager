#ifndef RUNNER_STARTUP_CHANNEL_H_
#define RUNNER_STARTUP_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

// "Start WSL Manager with Windows" for the packaged (MSIX / Store) build.
//
// A packaged app cannot use the registry Run key the direct builds write:
// its HKCU writes are virtualised into the package, so Windows never sees
// the value. What it gets instead is the `windows.startupTask` extension in
// its manifest (`startup_task` in pubspec.yaml's msix_config), switched at
// runtime through Windows.ApplicationModel.StartupTask, which only answers
// a process with package identity — hence the runner, not Dart.
//
//   getState      → {state, error}
//   setEnabled    (bool) → {state, error}
//   launchedAtStartup → bool: this process was started by the startup task
//
// `state` is "enabled", "disabled", "disabledByUser", "disabledByPolicy",
// "enabledByPolicy" or "unavailable" (no package identity, no such task).
// "disabledByUser" is the one Windows will not let an app undo: the user
// switched it off in Task Manager or Settings > Apps > Startup, and only
// they can switch it back on there.
class StartupChannel {
 public:
  // Matches `StartupTaskAutostart.channelName` on the Dart side.
  static constexpr char kChannelName[] =
      "com.bostrot.wsl2distromanager/startup";

  // Matches the `task_id` under `startup_task` in pubspec.yaml.
  static constexpr wchar_t kTaskId[] = L"WSLManagerStartup";

  // Posted to |window| when a call finishes; see StoreChannel.
  static constexpr UINT kAnswerMessage = WM_APP + 0x76;

  StartupChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~StartupChannel();

  // Handles |kAnswerMessage|. Returns true when the message was one of ours.
  bool OnAnswerMessage(LPARAM lparam);

 private:
  using MethodResult = flutter::MethodResult<flutter::EncodableValue>;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<MethodResult> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HWND window_;
};

#endif  // RUNNER_STARTUP_CHANNEL_H_
