package com.datvip.cam

import android.graphics.Bitmap
import android.graphics.Color
import android.view.View
import android.view.ViewGroup
import androidx.media3.common.util.UnstableApi
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], qualifiers = "w360dp-h640dp-xhdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class DualCameraComposerTest {

    @Test
    fun uprightBitmapRotatesToMatchLogicalCanvas() {
        val portraitTexture = Bitmap.createBitmap(300, 400, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.BLUE)
        }
        val landscapeRight = DualCameraComposer.uprightBitmap(portraitTexture, 90)
        assertEquals(400, landscapeRight.width)
        assertEquals(300, landscapeRight.height)

        val landscapeLeft = DualCameraComposer.uprightBitmap(portraitTexture, -90)
        assertEquals(400, landscapeLeft.width)
        assertEquals(300, landscapeLeft.height)

        val unchanged = DualCameraComposer.uprightBitmap(portraitTexture, 0)
        assertSame(portraitTexture, unchanged)
    }

    @Test
    fun compositeDrawsFrontInsetInTopRightCorner() {
        val rear = Bitmap.createBitmap(600, 800, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.rgb(20, 40, 60))
        }
        val front = Bitmap.createBitmap(300, 400, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.rgb(240, 30, 30))
        }
        val merged = DualCameraComposer.composite(rear, front)
        val rect = DualCameraComposer.insetRect(600, 800, 300, 400)
        val cx = rect.centerX().toInt()
        val cy = rect.centerY().toInt()
        val pixel = merged.getPixel(cx, cy)
        assertTrue("Expected red front inset at ($cx,$cy), got ${Integer.toHexString(pixel)}", Color.red(pixel) > 200)
        // Bottom-left remains rear camera color
        val bgPixel = merged.getPixel(60, 720)
        assertEquals(20, Color.red(bgPixel))
        assertEquals(40, Color.green(bgPixel))
    }

    @Test
    fun dualCameraControlExistsAndDoesNotCrashWhenTapped() {
        val controller = Robolectric.buildActivity(MainActivity::class.java).create().start().visible()
        val activity = controller.get()
        val root = activity.window.decorView
        root.measure(
            View.MeasureSpec.makeMeasureSpec(720, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(1280, View.MeasureSpec.EXACTLY)
        )
        root.layout(0, 0, 720, 1280)
        fun descendants(view: View): List<View> =
            listOf(view) + if (view is ViewGroup) (0 until view.childCount).flatMap { descendants(view.getChildAt(it)) } else emptyList()

        val dualBtn = descendants(root).firstOrNull {
            it.contentDescription == Language.text(activity, "Camera kép")
        }
        assertNotNull("Missing Dual Camera button", dualBtn)
        dualBtn!!.performClick()
        assertFalse(activity.isFinishing)
        controller.stop().destroy()
    }
}
