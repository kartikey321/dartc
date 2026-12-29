### ✨ New

- **A library can leave the loop to its host.** If it calls `runDueEvents` of `dart:nativewrappers`, its exports and callbacks run only what is due and return, instead of waiting for its timers. `runDueEvents` gives the time until the next one.
