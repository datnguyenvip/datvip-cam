package com.datvip.cam

import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import androidx.camera.core.CameraSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import kotlin.math.min

/**
 * Crash-safe Dual Camera helper & PiP compositor.
 * Avoids CameraX 1.5 DualSurfaceProcessor/DualOpenGlRenderer by keeping
 * back and front cameras on separate PreviewViews & separate UseCaseGroups.
 */
object DualCameraComposer {

    fun findConcurrentSelectors(
        context: Context,
        provider: ProcessCameraProvider
    ): Pair<CameraSelector, CameraSelector>? {
        return try {
            if (!context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_CONCURRENT)) {
                return null
            }
            val pair = provider.availableConcurrentCameraInfos.firstOrNull { infos ->
                infos.any { it.lensFacing == CameraSelector.LENS_FACING_BACK } &&
                    infos.any { it.lensFacing == CameraSelector.LENS_FACING_FRONT }
            } ?: return null
            val back = pair.firstOrNull { it.lensFacing == CameraSelector.LENS_FACING_BACK }?.cameraSelector
                ?: return null
            val front = pair.firstOrNull { it.lensFacing == CameraSelector.LENS_FACING_FRONT }?.cameraSelector
                ?: return null
            back to front
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * Rotates a PreviewView snapshot by -uiDegrees so it matches the upright logical canvas
     * when the host Activity stays portrait and rotates the UI by uiDegrees.
     */
    fun uprightBitmap(source: Bitmap, uiDegrees: Int): Bitmap {
        val rot = ((-uiDegrees) % 360 + 360) % 360
        if (rot == 0) return source
        val matrix = Matrix().apply { postRotate(rot.toFloat()) }
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
    }

    fun insetRect(canvasWidth: Int, canvasHeight: Int, insetWidth: Int, insetHeight: Int): RectF {
        val safeW = insetWidth.coerceAtLeast(1)
        val safeH = insetHeight.coerceAtLeast(1)
        val targetW = canvasWidth * 0.28f
        val targetH = (targetW * safeH / safeW.toFloat()).coerceAtMost(canvasHeight * 0.42f)
        val adjustedW = targetH * safeW / safeH.toFloat()
        val margin = min(canvasWidth, canvasHeight) * 0.03f
        val right = canvasWidth - margin
        val top = margin
        return RectF(right - adjustedW, top, right, top + targetH)
    }

    fun drawInset(canvas: Canvas, canvasWidth: Int, canvasHeight: Int, inset: Bitmap) {
        if (canvasWidth <= 0 || canvasHeight <= 0 || inset.width <= 0 || inset.height <= 0) return
        val rect = insetRect(canvasWidth, canvasHeight, inset.width, inset.height)
        val radius = min(rect.width(), rect.height()) * 0.08f
        val stroke = (min(canvasWidth, canvasHeight) * 0.0045f).coerceAtLeast(2f)

        val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = 0x55000000
        }
        val shadowRect = RectF(rect.left, rect.top + stroke, rect.right, rect.bottom + stroke * 1.2f)
        canvas.drawRoundRect(shadowRect, radius, radius, shadowPaint)

        val saveCount = canvas.save()
        val clipPath = Path().apply { addRoundRect(rect, radius, radius, Path.Direction.CW) }
        canvas.clipPath(clipPath)
        val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(inset, null, rect, bitmapPaint)
        canvas.restoreToCount(saveCount)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            color = Color.argb(230, 255, 255, 255)
        }
        canvas.drawRoundRect(rect, radius, radius, borderPaint)
    }

    fun composite(base: Bitmap, inset: Bitmap?): Bitmap {
        val out = if (base.isMutable) base else base.copy(Bitmap.Config.ARGB_8888, true)
        if (inset != null) {
            drawInset(Canvas(out), out.width, out.height, inset)
        }
        return out
    }
}
