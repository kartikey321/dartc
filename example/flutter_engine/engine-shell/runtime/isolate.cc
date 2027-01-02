// Parts of this file are from the Flutter engine, under the BSD license in
// ../../LICENSE.flutter.
// Copyright 2013 The Flutter Authors. All rights reserved.

// runtime/DartIsolate without a VM. The app library is the one isolate: this
// makes the state behind it, as the engine's code knows it, and starts main.
#include "flutter/lib/ui/dart_ui.h"
#include "flutter/lib/ui/window/platform_configuration.h"
#include "flutter/runtime/dart_isolate.h"
#include "flutter/runtime/dart_isolate_group_data.h"
#include "flutter/runtime/dart_snapshot.h"
#include "flutter/runtime/dart_vm_lifecycle.h"
#include "flutter/runtime/isolate_configuration.h"
#include "third_party/tonic/dart_class_library.h"
#include "third_party/tonic/dart_class_provider.h"

// vm.cc of step 2, and the exports of shell.dart.
void vm_set_isolate_data(void* data);
Dart_Isolate vm_isolate();
extern "C" void engineLaunch();

namespace flutter {

// Of the one root isolate. tonic reaches the state through this pointer.
static std::shared_ptr<DartIsolate>* root;
static std::unique_ptr<DartIsolateGroupData> group;

DartIsolate::Flags::Flags() : flags_{} {}
DartIsolate::Flags::~Flags() = default;

DartIsolate::AutoFireClosure::AutoFireClosure(const fml::closure& closure)
    : closure_(closure) {}
DartIsolate::AutoFireClosure::~AutoFireClosure() {
  if (closure_) {
    closure_();
  }
}

DartIsolate::DartIsolate(const Settings& settings,
                         bool is_root_isolate,
                         const UIDartState::Context& context,
                         bool is_spawning_in_group)
    : UIDartState(settings.task_observer_add,
                  settings.task_observer_remove,
                  settings.log_tag,
                  settings.unhandled_exception_callback,
                  settings.log_message_callback,
                  DartVMRef::GetIsolateNameServer(),
                  is_root_isolate,
                  context),
      may_insecurely_connect_to_all_domains_(
          settings.may_insecurely_connect_to_all_domains),
      is_platform_isolate_(false),
      is_spawning_in_group_(is_spawning_in_group),
      domain_network_policy_(settings.domain_network_policy) {}

DartIsolate::~DartIsolate() = default;

std::weak_ptr<DartIsolate> DartIsolate::CreateRunningRootIsolate(
    const Settings& settings,
    const fml::RefPtr<const DartSnapshot>& isolate_snapshot,
    std::unique_ptr<PlatformConfiguration> platform_configuration,
    Flags,
    const fml::closure& root_isolate_create_callback,
    const fml::closure& isolate_create_callback,
    const fml::closure& isolate_shutdown_callback,
    std::optional<std::string>,
    std::optional<std::string>,
    const std::vector<std::string>&,
    std::unique_ptr<IsolateConfiguration>,
    const UIDartState::Context& context,
    const DartIsolate*,
    std::shared_ptr<NativeAssetsManager> native_assets_manager) {
  if (root) {
    return {};  // main cannot start twice in one heap
  }
  auto isolate = std::shared_ptr<DartIsolate>(
      new DartIsolate(settings, true, context));
  root = new std::shared_ptr<DartIsolate>(isolate);
  group = std::make_unique<DartIsolateGroupData>(
      settings, isolate_snapshot, context.advisory_script_uri,
      context.advisory_script_entrypoint, nullptr, isolate_create_callback,
      isolate_shutdown_callback, std::move(native_assets_manager));
  vm_set_isolate_data(root);

  Dart_EnterScope();
  isolate->SetIsolate(vm_isolate());
  isolate->class_library().add_provider(
      "ui",
      std::make_unique<tonic::DartClassProvider>(isolate.get(), "dart:ui"));
  isolate->SetPlatformConfiguration(std::move(platform_configuration));
  DartUI::InitForIsolate(settings);
  if (settings.root_isolate_create_callback) {
    settings.root_isolate_create_callback(*isolate);
  }
  Dart_ExitScope();

  if (root_isolate_create_callback) {
    root_isolate_create_callback();
  }
  // main runs from a timer, as in the VM after the views are there.
  engineLaunch();
  isolate->phase_ = Phase::Running;
  // The engine drains its microtasks after a task, which is what arms a timer.
  isolate->GetTaskRunners().GetUITaskRunner()->PostTask(
      [isolate] { isolate->FlushMicrotasksNow(); });
  return isolate;
}

DartIsolate::Phase DartIsolate::GetPhase() const {
  return phase_;
}
std::string DartIsolate::GetServiceId() {
  return "";
}
DartIsolateGroupData& DartIsolate::GetIsolateGroupData() {
  return *group;
}
const DartIsolateGroupData& DartIsolate::GetIsolateGroupData() const {
  return *group;
}
void DartIsolate::SetOwnerToCurrentThread() {}
bool DartIsolate::LoadLoadingUnit(intptr_t,
                                  std::unique_ptr<const fml::Mapping>,
                                  std::unique_ptr<const fml::Mapping>) {
  return false;  // a dartc library has no deferred parts to load
}
void DartIsolate::LoadLoadingUnitError(intptr_t, const std::string&, bool) {}
Dart_Isolate DartIsolate::CreatePlatformIsolate(Dart_Handle, char**) {
  return nullptr;
}

bool DartIsolate::Shutdown() {
  if (phase_ == Phase::Shutdown) {
    return false;
  }
  phase_ = Phase::Shutdown;
  shutdown_callbacks_.clear();
  Dart_EnterScope();
  SetPlatformConfiguration(nullptr);
  Dart_ExitScope();
  return true;
}

}  // namespace flutter
