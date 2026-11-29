#include "startup_channel.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.ApplicationModel.Activation.h>
#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.h>

#include <cstdio>
#include <thread>
#include <utility>

namespace {

using winrt::Windows::ApplicationModel::AppInstance;
using winrt::Windows::ApplicationModel::StartupTask;
using winrt::Windows::ApplicationModel::StartupTaskState;
using winrt::Windows::ApplicationModel::Activation::ActivationKind;

using MethodResult = flutter::MethodResult<flutter::EncodableValue>;

// A call in flight; same ownership as StoreChannel's Lookup.
struct Call {
  std::unique_ptr<MethodResult> result;
  flutter::EncodableValue reply;
};

const char* StateName(StartupTaskState state) {
  switch (state) {
    case StartupTaskState::Enabled:
      return "enabled";
    case StartupTaskState::Disabled:
      return "disabled";
    case StartupTaskState::DisabledByUser:
      return "disabledByUser";
    case StartupTaskState::DisabledByPolicy:
      return "disabledByPolicy";
    case StartupTaskState::EnabledByPolicy:
      return "enabledByPolicy";
    default:
      return "unavailable";
  }
}

std::string HresultText(HRESULT code) {
  char buffer[32];
  std::snprintf(buffer, sizeof(buffer), "winrt 0x%08lX",
                static_cast<unsigned long>(code));
  return buffer;
}

flutter::EncodableValue Encode(const std::string& state,
                               const std::string& error) {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("state")] = flutter::EncodableValue(state);
  map[flutter::EncodableValue("error")] =
      error.empty() ? flutter::EncodableValue()
                    : flutter::EncodableValue(error);
  return flutter::EncodableValue(map);
}

// Reads, or with |change| switches, the startup task. Blocks on the WinRT
// calls, so it runs on a worker thread in a multi-threaded apartment.
// |enable| is only read when |change| is set.
flutter::EncodableValue Run(bool change, bool enable) {
  std::string state = "unavailable";
  std::string error;
  bool apartment = false;
  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    apartment = true;
    StartupTask task = StartupTask::GetAsync(StartupChannel::kTaskId).get();
    StartupTaskState current = task.State();
    if (change && enable) {
      // A desktop app is not asked a question here; Windows enables the
      // task unless the user or a policy has disabled it, and answers with
      // the state it ended up in either way.
      current = task.RequestEnableAsync().get();
    } else if (change) {
      task.Disable();
      current = task.State();
    }
    state = StateName(current);
  } catch (const winrt::hresult_error& failure) {
    // No package identity (the direct builds), or no task by that id.
    error = HresultText(failure.code());
  } catch (...) {
    error = "unknown";
  }
  if (apartment) winrt::uninit_apartment();
  return Encode(state, error);
}

flutter::EncodableValue LaunchedAtStartup() {
  bool launched = false;
  bool apartment = false;
  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    apartment = true;
    auto args = AppInstance::GetActivatedEventArgs();
    launched = args && args.Kind() == ActivationKind::StartupTask;
  } catch (...) {
    // Unpackaged: no activation arguments to read.
  }
  if (apartment) winrt::uninit_apartment();
  return flutter::EncodableValue(launched);
}

}  // namespace

StartupChannel::StartupChannel(flutter::BinaryMessenger* messenger,
                               HWND window)
    : channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kChannelName,
          &flutter::StandardMethodCodec::GetInstance())),
      window_(window) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleMethodCall(call, std::move(result));
  });
}

StartupChannel::~StartupChannel() {
  channel_->SetMethodCallHandler(nullptr);
}

void StartupChannel::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<MethodResult> result) {
  const std::string& method = call.method_name();
  int kind = 0;
  bool enable = false;
  if (method == "getState") {
    kind = 0;
  } else if (method == "setEnabled") {
    kind = 1;
    const auto* argument = std::get_if<bool>(call.arguments());
    if (!argument) {
      result->Error("bad-args", "setEnabled takes a bool");
      return;
    }
    enable = *argument;
  } else if (method == "launchedAtStartup") {
    kind = 2;
  } else {
    result->NotImplemented();
    return;
  }

  // Off the platform thread, replying through |kAnswerMessage|; see
  // StoreChannel::HandleMethodCall for why.
  auto* pending = new Call{std::move(result), flutter::EncodableValue()};
  const HWND window = window_;
  std::thread([pending, window, kind, enable] {
    pending->reply = kind == 2 ? LaunchedAtStartup() : Run(kind == 1, enable);
    ::PostMessage(window, kAnswerMessage, 0,
                  reinterpret_cast<LPARAM>(pending));
  }).detach();
}

bool StartupChannel::OnAnswerMessage(LPARAM lparam) {
  std::unique_ptr<Call> pending(reinterpret_cast<Call*>(lparam));
  if (!pending) return false;
  pending->result->Success(pending->reply);
  return true;
}
