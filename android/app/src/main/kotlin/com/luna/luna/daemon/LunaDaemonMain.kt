package com.luna.luna.daemon

import android.os.Looper

object LunaDaemonMain {
    @JvmStatic
    fun main(args: Array<String>) {
        var port = 19742
        var token = ""
        var mode = "root"
        var i = 0
        while (i < args.size) {
            when (args[i]) {
                "--port" -> if (i + 1 < args.size) port = args[++i].toInt()
                "--token" -> if (i + 1 < args.size) token = args[++i]
                "--mode" -> if (i + 1 < args.size) mode = args[++i]
            }
            i++
        }

        if (Looper.getMainLooper() == null) {
            @Suppress("DEPRECATION")
            Looper.prepareMainLooper()
        }

        val core = LunaDaemonCore(mode = mode, port = port, token = token)
        core.start()
        println("LUNA_DAEMON_READY port=$port mode=$mode")
        System.out.flush()
        Looper.loop()
    }
}
