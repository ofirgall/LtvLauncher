package com.leanbitlab.ltvL;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.view.KeyEvent;
import org.junit.Test;

public class EmbedKeysTest {
    @Test
    public void upDownAndTheOkKeysPassToTheRows() {
        int[] keys = {
            KeyEvent.KEYCODE_DPAD_UP,
            KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_CENTER,
            KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_NUMPAD_ENTER,
        };
        for (int key : keys) assertTrue("key " + key, EmbedKeys.passesToFlutter(key));
    }

    @Test
    public void everyOtherKeyIsDropped() {
        int[] keys = {
            KeyEvent.KEYCODE_DPAD_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_BACK,
            KeyEvent.KEYCODE_MENU,
            KeyEvent.KEYCODE_SPACE,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
        };
        for (int key : keys) assertFalse("key " + key, EmbedKeys.passesToFlutter(key));
    }

    @Test
    public void theKeyReplyIsZeroOneOrTwo() {
        assertEquals(0, EmbedKeys.normalizeReply(0));
        assertEquals(1, EmbedKeys.normalizeReply(1));
        assertEquals(2, EmbedKeys.normalizeReply(2));
        assertEquals(1, EmbedKeys.normalizeReply(7));
        assertEquals(1, EmbedKeys.normalizeReply(-1));
    }
}
