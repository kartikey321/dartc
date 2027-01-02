// Does the shell's job for one frame with no window: makes the state lib/ui
// expects, answers the PlatformConfiguration, and draws the scene with Skia.
//
//   host <icudtl.dat> <frame.png> <width> <height> [script]
//
// With `script` it sends the touches of ../widget-frame/script.h and saves a
// picture for each step beside <frame.png>.
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "flutter/common/settings.h"
#include "flutter/common/task_runners.h"
#include "flutter/display_list/skia/dl_sk_canvas.h"
#include "flutter/flow/compositor_context.h"
#include "flutter/flow/layers/layer_tree.h"
#include "flutter/fml/icu_util.h"
#include "flutter/fml/message_loop.h"
#include "flutter/lib/ui/compositing/scene.h"
#include "flutter/lib/ui/dart_ui.h"
#include "flutter/lib/ui/text/font_collection.h"
#include "flutter/lib/ui/ui_dart_state.h"
#include "flutter/lib/ui/window/platform_configuration.h"
#include "flutter/lib/ui/window/platform_message.h"
#include "flutter/lib/ui/window/pointer_data_packet.h"
#include "flutter/lib/ui/window/pointer_data_packet_converter.h"
#include "third_party/skia/include/core/SkCanvas.h"
#include "third_party/skia/include/core/SkSurface.h"
#include "third_party/tonic/dart_class_library.h"
#include "third_party/tonic/dart_class_provider.h"

#include "../engine-frame/save_png.h"
#include "../widget-frame/script.h"

Dart_Isolate vm_isolate();  // vm.cc: the handle, entered or not

// dartc finds these by name, and the engine's flags hide symbols.
#define EXPORT extern "C" __attribute__((visibility("default")))

void vm_set_isolate_data(void* data);
extern "C" void engineRun();
extern "C" int64_t engineTurn();
extern "C" void engineFrame();
extern "C" void engineTouch();

namespace {

int view_width;
int view_height;

const char* icu_path;
const char* output_path;
bool frame_asked;
bool frame_saved;
bool scripted;
int step;
int frames;
// The last frame drawn.
std::vector<uint8_t> last;
size_t last_row_bytes;
int last_height;

class Client : public flutter::PlatformConfigurationClient {
 public:
  flutter::FontCollection fonts;
  flutter::CompositorContext compositor;

  std::string DefaultRouteName() override { return "/"; }
  void ScheduleFrame() override { frame_asked = true; }
  void EndWarmUpFrame() override {}
  void Render(int64_t view_id, flutter::Scene* scene, double width,
              double height) override {
    // Without a script the VM's host keeps the first frame, so keep that.
    if (frame_saved && !scripted) return;
    auto tree = scene->takeLayerTree(width, height);
    auto surface = SkSurfaces::Raster(
        SkImageInfo::MakeN32Premul(static_cast<int>(width),
                                   static_cast<int>(height)));
    // Painted as the engine's rasterizer does it. Its raster cache makes it
    // put pictures on whole pixels, which LayerTree::Flatten does not.
    flutter::DlSkCanvasAdapter canvas(surface->getCanvas());
    auto frame = compositor.AcquireFrame(nullptr, &canvas, nullptr,
                                         flutter::DlMatrix(), true, true,
                                         nullptr, nullptr);
    compositor.raster_cache().BeginFrame();
    frame->Raster(*tree, false, nullptr);
    compositor.raster_cache().EndFrame();
    SkPixmap pixels;
    if (!surface->peekPixels(&pixels)) return;
    auto bytes = static_cast<const uint8_t*>(pixels.addr());
    last.assign(bytes, bytes + pixels.rowBytes() * pixels.height());
    last_row_bytes = pixels.rowBytes();
    last_height = pixels.height();
    if (!scripted) {
      frame_saved =
          SavePng(output_path, last.data(), last_row_bytes, last_height);
    }
  }
  void UpdateSemantics(int64_t, flutter::SemanticsUpdate*) override {}
  void SetApplicationLocale(std::string) override {}
  void SetSemanticsTreeEnabled(bool) override {}
  // Nobody listens, which the engine tells Dart with an empty reply.
  void HandlePlatformMessage(
      std::unique_ptr<flutter::PlatformMessage> message) override {
    if (auto response = message->response()) response->CompleteEmpty();
  }
  flutter::FontCollection& GetFontCollection() override { return fonts; }
  std::shared_ptr<flutter::AssetManager> GetAssetManager() override {
    return nullptr;
  }
  void UpdateIsolateDescription(const std::string, int64_t) override {}
  void SetNeedsReportTimings(bool) override {}
  void ResetInternalState() override {}
  std::shared_ptr<const fml::Mapping> GetPersistentIsolateData() override {
    return nullptr;
  }
  std::unique_ptr<std::vector<std::string>> ComputePlatformResolvedLocale(
      const std::vector<std::string>&) override {
    return nullptr;
  }
  void RequestDartDeferredLibrary(intptr_t) override {}
  void SendChannelUpdate(std::string, bool) override {}
  double GetScaledFontSize(double size, int) const override { return size; }
  void RequestViewFocusChange(const flutter::ViewFocusChangeRequest&) override {
  }
  std::shared_ptr<flutter::PlatformIsolateManager> GetPlatformIsolateManager()
      override {
    return nullptr;
  }
};

// What runtime/DartIsolate is to the VM: the state behind the isolate.
class State : public flutter::UIDartState {
 public:
  explicit State(const flutter::TaskRunners& runners)
      : UIDartState(
            [](intptr_t, const fml::closure&) {
              return fml::MessageLoop::GetCurrentTaskQueueId();
            },
            [](fml::TaskQueueId, intptr_t) {},
            "",
            nullptr,
            [](const std::string&, const std::string& message) {
              printf("dart: %s\n", message.c_str());
            },
            nullptr,
            true,
            Context(runners)) {}
  ~State() override = default;
  using UIDartState::SetPlatformConfiguration;
};

Client client;
flutter::PlatformConfiguration* configuration;

// The shell's RuntimeController does this for the VM.
class Views : public flutter::PointerDataPacketConverter::Delegate {
 public:
  bool ViewExists(int64_t view) const override { return view == 0; }
};
Views views;
flutter::PointerDataPacketConverter converter(views);

}  // namespace

EXPORT void host_setup() {
  fml::icu::InitializeICU(icu_path);
  fml::MessageLoop::EnsureInitializedForCurrentThread();
  auto runner = fml::MessageLoop::GetCurrent().GetTaskRunner();
  flutter::TaskRunners runners("dartc", runner, runner, runner, runner);

  auto state = std::make_shared<State>(runners);
  vm_set_isolate_data(new std::shared_ptr<tonic::DartState>(state));
  Dart_EnterScope();
  state->SetIsolate(vm_isolate());
  state->class_library().add_provider(
      "ui",
      std::make_unique<tonic::DartClassProvider>(state.get(), "dart:ui"));

  auto owned = std::make_unique<flutter::PlatformConfiguration>(&client);
  configuration = owned.get();
  state->SetPlatformConfiguration(std::move(owned));

  flutter::Settings settings;
  flutter::DartUI::InitForIsolate(settings);
  configuration->DidCreateIsolate();
  client.fonts.SetupDefaultFontManager(0);
  // The view is there before main, as runApp expects.
  configuration->AddView(0, flutter::ViewportMetrics(1.0, view_width,
                                                     view_height, -1.0, 0));
  Dart_ExitScope();
}

EXPORT void host_frame() {
  Dart_EnterScope();
  ++frames;
  auto time = scripted ? fml::TimePoint::FromEpochDelta(
                             fml::TimeDelta::FromMicroseconds(
                                 FrameMicroseconds(frames)))
                       : fml::TimePoint::Now();
  configuration->BeginFrame(time, frames);
  Dart_ExitScope();
}

// As FlutterEngineSendPointerEvent fills them in for touches.
EXPORT void host_touch() {
  static const flutter::PointerData::Change kChange[] = {
      flutter::PointerData::Change::kAdd, flutter::PointerData::Change::kDown,
      flutter::PointerData::Change::kMove, flutter::PointerData::Change::kUp,
      flutter::PointerData::Change::kRemove};
  const Step& now = kSteps[step];
  flutter::PointerDataPacket packet(now.count);
  for (int i = 0; i < now.count; i++) {
    const Touch& touch = now.touches[i];
    flutter::PointerData data;
    data.Clear();
    data.time_stamp = TouchMicroseconds(step, touch.ms);
    data.change = kChange[touch.phase];
    data.kind = flutter::PointerData::DeviceKind::kTouch;
    data.signal_kind = flutter::PointerData::SignalKind::kNone;
    data.physical_x = touch.x;
    data.physical_y = touch.y;
    if (touch.phase == kTouchDown || touch.phase == kTouchMove) {
      data.buttons = flutter::kPointerButtonTouchContact;
    }
    packet.SetPointerData(i, data);
  }
  Dart_EnterScope();
  configuration->DispatchPointerDataPacket(*converter.Convert(packet));
  Dart_ExitScope();
}

EXPORT void host_tasks() {
  Dart_EnterScope();
  fml::MessageLoop::GetCurrent().RunExpiredTasksNow();
  Dart_ExitScope();
}

// One turn of the host's loop. Gives whether it drew a frame.
static bool Turn() {
  int64_t wait = engineTurn();
  if (frame_asked) {
    frame_asked = false;
    engineFrame();
    return true;
  }
  int64_t most = 5'000'000;
  std::this_thread::sleep_for(
      std::chrono::nanoseconds(wait < 0 ? most : std::min(wait, most)));
  return false;
}

static void RunScript() {
  std::string folder(output_path);
  folder.erase(folder.find_last_of('/'));
  for (step = 0; step < kStepCount; step++) {
    const Step& now = kSteps[step];
    int first = frames;
    if (now.count) engineTouch();
    auto quiet = [] {
      return std::chrono::steady_clock::now() + std::chrono::seconds(1);
    };
    auto end = quiet();
    while ((now.frames == 0 || frames - first < now.frames) &&
           std::chrono::steady_clock::now() < end) {
      if (Turn()) end = quiet();
    }
    std::string path = folder + "/" + now.picture + ".png";
    bool saved = !last.empty() && SavePng(path.c_str(), last.data(),
                                          last_row_bytes, last_height);
    printf("%s: %d frames%s\n", now.picture, frames - first,
           saved ? "" : ", NOT SAVED");
  }
}

int main(int argc, char** argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  if (argc != 5 && argc != 6) {
    fprintf(stderr, "usage: host icudtl.dat frame.png width height [script]\n");
    return 2;
  }
  icu_path = argv[1];
  output_path = argv[2];
  view_width = atoi(argv[3]);
  view_height = atoi(argv[4]);
  scripted = argc == 6;
  engineRun();
  if (scripted) {
    RunScript();
    return 0;
  }
  // For at most a second, until the first frame is saved.
  auto end = std::chrono::steady_clock::now() + std::chrono::seconds(1);
  while (!frame_saved && std::chrono::steady_clock::now() < end) Turn();
  printf("frame saved: %s\n", frame_saved ? "yes" : "no");
  return frame_saved ? 0 : 1;
}
