#include <stdint.h>
#include <stdlib.h>

typedef void *Dart_Handle;
typedef void (*SetAddress)(Dart_Handle, intptr_t);
static SetAddress set_address;

typedef struct {
  int64_t total;
} Counter;

void host_init(SetAddress set) { set_address = set; }
void *echo(Dart_Handle self) { return self; }
void Counter_create(Dart_Handle self) {
  set_address(self, (intptr_t)calloc(1, sizeof(Counter)));
}
void Counter_add(Counter *counter, int64_t n) { counter->total += n; }
int64_t Counter_total(Counter *counter) { return counter->total; }
int64_t Counter_totalAfter(Counter *counter, void (*during)(void)) {
  during();
  return counter->total;
}
void Counter_merge(Counter *counter, Counter *other) {
  counter->total += other->total;
}
