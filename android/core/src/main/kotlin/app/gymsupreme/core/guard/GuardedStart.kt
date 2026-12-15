package app.gymsupreme.core.guard

/** A foreground-service start made after the journal is committed. */
fun guardedStart(start: () -> Unit, onRefused: (Exception) -> Unit) {
    start()
}
