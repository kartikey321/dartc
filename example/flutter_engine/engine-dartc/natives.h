// Filled in from the engine at start. natives.py writes the names and, for each,
// a symbol that the app library links and that jumps to the engine's function.
#pragma once

extern "C" const char* const native_names[];
extern "C" void* native_table[];
extern "C" const int native_count;
