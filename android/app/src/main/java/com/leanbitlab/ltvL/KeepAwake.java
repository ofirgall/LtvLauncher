package com.leanbitlab.ltvL;

/**
 * Keeps the screen on while the home screen's rows are hidden, for a set time after the last key.
 * Letting go of the flag counts as user activity on the TV, so the time is short: the TV's own
 * screen-off time starts again after it. Zero means the screen is never kept on.
 */
final class KeepAwake {
    interface Screen { void keepOn(boolean on); }
    interface Timer { void cancel(); void after(long ms, Runnable task); }

    private final Screen screen;
    private final Timer timer;
    private final Runnable release = this::release;
    private boolean active = false;
    private long durationMs = 0;

    KeepAwake(Screen screen, Timer timer) {
        this.screen = screen;
        this.timer = timer;
    }

    /** The rows have faded out: keep the screen on for [ms] after now, and after every key. */
    void rowsHidden(long ms) {
        active = true;
        durationMs = ms;
        key();
    }

    /** A key was pressed while the rows are hidden. */
    void key() {
        timer.cancel();
        if (!active || durationMs <= 0) {
            screen.keepOn(false);
            return;
        }
        screen.keepOn(true);
        timer.after(durationMs, release);
    }

    /** The rows are back, the activity stopped or the playback went: normal timeouts again. */
    void clear() {
        active = false;
        durationMs = 0;
        timer.cancel();
        screen.keepOn(false);
    }

    private void release() {
        screen.keepOn(false);
    }
}
