package com.luna.luna.assistant

import android.os.Build
import android.service.quicksettings.TileService
import androidx.annotation.RequiresApi

@RequiresApi(Build.VERSION_CODES.N)
class LunaQuickTileService : TileService() {
    override fun onClick() {
        super.onClick()
        LunaVoiceInteractionSession.triggerLunaOverlay(this)
    }
}
