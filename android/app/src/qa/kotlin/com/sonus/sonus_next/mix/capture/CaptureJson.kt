package com.sonus.sonus_next.mix.capture

/**
 * Sonus 1.7 audio QA: a minimal JSON encoder for the capture sidecar
 * (maps, lists, strings, numbers, booleans, null). Non-finite numbers
 * become null. Kept here so the capture adds no dependency and its JVM
 * tests do not need Android's org.json.
 */
object CaptureJson {
    fun encode(value: Any?, indent: String = ""): String = StringBuilder().also { write(it, value, indent) }.toString()

    private fun write(sb: StringBuilder, value: Any?, indent: String) {
        when (value) {
            null -> sb.append("null")
            is String -> string(sb, value)
            is Boolean -> sb.append(value)
            is Double -> if (value.isFinite()) sb.append(value) else sb.append("null")
            is Float -> if (value.isFinite()) sb.append(value) else sb.append("null")
            is Number -> sb.append(value)
            is Map<*, *> -> {
                if (value.isEmpty()) {
                    sb.append("{}")
                    return
                }
                val inner = "$indent  "
                sb.append("{\n")
                value.entries.forEachIndexed { i, (k, v) ->
                    sb.append(inner)
                    string(sb, k.toString())
                    sb.append(": ")
                    write(sb, v, inner)
                    if (i < value.size - 1) sb.append(',')
                    sb.append('\n')
                }
                sb.append(indent).append('}')
            }
            is Iterable<*> -> {
                val items = value.toList()
                if (items.isEmpty()) {
                    sb.append("[]")
                    return
                }
                val inner = "$indent  "
                sb.append("[\n")
                items.forEachIndexed { i, v ->
                    sb.append(inner)
                    write(sb, v, inner)
                    if (i < items.size - 1) sb.append(',')
                    sb.append('\n')
                }
                sb.append(indent).append(']')
            }
            else -> string(sb, value.toString())
        }
    }

    private fun string(sb: StringBuilder, s: String) {
        sb.append('"')
        for (c in s) {
            when {
                c == '"' -> sb.append("\\\"")
                c == '\\' -> sb.append("\\\\")
                c == '\n' -> sb.append("\\n")
                c == '\r' -> sb.append("\\r")
                c == '\t' -> sb.append("\\t")
                c < ' ' -> sb.append(String.format("\\u%04x", c.code))
                else -> sb.append(c)
            }
        }
        sb.append('"')
    }
}
