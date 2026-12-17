package com.luna.luna.daemon

import android.content.AttributionSource
import android.content.Context
import android.content.ContextWrapper
import android.os.Build
import android.os.Process

class FakeContext(
    base: Context,
    private val spoofPackageName: String = "com.android.shell",
) : ContextWrapper(base) {
    override fun getPackageName(): String = spoofPackageName

    override fun getOpPackageName(): String = spoofPackageName

    override fun getApplicationContext(): Context = this

    override fun getAttributionSource(): AttributionSource {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            AttributionSource.Builder(Process.myUid())
                .setPackageName(spoofPackageName)
                .build()
        } else {
            super.getAttributionSource()
        }
    }
}
