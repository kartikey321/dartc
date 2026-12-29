#include "host_loop.h"
#include <stdio.h>

int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  loop_start(50);
  puts("returned");
  long long wait = loop_turn();
  puts(wait > 0 && wait <= 50000000 ? "waiting" : "wrong wait");
  while (wait >= 0)
    wait = loop_turn();
  puts(wait == -1 ? "no timer left" : "wrong end");
  return 0;
}
