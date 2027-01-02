// Parts of this file are from the Flutter engine, under the BSD license in
// ../../LICENSE.flutter.
// Copyright 2013 The Flutter Authors. All rights reserved.

// What runtime/ does for the life of the Dart VM, without a VM. The program is
// in the app library, so there is nothing to start and no snapshot to load.
// The engine's headers stay as they are.
#include <algorithm>
#include <thread>

#include "flutter/runtime/dart_snapshot.h"
#include "flutter/runtime/dart_vm.h"
#include "flutter/runtime/dart_vm_data.h"
#include "flutter/runtime/dart_vm_lifecycle.h"
#include "flutter/runtime/isolate_configuration.h"
#include "flutter/runtime/service_protocol.h"

#include "flutter/fml/logging.h"
#include "flutter/lib/ui/ui_dart_state.h"
#include "flutter/lib/ui/window/platform_configuration.h"
#include "third_party/tonic/converter/dart_converter.h"
#include "third_party/tonic/logging/dart_error.h"

namespace flutter {

// --- The snapshot, which holds nothing --------------------------------------

DartSnapshot::DartSnapshot(std::shared_ptr<const fml::Mapping> data,
                           std::shared_ptr<const fml::Mapping> instructions)
    : data_(std::move(data)), instructions_(std::move(instructions)) {}
DartSnapshot::~DartSnapshot() = default;

fml::RefPtr<const DartSnapshot> DartSnapshot::VMSnapshotFromSettings(
    const Settings&) {
  return fml::RefPtr<DartSnapshot>(new DartSnapshot(nullptr, nullptr));
}

fml::RefPtr<const DartSnapshot> DartSnapshot::IsolateSnapshotFromSettings(
    const Settings& settings) {
  return VMSnapshotFromSettings(settings);
}

// --- Errors that nothing caught ----------------------------------------------
// As dart_vm_initializer.cc, which is left out, has them. Without this tonic
// drops them in silence.

namespace {

void LogUnhandledException(Dart_Handle exception_handle,
                           Dart_Handle stack_trace_handle) {
  const std::string error =
      tonic::StdStringFromDart(Dart_ToString(exception_handle));
  const std::string stack_trace =
      tonic::StdStringFromDart(Dart_ToString(stack_trace_handle));

  auto state = flutter::UIDartState::Current();
  if (state && state->unhandled_exception_callback()) {
    auto callback = state->unhandled_exception_callback();
    if (callback(error, stack_trace)) {
      return;
    }
  }

  // Either the exception handler was not set or it could not handle the
  // error, just log the exception.
  FML_LOG(ERROR) << "Unhandled Exception: " << error << std::endl
                 << stack_trace;
}

void ReportUnhandledException(Dart_Handle exception_handle,
                              Dart_Handle stack_trace_handle) {
  // Hooks.dart will call the error handler on PlatformDispatcher if it is
  // not null. If it is null, returns false, fall into the !handled branch
  // below and log.
  // If it is not null, defer to the return value of that closure
  // to determine whether to report via logging.
  bool handled = false;
  auto state = flutter::UIDartState::Current();
  if (!state || !state->platform_configuration()) {
    LogUnhandledException(exception_handle, stack_trace_handle);
    return;
  }
  auto on_error = state->platform_configuration()->on_error();
  if (on_error) {
    FML_DCHECK(!Dart_IsNull(on_error));
    Dart_Handle args[2];
    args[0] = exception_handle;
    args[1] = stack_trace_handle;
    Dart_Handle on_error_result = Dart_InvokeClosure(on_error, 2, args);

    // An exception was thrown by the exception handler.
    if (Dart_IsError(on_error_result)) {
      LogUnhandledException(Dart_ErrorGetException(on_error_result),
                            Dart_ErrorGetStackTrace(on_error_result));

      handled = false;
    } else {
      handled = tonic::DartConverter<bool>::FromDart(on_error_result);
    }
    if (!handled) {
      LogUnhandledException(exception_handle, stack_trace_handle);
    }
  }
}

}  // namespace

// --- The VM's data and the VM -----------------------------------------------

DartVMData::DartVMData(
    const Settings& settings,
    fml::RefPtr<const DartSnapshot> vm_snapshot,
    fml::RefPtr<const DartSnapshot> isolate_snapshot,
    fml::RefPtr<const DartSnapshot> service_isolate_snapshot)
    : settings_(settings),
      vm_snapshot_(std::move(vm_snapshot)),
      isolate_snapshot_(std::move(isolate_snapshot)),
      service_isolate_snapshot_(std::move(service_isolate_snapshot)) {}
DartVMData::~DartVMData() = default;

std::shared_ptr<const DartVMData> DartVMData::Create(
    const Settings& settings,
    fml::RefPtr<const DartSnapshot> vm_snapshot,
    fml::RefPtr<const DartSnapshot> isolate_snapshot) {
  return std::shared_ptr<const DartVMData>(
      new DartVMData(settings, std::move(vm_snapshot),
                     std::move(isolate_snapshot), nullptr));
}

const Settings& DartVMData::GetSettings() const {
  return settings_;
}

fml::RefPtr<const DartSnapshot> DartVMData::GetIsolateSnapshot() const {
  return isolate_snapshot_;
}

bool DartVM::IsRunningPrecompiledCode() {
  return true;
}

DartVM::DartVM(const std::shared_ptr<const DartVMData>& data,
               std::shared_ptr<IsolateNameServer> isolate_name_server)
    : settings_(data->GetSettings()),
      concurrent_message_loop_(fml::ConcurrentMessageLoop::Create(
          std::clamp(std::thread::hardware_concurrency() / 2, 2u, 4u))),
      skia_concurrent_executor_(
          [runner = concurrent_message_loop_->GetTaskRunner()](
              const fml::closure& work) { runner->PostTask(work); }),
      vm_data_(data),
      isolate_name_server_(std::move(isolate_name_server)),
      service_protocol_(std::make_shared<ServiceProtocol>()) {
  SkExecutor::SetDefault(&skia_concurrent_executor_);
  tonic::SetUnhandledExceptionReporter(&ReportUnhandledException);
}
DartVM::~DartVM() {
  SkExecutor::SetDefault(nullptr);
}

std::shared_ptr<DartVM> DartVM::Create(
    const Settings& settings,
    fml::RefPtr<const DartSnapshot> vm_snapshot,
    fml::RefPtr<const DartSnapshot> isolate_snapshot,
    std::shared_ptr<IsolateNameServer> isolate_name_server) {
  return std::shared_ptr<DartVM>(
      new DartVM(DartVMData::Create(settings, std::move(vm_snapshot),
                                    std::move(isolate_snapshot)),
                 std::move(isolate_name_server)));
}

std::shared_ptr<const DartVMData> DartVM::GetVMData() const {
  return vm_data_;
}
std::shared_ptr<ServiceProtocol> DartVM::GetServiceProtocol() const {
  return service_protocol_;
}
std::shared_ptr<fml::ConcurrentTaskRunner>
DartVM::GetConcurrentWorkerTaskRunner() const {
  return concurrent_message_loop_->GetTaskRunner();
}
std::shared_ptr<fml::ConcurrentMessageLoop> DartVM::GetConcurrentMessageLoop() {
  return concurrent_message_loop_;
}

// One VM, which stays until the process ends: a library's heap cannot start
// anew.
static std::shared_ptr<DartVM> the_vm;
static std::shared_ptr<IsolateNameServer> name_server;

DartVMRef::DartVMRef(std::shared_ptr<DartVM> vm) : vm_(std::move(vm)) {}
DartVMRef::DartVMRef(DartVMRef&&) = default;
DartVMRef::~DartVMRef() = default;

DartVMRef DartVMRef::Create(const Settings& settings,
                            fml::RefPtr<const DartSnapshot> vm_snapshot,
                            fml::RefPtr<const DartSnapshot> isolate_snapshot) {
  if (!the_vm) {
    name_server = std::make_shared<IsolateNameServer>();
    the_vm = DartVM::Create(settings, std::move(vm_snapshot),
                            std::move(isolate_snapshot), name_server);
  }
  return DartVMRef(the_vm);
}

std::shared_ptr<IsolateNameServer> DartVMRef::GetIsolateNameServer() {
  return name_server;
}

// --- What to launch ---------------------------------------------------------

IsolateConfiguration::IsolateConfiguration() = default;
IsolateConfiguration::~IsolateConfiguration() = default;

namespace {
class InTheLibrary final : public IsolateConfiguration {
 public:
  bool IsNullSafetyEnabled(const DartSnapshot&) override { return true; }

 protected:
  bool DoPrepareIsolate(DartIsolate&) override { return true; }
};
}  // namespace

std::unique_ptr<IsolateConfiguration> IsolateConfiguration::InferFromSettings(
    const Settings&,
    const std::shared_ptr<AssetManager>&,
    const fml::RefPtr<fml::TaskRunner>&,
    IsolateLaunchType) {
  return std::make_unique<InTheLibrary>();
}

std::unique_ptr<IsolateConfiguration> IsolateConfiguration::CreateForKernel(
    std::unique_ptr<const fml::Mapping>) {
  return nullptr;  // hot restart: there is no kernel to run
}

// --- The development tools, which have nothing to serve ---------------------

const std::string_view ServiceProtocol::kScreenshotExtensionName =
    "_flutter.screenshot";
const std::string_view ServiceProtocol::kScreenshotSkpExtensionName =
    "_flutter.screenshotSkp";
const std::string_view ServiceProtocol::kRunInViewExtensionName =
    "_flutter.runInView";
const std::string_view ServiceProtocol::kFlushUIThreadTasksExtensionName =
    "_flutter.flushUIThreadTasks";
const std::string_view ServiceProtocol::kSetAssetBundlePathExtensionName =
    "_flutter.setAssetBundlePath";
const std::string_view ServiceProtocol::kGetDisplayRefreshRateExtensionName =
    "_flutter.getDisplayRefreshRate";
const std::string_view ServiceProtocol::kGetSkSLsExtensionName =
    "_flutter.getSkSLs";
const std::string_view
    ServiceProtocol::kEstimateRasterCacheMemoryExtensionName =
        "_flutter.estimateRasterCacheMemory";
const std::string_view ServiceProtocol::kReloadAssetFonts =
    "_flutter.reloadAssetFonts";
const std::string_view ServiceProtocol::kGetPipelineUsageExtensionName =
    "_flutter.getPipelineUsage";

ServiceProtocol::ServiceProtocol() = default;
ServiceProtocol::~ServiceProtocol() = default;
void ServiceProtocol::AddHandler(Handler*, const Handler::Description&) {}
void ServiceProtocol::RemoveHandler(Handler*) {}
void ServiceProtocol::SetHandlerDescription(Handler*,
                                            const Handler::Description&) {}
void ServiceProtocol::Handler::Description::Write(
    Handler*,
    rapidjson::Value&,
    rapidjson::MemoryPoolAllocator<>&) const {}

}  // namespace flutter
