package app.gymsupreme

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * The door for `gymsupreme://` links, with no screen of its own. It keeps the link and then
 * brings Gym forward as the launcher icon would, so the running app (and a live workout in it)
 * is reused: a VIEW intent aimed at MainActivity (singleTop) could stack a second copy of the app.
 */
class LinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A link that is refused still opens the app, as normal.
        LinkIntent.accept(intent?.action, intent?.dataString, intent?.flags ?: 0)?.let { LinkChannel.hold(it) }
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        )
        finish()
    }
}
