package com.leanbitlab.ltvL;

import android.view.KeyEvent;

/** Which keys go on to the rows when Aerial Views, which gets every key while they're hidden, doesn't use them. */
final class EmbedKeys {
    private EmbedKeys() {}

    /**
     * Up and Down bring the rows back, and so do OK, Enter and Numpad Enter (Aerial Views doesn't use those
     * behind the rows). Both the press and the release pass, so the rows see whole pairs. Everything else
     * is dropped, so nothing reaches the focused tile while the rows are hidden.
     */
    static boolean passesToFlutter(int keyCode) {
        switch (keyCode) {
            case KeyEvent.KEYCODE_DPAD_UP:
            case KeyEvent.KEYCODE_DPAD_DOWN:
            case KeyEvent.KEYCODE_DPAD_CENTER:
            case KeyEvent.KEYCODE_ENTER:
            case KeyEvent.KEYCODE_NUMPAD_ENTER:
                return true;
            default:
                return false;
        }
    }

    static final int REPLY_NOT_USED = 0;
    static final int REPLY_USED = 1;
    /** Used, and the launcher must start the screensaver now (Aerial Views already switched the setting). */
    static final int REPLY_USED_START_SCREENSAVER = 2;

    /** The key reply as the launcher acts on it: 0, 1 or 2; any other non-zero value counts as "used". */
    static int normalizeReply(int raw) {
        if (raw == REPLY_NOT_USED) return REPLY_NOT_USED;
        if (raw == REPLY_USED_START_SCREENSAVER) return REPLY_USED_START_SCREENSAVER;
        return REPLY_USED;
    }
}
