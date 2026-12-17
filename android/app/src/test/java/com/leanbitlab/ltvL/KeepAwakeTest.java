package com.leanbitlab.ltvL;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Before;
import org.junit.Test;

public class KeepAwakeTest {
    private boolean on;
    private long now;
    private long dueAt;
    private Runnable task;
    private int pending;
    private KeepAwake keepAwake;

    private void advance(long ms) {
        now += ms;
        if (task != null && now >= dueAt) {
            Runnable run = task;
            task = null;
            pending--;
            run.run();
        }
    }

    @Before
    public void setUp() {
        on = false;
        now = 0;
        task = null;
        pending = 0;
        keepAwake = new KeepAwake(value -> on = value, new KeepAwake.Timer() {
            @Override public void cancel() {
                if (task != null) pending--;
                task = null;
            }
            @Override public void after(long ms, Runnable run) {
                task = run;
                dueAt = now + ms;
                pending++;
            }
        });
    }

    @Test public void keepsTheScreenOnForTheTimeAfterTheRowsHide() {
        keepAwake.rowsHidden(60_000);
        assertTrue(on);
        advance(59_999);
        assertTrue(on);
        advance(1);
        assertFalse(on);
    }

    @Test public void everyKeyStartsTheTimeAgain() {
        keepAwake.rowsHidden(60_000);
        advance(50_000);
        keepAwake.key();
        advance(50_000);
        assertTrue(on);
        advance(10_000);
        assertFalse(on);
        // A key after it let go keeps the screen on again.
        keepAwake.key();
        assertTrue(on);
    }

    @Test public void zeroNeverKeepsTheScreenOn() {
        keepAwake.rowsHidden(0);
        assertFalse(on);
        keepAwake.key();
        assertFalse(on);
        assertEquals(0, pending);
    }

    @Test public void showingTheRowsStopsIt() {
        keepAwake.rowsHidden(60_000);
        keepAwake.clear();
        assertFalse(on);
        assertEquals(0, pending);
        // Keys while the rows are shown change nothing.
        keepAwake.key();
        assertFalse(on);
        assertEquals(0, pending);
    }
}
