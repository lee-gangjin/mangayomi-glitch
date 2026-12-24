package com.kodjodevf.mangayomi

import android.content.Intent
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class BackExitGlitchTest {
    @Test
    fun theEngineIsReleasedOnceWhenTheActivityFinishes() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val activity = instrumentation.startActivitySync(
            Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        var destroyed = 0
        instrumentation.runOnMainSync {
            val fragment = activity.supportFragmentManager.fragments.filterIsInstance<FlutterFragment>().single()
            fragment.flutterEngine!!.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() {}
                override fun onEngineWillDestroy() { destroyed++ }
            })
            activity.finish()
        }
        val deadline = SystemClock.elapsedRealtime() + 10_000
        while (destroyed == 0 && SystemClock.elapsedRealtime() < deadline) instrumentation.waitForIdleSync()
        SystemClock.sleep(1_000)
        instrumentation.waitForIdleSync()
        assertEquals(1, destroyed)
    }

    @Test
    fun theOldEngineIsReleasedWhenTheActivityIsRecreated() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val activity = instrumentation.startActivitySync(
            Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        var destroyed = 0
        instrumentation.runOnMainSync {
            val fragment = activity.supportFragmentManager.fragments.filterIsInstance<FlutterFragment>().single()
            fragment.flutterEngine!!.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() {}
                override fun onEngineWillDestroy() { destroyed++ }
            })
            activity.recreate()
        }
        val deadline = SystemClock.elapsedRealtime() + 10_000
        while (destroyed == 0 && SystemClock.elapsedRealtime() < deadline) instrumentation.waitForIdleSync()
        SystemClock.sleep(1_000)
        instrumentation.waitForIdleSync()
        assertEquals(1, destroyed)
    }
}
