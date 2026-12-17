package com.luna.luna.daemon

import android.os.Process
import com.luna.luna.ILunaShizukuService

class LunaShizukuService : ILunaShizukuService.Stub() {
    private var core: LunaDaemonCore? = null

    override fun startDaemon(port: Int, token: String): Int {
        core?.stop()
        val daemon = LunaDaemonCore(mode = "shizuku", port = port, token = token)
        daemon.start()
        core = daemon
        return Process.myUid()
    }

    override fun getUid(): Int = Process.myUid()

    override fun destroy() {
        core?.stop()
        core = null
        System.exit(0)
    }
}
