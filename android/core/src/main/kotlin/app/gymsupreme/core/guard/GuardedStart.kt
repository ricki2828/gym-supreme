package app.gymsupreme.core.guard

/**
 * A foreground-service start made after the journal is committed: Android refusing it (no
 * foreground-start eligibility) must not fail the call, or Dart's rev falls behind the journal.
 */
fun guardedStart(start: () -> Unit, onRefused: (Exception) -> Unit) {
    try {
        start()
    } catch (e: IllegalStateException) {
        onRefused(e)
    } catch (e: SecurityException) {
        onRefused(e)
    }
}
