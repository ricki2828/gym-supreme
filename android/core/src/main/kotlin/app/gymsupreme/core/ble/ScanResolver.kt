package app.gymsupreme.core.ble

/**
 * Which device object a connect uses: a scanned one keeps its address type (public or random),
 * which a device rebuilt from the address string does not.
 */
fun <D> resolveDevice(hunted: D?, scanned: D?, fallback: () -> D): D = hunted ?: scanned ?: fallback()
