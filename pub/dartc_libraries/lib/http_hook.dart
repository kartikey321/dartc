/// What a host can make `dart:io` ask before each request of HTTP, as the
/// engine of Flutter does to refuse plain connections.
library;

/// Throws if [url] is not allowed. Null allows everything.
void Function(Uri url)? httpConnectionHook;
