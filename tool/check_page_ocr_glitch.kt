
class Bitmap {
    enum class Config { ARGB_8888 }
    val pixels = ByteArray(1440 * 32768 * 4)
    fun recycle() { live -= pixels.size }
}

var live = 0
var peak = 0
object BitmapFactory {
    class Options { lateinit var inPreferredConfig: Bitmap.Config }
    fun decodeFile(source: String, options: Options): Bitmap? {
        if (source == "missing") return null
        val result = Bitmap()
        live += result.pixels.size
        peak = maxOf(peak, live)
        return result
    }
}

fun main() {
    image("a")
    check(image("b") === image("b"))
    check(image("b") !== image("b", fresh = true))
    check(runCatching { image("missing") }.isFailure)
    println("peak $peak retained $live")
    check(peak == 1440 * 32768 * 4 && live == 0)
}
