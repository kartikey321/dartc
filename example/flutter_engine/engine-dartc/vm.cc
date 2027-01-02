// The part of the VM's C interface that lib/ui and tonic link against, on top of
// dartc. What dartc has is forwarded to its `_DL` functions; what it lacks calls
// a Dart function of glue.dart. Anything not here stops the program and names
// itself (lacks.cc).
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>

#include "third_party/dart/runtime/include/dart_api_dl.h"

#include "natives.h"

// dartc finds these by name, and the engine's flags hide symbols.
#define EXPORT extern "C" __attribute__((visibility("default")))

// --- Forwarded to dartc -----------------------------------------------------

#define FORWARD(type, name, parameters, arguments) \
  type name parameters { return name##_DL arguments; }

FORWARD(void, Dart_EnterScope, (), ())
FORWARD(void, Dart_ExitScope, (), ())
FORWARD(Dart_Handle, Dart_Null, (), ())
FORWARD(bool, Dart_IsNull, (Dart_Handle h), (h))
// The engine passes the `void` type to callbacks that ignore their argument.
// It must not be null, which `_futurize` of dart:ui takes for a failure.
Dart_Handle Dart_NewBoolean(bool value);
Dart_Handle Dart_TypeVoid() { return Dart_NewBoolean(true); }
FORWARD(bool, Dart_IsError, (Dart_Handle h), (h))
// The API for dynamic linking names the same pair of ids with a type of its own.
Dart_Handle Dart_NewSendPortEx(Dart_PortEx port) {
  return Dart_NewSendPortEx_DL({port.port_id, port.origin_id});
}
Dart_Handle Dart_SendPortGetIdEx(Dart_Handle port, Dart_PortEx* id) {
  Dart_PortEx_DL given;
  Dart_Handle result = Dart_SendPortGetIdEx_DL(port, &given);
  if (!Dart_IsError_DL(result)) *id = {given.port_id, given.origin_id};
  return result;
}
FORWARD(bool, Dart_IsApiError, (Dart_Handle h), (h))
FORWARD(bool, Dart_IsFatalError, (Dart_Handle h), (h))
FORWARD(bool, Dart_IsCompilationError, (Dart_Handle h), (h))
FORWARD(bool, Dart_IsUnhandledExceptionError, (Dart_Handle h), (h))
FORWARD(const char*, Dart_GetError, (Dart_Handle h), (h))
FORWARD(Dart_Handle, Dart_ErrorGetException, (Dart_Handle h), (h))
FORWARD(Dart_Handle, Dart_ErrorGetStackTrace, (Dart_Handle h), (h))
FORWARD(Dart_Handle, Dart_NewApiError, (const char* text), (text))
FORWARD(Dart_PersistentHandle, Dart_NewPersistentHandle, (Dart_Handle h), (h))
FORWARD(Dart_Handle, Dart_HandleFromPersistent, (Dart_PersistentHandle h), (h))
FORWARD(void, Dart_DeletePersistentHandle, (Dart_PersistentHandle h), (h))
FORWARD(Dart_Handle, Dart_HandleFromWeakPersistent,
        (Dart_WeakPersistentHandle h), (h))
FORWARD(void, Dart_DeleteWeakPersistentHandle, (Dart_WeakPersistentHandle h),
        (h))
FORWARD(Dart_WeakPersistentHandle, Dart_NewWeakPersistentHandle,
        (Dart_Handle h, void* peer, intptr_t size, Dart_HandleFinalizer done),
        (h, peer, size, done))
FORWARD(Dart_FinalizableHandle, Dart_NewFinalizableHandle,
        (Dart_Handle h, void* peer, intptr_t size, Dart_HandleFinalizer done),
        (h, peer, size, done))

// --- Written with Dart functions, in the order of glue.dart's table ---------

static struct {
  Dart_Handle (*lookup_class)(Dart_Handle name);
  Dart_Handle (*construct)(Dart_Handle type);
  void (*set_native)(Dart_Handle object, int64_t value);
  int64_t (*get_native)(Dart_Handle object);
  Dart_Handle (*invoke)(Dart_Handle closure, Dart_Handle arguments);
  int8_t (*is_list)(Dart_Handle object);
  int64_t (*length)(Dart_Handle list);
  Dart_Handle (*get)(Dart_Handle list, int64_t at);
  Dart_Handle (*set)(Dart_Handle list, int64_t at, Dart_Handle value);
  Dart_Handle (*new_int)(int64_t value);
  double (*to_double)(Dart_Handle value);
  Dart_Handle (*filled)(Dart_Handle fill, int64_t length);
  Dart_Handle (*new_string)(const uint8_t* utf8, int64_t length);
  Dart_Handle (*utf8)(Dart_Handle string);
  Dart_Handle (*new_typed_data)(int64_t type, int64_t length);
  Dart_Handle (*acquire)(Dart_Handle data);
  Dart_Handle (*get_field)(Dart_Handle name);
  Dart_Handle (*set_field)(Dart_Handle name, Dart_Handle value);
  Dart_Handle (*new_double)(double value);
  Dart_Handle (*new_bool)(int64_t value);
  int64_t (*to_int)(Dart_Handle value);
  int64_t (*string_length)(Dart_Handle string);
  void (*to_utf16)(Dart_Handle string, uint16_t* buffer, int64_t length);
  int8_t (*is_closure)(Dart_Handle object);
  Dart_Handle (*new_list)(int64_t length);
  Dart_Handle (*to_string)(Dart_Handle object);
  int8_t (*is_int)(Dart_Handle object);
  Dart_Handle (*throw_later)(Dart_Handle exception);
} glue;

static void* isolate_data;

// What a Dart function has just lent to C.
static thread_local std::deque<std::string> strings;
static thread_local void* data_address;
static thread_local int32_t data_type;
static thread_local intptr_t data_length;

EXPORT void vm_give(int32_t at, void* function) {
  reinterpret_cast<void**>(&glue)[at] = function;
}
// The functions of `glue` belong to the isolate that gave them, which runs on
// the UI thread.
static thread_local bool is_glue_thread;

EXPORT void vm_start(void* api_data) {
  if (Dart_InitializeApiDL(api_data) != 0) abort();
  is_glue_thread = true;
}
EXPORT void vm_took_bytes(const uint8_t* data, intptr_t length) {
  strings.emplace_back(reinterpret_cast<const char*>(data), length);
}
EXPORT void vm_took_data(void* data, int32_t type, intptr_t length) {
  data_address = data;
  data_type = type;
  data_length = length;
}
void vm_set_isolate_data(void* data) {
  isolate_data = data;
}

[[noreturn]] static void stop(const char* what, Dart_Handle error) {
  fprintf(stderr, "%s: %s\n", what,
          Dart_IsError(error) ? Dart_GetError(error) : "(not an error handle)");
  abort();
}

static Dart_Handle or_null(Dart_Handle result) {
  return Dart_IsError(result) ? result : Dart_Null();
}

Dart_Port Dart_GetMainPortId() { return ILLEGAL_PORT; }
// The library's one isolate is always there. The engine takes a thread to be in
// it only between Enter and Exit: on the UI thread outside, it dispatches a
// pointer event at once, and else posts it, which can cost a frame.
static thread_local Dart_Isolate entered;
Dart_Isolate Dart_CurrentIsolate() { return entered; }
void Dart_EnterIsolate(Dart_Isolate isolate) { entered = isolate; }
void Dart_ExitIsolate() { entered = nullptr; }
Dart_Isolate vm_isolate() { return Dart_CurrentIsolate_DL(); }

void* Dart_CurrentIsolateData() { return isolate_data; }
void* Dart_IsolateData(Dart_Isolate) { return isolate_data; }
void* Dart_CurrentIsolateGroupData() { return nullptr; }
// One group, which only has to be told apart from none.
Dart_IsolateGroup Dart_CurrentIsolateGroup() {
  return reinterpret_cast<Dart_IsolateGroup>(&glue);
}

// dart:ui's natives. The engine hands the VM a function that finds them by name.
Dart_Handle Dart_SetFfiNativeResolver(Dart_Handle, Dart_FfiNativeResolver find) {
  for (int i = 0; i < native_count; i++) {
    native_table[i] = find(native_names[i], 0);
    if (!native_table[i]) {
      fprintf(stderr, "the engine has no native %s\n", native_names[i]);
      abort();
    }
  }
  return Dart_Null();
}

void Dart_PropagateError(Dart_Handle error) { stop("the engine failed", error); }
// The VM does not return from here. Every native of dart:ui returns right
// after it, and dart:ui throws then.
Dart_Handle Dart_ThrowException(Dart_Handle exception) {
  return or_null(glue.throw_later(exception));
}

// A "library" and a "type" are the objects that stand for a name.
Dart_Handle Dart_LookupLibrary(Dart_Handle url) { return url; }
Dart_Handle Dart_GetNonNullableType(Dart_Handle, Dart_Handle name, intptr_t,
                                    Dart_Handle*) {
  return glue.lookup_class(name);
}
Dart_Handle Dart_IsNullableType(Dart_Handle, bool* result) {
  *result = false;
  return Dart_Null();
}
Dart_Handle Dart_New(Dart_Handle type, Dart_Handle, int, Dart_Handle*) {
  return glue.construct(type);
}
Dart_Handle Dart_GetField(Dart_Handle, Dart_Handle name) {
  return glue.get_field(name);
}
Dart_Handle Dart_SetField(Dart_Handle, Dart_Handle name, Dart_Handle value) {
  return or_null(glue.set_field(name, value));
}

Dart_Handle Dart_SetNativeInstanceField(Dart_Handle object, int,
                                        intptr_t value) {
  glue.set_native(object, value);
  return Dart_Null();
}
Dart_Handle Dart_GetNativeInstanceField(Dart_Handle object, int,
                                        intptr_t* value) {
  int64_t field = glue.get_native(object);
  if (field == -1) return Dart_NewApiError_DL("not a native wrapper");
  *value = field;
  return Dart_Null();
}

bool Dart_IsClosure(Dart_Handle object) { return glue.is_closure(object) != 0; }
Dart_Handle Dart_InvokeClosure(Dart_Handle closure, int count,
                               Dart_Handle* arguments) {
  Dart_Handle list = glue.new_list(count);
  for (int i = 0; i < count; i++) glue.set(list, i, arguments[i]);
  // What the closure gives, or the error that it threw.
  return glue.invoke(closure, list);
}

Dart_Handle Dart_ToString(Dart_Handle object) { return glue.to_string(object); }

bool Dart_IsInteger(Dart_Handle object) { return glue.is_int(object) != 0; }

bool Dart_IsList(Dart_Handle object) { return glue.is_list(object) != 0; }
Dart_Handle Dart_ListLength(Dart_Handle list, intptr_t* length) {
  *length = glue.length(list);
  return Dart_Null();
}
Dart_Handle Dart_ListGetRange(Dart_Handle list, intptr_t offset,
                              intptr_t length, Dart_Handle* result) {
  for (intptr_t i = 0; i < length; i++) result[i] = glue.get(list, offset + i);
  return Dart_Null();
}
Dart_Handle Dart_ListSetAt(Dart_Handle list, intptr_t at, Dart_Handle value) {
  return or_null(glue.set(list, at, value));
}
Dart_Handle Dart_NewListOfTypeFilled(Dart_Handle, Dart_Handle fill,
                                     intptr_t length) {
  return glue.filled(fill, length);
}

Dart_Handle Dart_NewInteger(int64_t value) { return glue.new_int(value); }
Dart_Handle Dart_NewIntegerFromUint64(uint64_t value) {
  return glue.new_int(static_cast<int64_t>(value));
}
Dart_Handle Dart_NewDouble(double value) { return glue.new_double(value); }
Dart_Handle Dart_NewBoolean(bool value) { return glue.new_bool(value); }
Dart_Handle Dart_True() { return glue.new_bool(1); }
Dart_Handle Dart_IntegerToInt64(Dart_Handle number, int64_t* value) {
  *value = glue.to_int(number);
  return Dart_Null();
}
Dart_Handle Dart_DoubleValue(Dart_Handle number, double* value) {
  *value = glue.to_double(number);
  return Dart_Null();
}

Dart_Handle Dart_NewStringFromUTF8(const uint8_t* text, intptr_t length) {
  return glue.new_string(text, length);
}
Dart_Handle Dart_NewStringFromCString(const char* text) {
  return glue.new_string(reinterpret_cast<const uint8_t*>(text), strlen(text));
}
Dart_Handle Dart_EmptyString() { return Dart_NewStringFromCString(""); }
// The copy stays until this thread has taken 64 more strings.
Dart_Handle Dart_StringToUTF8(Dart_Handle string, uint8_t** utf8,
                              intptr_t* length) {
  if (strings.size() > 64) strings.pop_front();
  // A native that takes a String comes here first.
  if (!is_glue_thread) {
    fputs("another isolate used dart:ui, which this glue does not serve\n",
          stderr);
    abort();
  }
  Dart_Handle result = glue.utf8(string);
  if (Dart_IsError(result)) return result;
  *utf8 = reinterpret_cast<uint8_t*>(strings.back().data());
  *length = strings.back().size();
  return Dart_Null();
}
Dart_Handle Dart_StringLength(Dart_Handle string, intptr_t* length) {
  *length = glue.string_length(string);
  return Dart_Null();
}
Dart_Handle Dart_StringToUTF16(Dart_Handle string, uint16_t* buffer,
                               intptr_t* length) {
  glue.to_utf16(string, buffer, *length);
  return Dart_Null();
}

Dart_Handle Dart_NewTypedData(Dart_TypedData_Type type, intptr_t length) {
  return glue.new_typed_data(type, length);
}
Dart_Handle Dart_TypedDataAcquireData(Dart_Handle object,
                                      Dart_TypedData_Type* type, void** data,
                                      intptr_t* length) {
  Dart_Handle result = glue.acquire(object);
  if (Dart_IsError(result)) return result;
  *type = static_cast<Dart_TypedData_Type>(data_type);
  *data = data_address;
  *length = data_length;
  return Dart_Null();
}
Dart_Handle Dart_TypedDataReleaseData(Dart_Handle) { return Dart_Null(); }
// A copy in Dart's heap, and C's buffer is given back at once. The engine writes
// to none of these buffers after handing them over.
Dart_Handle Dart_NewExternalTypedDataWithFinalizer(
    Dart_TypedData_Type type, void* bytes, intptr_t length, void* peer,
    intptr_t, Dart_HandleFinalizer done) {
  // The engine only hands over bytes.
  if (type > Dart_TypedData_kUint8Clamped) {
    return Dart_NewApiError("the glue copies only byte buffers");
  }
  Dart_Handle object = glue.new_typed_data(type, length);
  Dart_Handle result = glue.acquire(object);
  if (Dart_IsError(result)) return result;
  if (length > 0) memcpy(data_address, bytes, length);
  done(nullptr, peer);
  return object;
}

namespace dart::bin {
bool ShouldCaptureStdout() { return false; }
}  // namespace dart::bin
