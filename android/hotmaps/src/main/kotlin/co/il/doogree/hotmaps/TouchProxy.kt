package co.il.doogree.hotmaps

import android.view.ActionMode
import android.view.KeyEvent
import android.view.Menu
import android.view.MenuItem
import android.view.MotionEvent
import android.view.SearchEvent
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent

/**
 * A transparent Window.Callback wrapper: observes taps (ACTION_UP) then delegates
 * EVERY call to the app's original callback — it never consumes or alters events.
 * Standard boilerplate for touch instrumentation without touching the app's views.
 */
internal class TouchProxy(
    private val inner: Window.Callback?,
    private val onTap: (Float, Float) -> Unit,
) : Window.Callback {

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_UP) {
            try { onTap(event.rawX, event.rawY) } catch (_: Throwable) { /* never break input */ }
        }
        return inner?.dispatchTouchEvent(event) ?: false
    }

    // --- pure delegation below ---
    override fun dispatchKeyEvent(event: KeyEvent) = inner?.dispatchKeyEvent(event) ?: false
    override fun dispatchKeyShortcutEvent(event: KeyEvent) = inner?.dispatchKeyShortcutEvent(event) ?: false
    override fun dispatchTrackballEvent(event: MotionEvent) = inner?.dispatchTrackballEvent(event) ?: false
    override fun dispatchGenericMotionEvent(event: MotionEvent) = inner?.dispatchGenericMotionEvent(event) ?: false
    override fun dispatchPopulateAccessibilityEvent(event: AccessibilityEvent) =
        inner?.dispatchPopulateAccessibilityEvent(event) ?: false
    override fun onCreatePanelView(featureId: Int): View? = inner?.onCreatePanelView(featureId)
    override fun onCreatePanelMenu(featureId: Int, menu: Menu) = inner?.onCreatePanelMenu(featureId, menu) ?: false
    override fun onPreparePanel(featureId: Int, view: View?, menu: Menu) =
        inner?.onPreparePanel(featureId, view, menu) ?: false
    override fun onMenuOpened(featureId: Int, menu: Menu) = inner?.onMenuOpened(featureId, menu) ?: false
    override fun onMenuItemSelected(featureId: Int, item: MenuItem) = inner?.onMenuItemSelected(featureId, item) ?: false
    override fun onWindowAttributesChanged(attrs: WindowManager.LayoutParams?) { inner?.onWindowAttributesChanged(attrs) }
    override fun onContentChanged() { inner?.onContentChanged() }
    override fun onWindowFocusChanged(hasFocus: Boolean) { inner?.onWindowFocusChanged(hasFocus) }
    override fun onAttachedToWindow() { inner?.onAttachedToWindow() }
    override fun onDetachedFromWindow() { inner?.onDetachedFromWindow() }
    override fun onPanelClosed(featureId: Int, menu: Menu) { inner?.onPanelClosed(featureId, menu) }
    override fun onSearchRequested(): Boolean = inner?.onSearchRequested() ?: false
    override fun onSearchRequested(searchEvent: SearchEvent?): Boolean = inner?.onSearchRequested(searchEvent) ?: false
    override fun onWindowStartingActionMode(callback: ActionMode.Callback?): ActionMode? =
        inner?.onWindowStartingActionMode(callback)
    override fun onWindowStartingActionMode(callback: ActionMode.Callback?, type: Int): ActionMode? =
        inner?.onWindowStartingActionMode(callback, type)
    override fun onActionModeStarted(mode: ActionMode?) { inner?.onActionModeStarted(mode) }
    override fun onActionModeFinished(mode: ActionMode?) { inner?.onActionModeFinished(mode) }
}
